"""
#############################################################################
### Analysis service file
###
### @file analysis_service.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Transport-agnostic analysis use cases: create an analysis, read its status
or report, read its screenshot, and publish status updates.

Nothing in this module depends on HTTP request/response objects, so the REST
routers and a future WebSocket handler can share it unchanged. Failures are
raised as ``ApiError`` (status code + stable error code), which each
transport renders in its own way.
"""

# Native imports
from dataclasses import dataclass
from datetime import timedelta

# Other files imports
from src.core_specs.configuration.config_loader import AppSettings
from src.models.analysis_models import (
    AnalysisCreatedResponse,
    AnalysisError,
    AnalysisRecord,
    AnalysisStatus,
    AnalysisStatusResponse,
    RiskLevel,
    utc_now,
)
from src.models.error_models import ApiError, ErrorCode
from src.resources.state.analysis_repository import AnalysisRepository, is_valid_analysis_id, new_analysis_id
from src.security.url_policy import Resolver, UrlPolicyError, check_destination, normalize_url
from src.services.analysis_queue import AnalysisQueue
from src.services.status_publisher import StatusPublisher
from src.utils.custom_logger import log_handler
from src.utils.redaction import redact_url

WORKER_LOST_MESSAGE = "The analysis was interrupted before it could finish. Please try again."


def _not_found() -> ApiError:
    return ApiError(404, ErrorCode.ANALYSIS_NOT_FOUND, "The analysis does not exist or has expired.")


@dataclass(frozen=True)
class Screenshot:
    """Screenshot bytes plus their media type."""

    data: bytes
    content_type: str


"""CLASS-----------------------------------------------------------"""


class AnalysisService:
    """Coordinates URL validation, ephemeral state, and job submission."""

    def __init__(
        self,
        repository: AnalysisRepository,
        queue: AnalysisQueue,
        publisher: StatusPublisher,
        settings: AppSettings,
        resolver: Resolver,
    ) -> None:
        self._repository = repository
        self._queue = queue
        self._publisher = publisher
        self._settings = settings
        self._resolver = resolver

    async def create_analysis(self, raw_url: str) -> AnalysisCreatedResponse:
        """
        Validate a URL and queue it for sandbox analysis.

        Identical canonical URLs that are still queued or running reuse the
        existing job instead of creating a duplicate.

        Raises:
            ApiError: For policy rejections (4xx) or an unavailable queue (503).
        """
        policy = self._settings.ssrf_policy
        try:
            target = normalize_url(raw_url, policy, self._settings.analysis.max_url_length)
            await check_destination(target, policy, self._resolver, self._settings.analysis.dns_timeout_seconds)
        except UrlPolicyError as exc:
            log_handler.info("Analysis request rejected (%s) for %s", exc.code, redact_url(raw_url))
            raise ApiError(exc.status_code, exc.code, exc.message) from exc

        existing_id = await self._repository.find_active_id(target.canonical_hash)
        if existing_id is not None:
            existing = await self._repository.get(existing_id)
            if existing is not None and existing.status.is_active:
                log_handler.info("Reusing active analysis for %s", target.canonical_hash)
                return existing.to_created_response()

        now = utc_now()
        record = AnalysisRecord(
            id=new_analysis_id(),
            status=AnalysisStatus.QUEUED,
            input_url=raw_url.strip(),
            normalized_url=target.url,
            canonical_url_hash=target.canonical_hash,
            created_at=now,
            expires_at=now + timedelta(seconds=self._settings.analysis.report_ttl_seconds),
        )
        await self._repository.create(record)
        await self._repository.remember_active(target.canonical_hash, record.id)
        try:
            await self._queue.enqueue(record.id)
        except Exception as exc:
            await self._repository.forget_active(target.canonical_hash, record.id)
            await self._repository.delete(record.id)
            log_handler.error("Failed to enqueue analysis: %s", type(exc).__name__)
            raise ApiError(
                503, ErrorCode.QUEUE_UNAVAILABLE, "The analysis queue is temporarily unavailable. Please retry later."
            ) from exc

        log_handler.info("Analysis queued for %s (%s)", redact_url(target.url), target.canonical_hash)
        return record.to_created_response()

    async def _load(self, analysis_id: str) -> AnalysisRecord:
        if not is_valid_analysis_id(analysis_id):
            raise _not_found()
        record = await self._repository.get(analysis_id)
        if record is None:
            raise _not_found()
        return record

    def screenshot_path(self, analysis_id: str) -> str:
        """Public path of an analysis screenshot."""
        return self._settings.endpoints.get_analysis_screenshot.full_path.format(analysis_id=analysis_id)

    async def get_analysis(self, analysis_id: str) -> AnalysisStatusResponse:
        """
        Return the status or report of an analysis.

        Raises:
            ApiError: ``analysis_not_found`` for unknown, malformed, or expired IDs.
        """
        record = await self._recover_abandoned(await self._load(analysis_id))
        return record.to_status_response(screenshot_url=self.screenshot_path(record.id))

    async def get_screenshot(self, analysis_id: str) -> Screenshot:
        """
        Return the screenshot of a completed analysis.

        Raises:
            ApiError: ``analysis_not_found`` or ``screenshot_not_found``.
        """
        record = await self._load(analysis_id)
        data = await self._repository.get_screenshot(record.id)
        if record.status is not AnalysisStatus.COMPLETED or data is None or record.screenshot_content_type is None:
            raise ApiError(404, ErrorCode.SCREENSHOT_NOT_FOUND, "No screenshot is available for this analysis.")
        return Screenshot(data=data, content_type=record.screenshot_content_type)

    async def publish_status(self, record: AnalysisRecord) -> bool:
        """
        Publish a status change.

        Returns:
            bool: False if the analysis already expired.
        """
        return await self._publisher.publish(record)

    async def _recover_abandoned(self, record: AnalysisRecord) -> AnalysisRecord:
        """
        Fail a ``running`` job whose worker disappeared.

        A worker holds a heartbeat-refreshed lock while processing. If the
        lock has expired, the worker crashed or was killed, and the job is
        reported as failed instead of staying ``running`` until expiry.
        """
        if record.status is not AnalysisStatus.RUNNING or record.started_at is None:
            return record
        grace = timedelta(seconds=self._settings.queue.job_lock_ttl_seconds)
        if utc_now() - record.started_at < grace or await self._repository.is_locked(record.id):
            return record
        record.status = AnalysisStatus.FAILED
        record.risk_level = RiskLevel.UNKNOWN
        record.error = AnalysisError(code="worker_lost", message=WORKER_LOST_MESSAGE)
        record.completed_at = utc_now()
        await self.publish_status(record)
        log_handler.warning("Analysis %s marked failed: worker lost", record.id)
        return record
