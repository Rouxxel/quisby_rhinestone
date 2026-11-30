"""Tests for the worker job runner, Dramatiq actor, retry policy, and indicators."""

import asyncio
from datetime import timedelta

import dramatiq
import fakeredis
import pytest
import redis.exceptions
from dramatiq import Worker
from dramatiq.brokers.stub import StubBroker
from httpx import AsyncClient

from src.core_specs.configuration.config_loader import AppSettings, settings
from src.models.analysis_models import AnalysisRecord, AnalysisStatus, RedirectHop, RiskLevel, TlsSummary, utc_now
from src.resources.state.analysis_repository import AnalysisRepository, new_analysis_id
from src.services.status_publisher import RepositoryStatusPublisher
from src.worker import actors
from src.worker.broker import ANALYZE_URL_ACTOR, build_analysis_message, build_broker, enqueue_analysis
from src.worker.evidence import (
    BrowserEvidence,
    NavigationBlockedError,
    NavigationError,
    NavigationTimeoutError,
)
from src.worker.indicators import derive_indicators, site_of
from src.worker.job_runner import JobOutcome, run_analysis_job
from tests.conftest import queued_messages, stub_broker

JPEG = b"\xff\xd8\xff" + b"\x00" * 64


class FakeAnalyzer:
    def __init__(self, evidence: BrowserEvidence | None = None, error: BaseException | None = None) -> None:
        self.evidence = evidence or BrowserEvidence(final_url="https://a.test/", final_status=200)
        self.error = error
        self.calls: list[str] = []

    async def analyze(self, url: str) -> BrowserEvidence:
        self.calls.append(url)
        if self.error is not None:
            raise self.error
        return self.evidence


class SlowAnalyzer:
    async def analyze(self, url: str) -> BrowserEvidence:
        await asyncio.sleep(10)
        return BrowserEvidence()


@pytest.fixture
def redis_client() -> fakeredis.FakeAsyncRedis:
    return fakeredis.FakeAsyncRedis()


@pytest.fixture
def repository(redis_client: fakeredis.FakeAsyncRedis) -> AnalysisRepository:
    return AnalysisRepository(redis_client, ttl_seconds=600, screenshot_max_bytes=4096, lock_ttl_seconds=30)


async def _queued(repository: AnalysisRepository, status: AnalysisStatus = AnalysisStatus.QUEUED) -> AnalysisRecord:
    now = utc_now()
    record = AnalysisRecord(
        id=new_analysis_id(),
        status=status,
        input_url="https://a.test/start",
        normalized_url="https://a.test/start",
        canonical_url_hash="sha256:abc",
        created_at=now,
        started_at=now if status is AnalysisStatus.RUNNING else None,
        expires_at=now + timedelta(seconds=600),
    )
    await repository.create(record)
    await repository.remember_active(record.canonical_url_hash, record.id)
    return record


async def _run(
    repository: AnalysisRepository, analysis_id: str, analyzer: object, config: AppSettings = settings
) -> JobOutcome:
    return await run_analysis_job(
        analysis_id,
        repository=repository,
        publisher=RepositoryStatusPublisher(repository),
        analyzer=analyzer,  # type: ignore[arg-type]
        settings=config,
        owner="worker-test",
    )


"""JOB RUNNER-----------------------------------------------------------"""


async def test_successful_job_stores_report_and_screenshot(repository: AnalysisRepository) -> None:
    record = await _queued(repository)
    evidence = BrowserEvidence(
        final_url="https://login.other.test/",
        final_status=200,
        redirects=[
            RedirectHop(sequence=0, url="https://a.test/start", status_code=302),
            RedirectHop(sequence=1, url="https://login.other.test/", status_code=200),
        ],
        tls=TlsSummary(valid=True, issuer="Test CA"),
        title="Sign in",
        visible_text="Sign in to continue",
        requests_credentials=True,
        screenshot=JPEG,
        screenshot_content_type="image/jpeg",
    )
    analyzer = FakeAnalyzer(evidence)
    assert await _run(repository, record.id, analyzer) is JobOutcome.COMPLETED
    assert analyzer.calls == ["https://a.test/start"]

    stored = await repository.get(record.id)
    assert stored is not None
    assert stored.status is AnalysisStatus.COMPLETED
    assert stored.started_at is not None and stored.completed_at is not None
    assert stored.final_url == "https://login.other.test/"
    assert stored.page is not None and stored.page.title == "Sign in"
    # Password form on a different site after redirects: weighted warning signs, no threat intel configured
    assert stored.risk_level is RiskLevel.SUSPICIOUS
    assert stored.risk_score is not None and stored.risk_score >= settings.risk_scoring.suspicious_threshold
    assert stored.summary is not None and "asks for a password" in stored.summary
    codes = {indicator.code for indicator in stored.indicators}
    assert {"credential_form", "cross_site_redirect", "redirect_chain"} <= codes
    assert stored.screenshot_content_type == "image/jpeg"
    assert await repository.get_screenshot(record.id) == JPEG
    assert await repository.find_active_id(record.canonical_url_hash) is None
    assert not await repository.is_locked(record.id)


async def test_oversized_screenshot_is_dropped(repository: AnalysisRepository) -> None:
    record = await _queued(repository)
    evidence = BrowserEvidence(final_url="https://a.test/", screenshot=JPEG * 200, screenshot_content_type="image/jpeg")
    assert await _run(repository, record.id, FakeAnalyzer(evidence)) is JobOutcome.COMPLETED
    stored = await repository.get(record.id)
    assert stored is not None and stored.screenshot_content_type is None
    assert await repository.get_screenshot(record.id) is None


@pytest.mark.parametrize(
    ("error", "outcome", "status", "code"),
    [
        (NavigationBlockedError(), JobOutcome.REJECTED, AnalysisStatus.REJECTED, "destination_policy_blocked"),
        (NavigationTimeoutError(), JobOutcome.FAILED, AnalysisStatus.FAILED, "navigation_timeout"),
        (NavigationError(), JobOutcome.FAILED, AnalysisStatus.FAILED, "navigation_failed"),
        (RuntimeError("secret detail"), JobOutcome.FAILED, AnalysisStatus.FAILED, "analysis_error"),
    ],
)
async def test_navigation_outcomes(
    repository: AnalysisRepository,
    error: BaseException,
    outcome: JobOutcome,
    status: AnalysisStatus,
    code: str,
) -> None:
    record = await _queued(repository)
    assert await _run(repository, record.id, FakeAnalyzer(error=error)) is outcome
    stored = await repository.get(record.id)
    assert stored is not None
    assert stored.status is status
    assert stored.error is not None and stored.error.code == code
    assert "secret detail" not in stored.error.message
    assert stored.risk_level is RiskLevel.UNKNOWN
    assert not await repository.is_locked(record.id)


async def test_overall_timeout(repository: AnalysisRepository) -> None:
    record = await _queued(repository)
    config = settings.model_copy(deep=True)
    config.analysis.navigation_timeout_seconds = 1
    config.worker.settle_time_seconds = 0
    import src.worker.job_runner as job_runner

    original = job_runner.job_timeout_seconds
    job_runner.job_timeout_seconds = lambda _: 0.05  # type: ignore[assignment]
    try:
        assert await _run(repository, record.id, SlowAnalyzer(), config) is JobOutcome.FAILED
    finally:
        job_runner.job_timeout_seconds = original
    stored = await repository.get(record.id)
    assert stored is not None and stored.error is not None and stored.error.code == "analysis_timeout"


async def test_missing_and_locked_and_finished_jobs(repository: AnalysisRepository) -> None:
    analyzer = FakeAnalyzer()
    assert await _run(repository, new_analysis_id(), analyzer) is JobOutcome.MISSING

    record = await _queued(repository)
    await repository.acquire_lock(record.id, "other-worker")
    assert await _run(repository, record.id, analyzer) is JobOutcome.LOCKED
    await repository.release_lock(record.id, "other-worker")

    record.status = AnalysisStatus.COMPLETED
    await repository.save(record)
    assert await _run(repository, record.id, analyzer) is JobOutcome.SKIPPED
    assert analyzer.calls == []


async def test_redelivered_running_job_is_failed_not_rerun(repository: AnalysisRepository) -> None:
    record = await _queued(repository, status=AnalysisStatus.RUNNING)
    analyzer = FakeAnalyzer()
    assert await _run(repository, record.id, analyzer) is JobOutcome.FAILED
    assert analyzer.calls == []
    stored = await repository.get(record.id)
    assert stored is not None and stored.error is not None and stored.error.code == "worker_lost"


async def test_job_expiring_mid_run(repository: AnalysisRepository) -> None:
    record = await _queued(repository)

    class ExpiringAnalyzer:
        async def analyze(self, url: str) -> BrowserEvidence:
            await repository.delete(record.id)
            return BrowserEvidence()

    assert await _run(repository, record.id, ExpiringAnalyzer()) is JobOutcome.COMPLETED
    assert await repository.get(record.id) is None


async def test_heartbeat_refreshes_lock(repository: AnalysisRepository, redis_client: fakeredis.FakeAsyncRedis) -> None:
    record = await _queued(repository)
    config = settings.model_copy(deep=True)
    config.worker.heartbeat_interval_seconds = 0.05
    observed: list[int] = []

    class WatchingAnalyzer:
        async def analyze(self, url: str) -> BrowserEvidence:
            await redis_client.expire(f"analysis:{record.id}:lock", 2)
            await asyncio.sleep(0.2)
            observed.append(await redis_client.ttl(f"analysis:{record.id}:lock"))
            return BrowserEvidence()

    await _run(repository, record.id, WatchingAnalyzer(), config)
    assert observed and observed[0] > 2


"""ABANDONED JOB RECOVERY (API SIDE)-----------------------------------------------------------"""


async def test_api_fails_abandoned_running_job(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    repository = AnalysisRepository(connected_redis, ttl_seconds=600, screenshot_max_bytes=4096, lock_ttl_seconds=30)
    record = await _queued(repository, status=AnalysisStatus.RUNNING)
    record.started_at = utc_now() - timedelta(seconds=settings.queue.job_lock_ttl_seconds + 5)
    await repository.save(record)

    body = (await client.get(f"/api/v1/analyses/{record.id}")).json()
    assert body["status"] == "failed"
    assert body["error"]["code"] == "worker_lost"
    assert body["riskLevel"] == "unknown"


async def test_api_keeps_running_job_with_live_lock(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    repository = AnalysisRepository(connected_redis, ttl_seconds=600, screenshot_max_bytes=4096, lock_ttl_seconds=30)
    record = await _queued(repository, status=AnalysisStatus.RUNNING)
    record.started_at = utc_now() - timedelta(seconds=settings.queue.job_lock_ttl_seconds + 5)
    await repository.save(record)
    await repository.acquire_lock(record.id, "live-worker")
    assert (await client.get(f"/api/v1/analyses/{record.id}")).json()["status"] == "running"


async def test_api_keeps_recently_started_job(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    repository = AnalysisRepository(connected_redis, ttl_seconds=600, screenshot_max_bytes=4096, lock_ttl_seconds=30)
    record = await _queued(repository, status=AnalysisStatus.RUNNING)
    assert (await client.get(f"/api/v1/analyses/{record.id}")).json()["status"] == "running"


"""DRAMATIQ ACTOR-----------------------------------------------------------"""


def test_actor_is_registered_with_configuration() -> None:
    actor = stub_broker.get_actor(ANALYZE_URL_ACTOR)
    assert actor.queue_name == settings.queue.analysis_queue_name
    assert actor.options["max_retries"] == settings.queue.max_retries
    assert actor.options["time_limit"] > settings.analysis.navigation_timeout_seconds * 1000


def test_retry_policy() -> None:
    assert actors.should_retry(0, redis.exceptions.ConnectionError()) is True
    assert actors.should_retry(0, redis.exceptions.TimeoutError()) is True
    assert actors.should_retry(settings.queue.max_retries, redis.exceptions.ConnectionError()) is False
    for hostile in (NavigationBlockedError(), NavigationTimeoutError(), RuntimeError(), TimeoutError()):
        assert actors.should_retry(0, hostile) is False


def test_message_contains_only_the_id() -> None:
    message = build_analysis_message("url_analysis", "abc")
    assert (message.actor_name, message.args, message.kwargs) == (ANALYZE_URL_ACTOR, ("abc",), {})


def test_enqueue_declares_queue() -> None:
    broker = StubBroker()
    enqueue_analysis(broker, "fresh_queue", "abc")
    assert "fresh_queue" in broker.queues
    assert broker.queues["fresh_queue"].qsize() == 1


def test_build_broker_is_lazy() -> None:
    config = settings.redis.model_copy(update={"host": "unreachable.invalid"})
    assert build_broker(config) is not None


def test_worker_consumes_api_message(monkeypatch: pytest.MonkeyPatch) -> None:
    processed: list[str] = []

    async def fake_process(analysis_id: str) -> JobOutcome:
        processed.append(analysis_id)
        return JobOutcome.COMPLETED

    monkeypatch.setattr(actors, "process_analysis", fake_process)
    analysis_id = new_analysis_id()
    enqueue_analysis(stub_broker, settings.queue.analysis_queue_name, analysis_id)
    assert queued_messages() == [analysis_id]

    worker = Worker(stub_broker, worker_timeout=50)
    worker.start()
    try:
        stub_broker.join(settings.queue.analysis_queue_name, fail_fast=True)
        worker.join()
    finally:
        worker.stop()
    assert processed == [analysis_id]


def test_actor_ignores_malformed_ids(monkeypatch: pytest.MonkeyPatch) -> None:
    called: list[str] = []

    async def fake_process(analysis_id: str) -> JobOutcome:
        called.append(analysis_id)
        return JobOutcome.COMPLETED

    monkeypatch.setattr(actors, "process_analysis", fake_process)
    for bad in ("../../etc", "1; DROP", 5):
        actors.analyze_url.fn(bad)  # type: ignore[arg-type]
    assert called == []


async def test_process_analysis_end_to_end(redis_client: fakeredis.FakeAsyncRedis) -> None:
    repository = AnalysisRepository(redis_client, ttl_seconds=600, screenshot_max_bytes=4096, lock_ttl_seconds=30)
    record = await _queued(repository)
    outcome = await actors.process_analysis(record.id, analyzer=FakeAnalyzer(), client=redis_client)
    assert outcome is JobOutcome.COMPLETED


def test_build_analyzer_respects_egress_proxy(monkeypatch: pytest.MonkeyPatch) -> None:
    from src.worker.browser_analyzer import PlaywrightBrowserAnalyzer

    monkeypatch.setattr(settings.worker, "egress_proxy_url", "http://egress-proxy:3128")
    analyzer = actors.build_analyzer()
    assert isinstance(analyzer, PlaywrightBrowserAnalyzer)
    assert analyzer._resolver is None
    monkeypatch.setattr(settings.worker, "egress_proxy_url", None)
    assert actors.build_analyzer()._resolver is not None  # type: ignore[attr-defined]


def test_global_broker_is_the_test_stub() -> None:
    assert dramatiq.get_broker() is stub_broker


"""INDICATORS-----------------------------------------------------------"""


def test_site_of() -> None:
    assert site_of("www.login.example.com") == "example.com"
    assert site_of("localhost") == "localhost"
    assert site_of("") == ""


def test_quiet_page_has_no_indicators() -> None:
    evidence = BrowserEvidence(
        final_url="https://a.test/",
        final_status=200,
        redirects=[RedirectHop(sequence=0, url="https://a.test/")],
        tls=TlsSummary(valid=True),
    )
    assert derive_indicators("https://a.test/", evidence) == []


def test_all_indicators_and_ordering() -> None:
    evidence = BrowserEvidence(
        final_url="http://evil.other.test/",
        final_status=404,
        redirects=[RedirectHop(sequence=i, url=f"https://hop{i}.test/") for i in range(3)],
        tls=TlsSummary(valid=False),
        requests_credentials=True,
        requests_payment_information=True,
        requests_one_time_code=True,
        cross_origin_form_action=True,
        requested_permissions=["notifications", "camera"],
        download_attempts=1,
        download_file_types=[".apk"],
        blocked_requests=2,
        client_side_redirects=1,
        hidden_iframes=1,
        popup_attempts=1,
        byte_limit_reached=True,
        redirect_limit_reached=True,
    )
    indicators = derive_indicators("https://a.test/", evidence)
    codes = [indicator.code for indicator in indicators]
    assert set(codes) == {
        "redirect_chain",
        "cross_site_redirect",
        "client_side_redirect",
        "excessive_redirects",
        "blocked_network_requests",
        "insecure_transport",
        "invalid_certificate",
        "credential_form",
        "payment_form",
        "one_time_code_form",
        "cross_origin_form",
        "executable_download_attempt",
        "permission_request",
        "popup_attempt",
        "hidden_frames",
        "error_status",
        "analysis_truncated",
    }
    severities = [indicator.severity for indicator in indicators]
    order = ["high", "medium", "low", "info"]
    assert [order.index(s) for s in severities] == sorted(order.index(s) for s in severities)
    messages = " ".join(indicator.message.lower() for indicator in indicators)
    assert "safe" not in messages
    assert "camera, notifications" in messages
    assert ".apk" in messages
