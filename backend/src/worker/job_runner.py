"""
#############################################################################
### Job runner file
###
### @file job_runner.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Processes one analysis job: claims it, runs the browser analyzer under a
heartbeat-refreshed lock and an overall timeout, stores the report and
screenshot, and publishes the final status.

Navigation outcomes (policy blocks, timeouts, unreachable hosts) finish the
job as ``rejected``/``failed`` instead of raising, so hostile destinations are
never retried. Only infrastructure failures (Redis unavailable) propagate.
"""

# Native imports
import asyncio
import contextlib
from enum import StrEnum
from typing import Protocol

# Other files imports
from src.core_specs.configuration.config_loader import AppSettings
from src.models.analysis_models import (
    AnalysisError,
    AnalysisRecord,
    AnalysisStatus,
    PageSummary,
    RiskLevel,
    utc_now,
)
from src.resources.state.analysis_repository import AnalysisRepository, ScreenshotRejectedError
from src.services.risk_scoring import EvidenceQuality, assess_risk
from src.services.status_publisher import StatusPublisher
from src.services.threat_intel import LookupTargets, ThreatIntelService
from src.utils.custom_logger import log_handler
from src.utils.redaction import redact_url
from src.worker.evidence import BrowserEvidence, NavigationBlockedError, NavigationError
from src.worker.indicators import SEVERITY_ORDER, derive_indicators, threat_intel_indicators


class Analyzer(Protocol):
    """Anything that can load a URL in isolation and return evidence."""

    async def analyze(self, url: str) -> BrowserEvidence: ...


class JobOutcome(StrEnum):
    COMPLETED = "completed"
    FAILED = "failed"
    REJECTED = "rejected"
    MISSING = "missing"
    LOCKED = "locked"
    SKIPPED = "skipped"


def job_timeout_seconds(settings: AppSettings) -> float:
    """Upper bound for one analysis, including settling and screenshot capture."""
    return settings.analysis.navigation_timeout_seconds + settings.worker.settle_time_seconds + 20


async def _heartbeat(repository: AnalysisRepository, analysis_id: str, owner: str, interval: float) -> None:
    while True:
        await asyncio.sleep(interval)
        if not await repository.refresh_lock(analysis_id, owner):
            log_handler.warning("Lost the lock for analysis %s", analysis_id)
            return


def _finish(record: AnalysisRecord, status: AnalysisStatus, code: str, message: str) -> None:
    record.status = status
    record.risk_level = RiskLevel.UNKNOWN
    record.error = AnalysisError(code=code, message=message)
    record.completed_at = utc_now()


async def _complete(
    record: AnalysisRecord,
    evidence: BrowserEvidence,
    repository: AnalysisRepository,
    settings: AppSettings,
    threat_intel: ThreatIntelService | None,
    unavailable_sources: list[str],
) -> None:
    record.final_url = evidence.final_url
    record.redirects = evidence.redirects
    record.tls = evidence.tls
    record.page = PageSummary(
        title=evidence.title,
        visible_text_summary=evidence.visible_text,
        requests_credentials=evidence.requests_credentials,
        requests_payment_information=evidence.requests_payment_information,
        requested_permissions=evidence.requested_permissions,
        download_attempts=evidence.download_attempts,
    )

    if threat_intel is not None:
        targets = LookupTargets.from_urls(
            [record.normalized_url, *(hop.url for hop in evidence.redirects), evidence.final_url],
            settings.threat_intel.max_lookups_per_analysis,
        )
        record.threat_intel = await threat_intel.check(targets, unavailable=unavailable_sources)

    indicators = threat_intel_indicators(record.threat_intel) + derive_indicators(record.normalized_url, evidence)
    record.indicators = sorted(indicators, key=lambda indicator: SEVERITY_ORDER[indicator.severity])

    screenshot_stored = False
    if evidence.screenshot and evidence.screenshot_content_type:
        try:
            await repository.save_screenshot(record.id, evidence.screenshot, evidence.screenshot_content_type)
            record.screenshot_content_type = evidence.screenshot_content_type
            screenshot_stored = True
        except ScreenshotRejectedError as exc:
            log_handler.warning("Screenshot discarded for analysis %s: %s", record.id, exc)

    quality = EvidenceQuality(
        page_loaded=evidence.final_url is not None and (evidence.final_status or 0) < 400,
        complete=not evidence.byte_limit_reached,
        screenshot_captured=screenshot_stored,
    )
    assessment = assess_risk(record.indicators, record.threat_intel, quality, settings.risk_scoring)
    record.risk_score = assessment.score
    record.risk_level = assessment.level
    record.confidence = assessment.confidence
    record.summary = assessment.summary
    record.status = AnalysisStatus.COMPLETED
    record.completed_at = utc_now()


async def run_analysis_job(
    analysis_id: str,
    *,
    repository: AnalysisRepository,
    publisher: StatusPublisher,
    analyzer: Analyzer,
    settings: AppSettings,
    owner: str,
    threat_intel: ThreatIntelService | None = None,
    unavailable_sources: list[str] | None = None,
) -> JobOutcome:
    """
    Process one queued analysis.

    Parameters:
        analysis_id (str): Job identifier taken from the queue message.
        repository (AnalysisRepository): Ephemeral state store.
        publisher (StatusPublisher): Receives every status change.
        analyzer (Analyzer): Sandbox browser analyzer.
        settings (AppSettings): Validated configuration.
        owner (str): Unique identifier of this worker execution (lock owner).
        threat_intel (ThreatIntelService | None): Reputation enrichment, if configured.
        unavailable_sources (list[str] | None): Enabled providers that cannot run (missing secrets).

    Returns:
        JobOutcome: What happened to the job.
    """
    record = await repository.get(analysis_id)
    if record is None:
        log_handler.info("Analysis %s no longer exists; skipping", analysis_id)
        return JobOutcome.MISSING
    if not await repository.acquire_lock(analysis_id, owner):
        log_handler.info("Analysis %s is being processed by another worker", analysis_id)
        return JobOutcome.LOCKED

    try:
        if record.status is AnalysisStatus.RUNNING:
            # Redelivered after a worker crash: never re-run a possibly hostile page automatically
            _finish(
                record,
                AnalysisStatus.FAILED,
                "worker_lost",
                "The analysis was interrupted before it could finish. Please try again.",
            )
            await publisher.publish(record)
            return JobOutcome.FAILED
        if record.status is not AnalysisStatus.QUEUED:
            return JobOutcome.SKIPPED

        record.status = AnalysisStatus.RUNNING
        record.started_at = utc_now()
        if not await publisher.publish(record):
            return JobOutcome.MISSING
        log_handler.info("Analyzing %s (%s)", redact_url(record.normalized_url), record.id)

        heartbeat = asyncio.create_task(
            _heartbeat(repository, analysis_id, owner, settings.worker.heartbeat_interval_seconds)
        )
        outcome: JobOutcome
        try:
            evidence = await asyncio.wait_for(
                analyzer.analyze(record.normalized_url), timeout=job_timeout_seconds(settings)
            )
        except NavigationBlockedError as exc:
            _finish(record, AnalysisStatus.REJECTED, exc.code, exc.message)
            outcome = JobOutcome.REJECTED
        except NavigationError as exc:
            _finish(record, AnalysisStatus.FAILED, exc.code, exc.message)
            outcome = JobOutcome.FAILED
        except TimeoutError:
            _finish(
                record,
                AnalysisStatus.FAILED,
                "analysis_timeout",
                "The analysis did not finish within the time limit.",
            )
            outcome = JobOutcome.FAILED
        except Exception as exc:
            log_handler.error("Analysis %s crashed: %s", record.id, type(exc).__name__)
            _finish(record, AnalysisStatus.FAILED, "analysis_error", "The analysis could not be completed.")
            outcome = JobOutcome.FAILED
        else:
            await _complete(record, evidence, repository, settings, threat_intel, unavailable_sources or [])
            outcome = JobOutcome.COMPLETED
        finally:
            heartbeat.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await heartbeat

        await publisher.publish(record)
        log_handler.info("Analysis %s finished: %s", record.id, outcome)
        return outcome
    finally:
        await repository.release_lock(analysis_id, owner)
