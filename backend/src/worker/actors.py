"""
#############################################################################
### Worker actors file
###
### @file actors.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Dramatiq actors executed by the sandbox worker process:

    dramatiq src.worker.actors --processes 1 --threads 1

The actor receives only the analysis ID. Each message gets its own event
loop, Redis connection, and disposable browser.
"""

# Native imports
import asyncio
import uuid

# Third-party imports
import dramatiq
import dramatiq.broker
import redis.exceptions
from redis.asyncio import Redis

# Other files imports
from src.core_specs.configuration.config_loader import settings
from src.resources.state.analysis_repository import AnalysisRepository, is_valid_analysis_id
from src.security.url_policy import system_resolver
from src.services.status_publisher import RepositoryStatusPublisher
from src.services.threat_intel import build_threat_intel_service
from src.utils.custom_logger import log_handler
from src.worker.broker import ANALYZE_URL_ACTOR, build_broker
from src.worker.job_runner import Analyzer, JobOutcome, job_timeout_seconds, run_analysis_job

# Use an already configured broker (for example a StubBroker in tests); otherwise Redis
if dramatiq.broker.global_broker is None:
    dramatiq.set_broker(build_broker(settings.redis))

# Infrastructure errors worth retrying; navigation outcomes never raise, so hostile pages are never retried
RETRYABLE_ERRORS = (redis.exceptions.ConnectionError, redis.exceptions.TimeoutError)


def should_retry(retries_so_far: int, exception: BaseException) -> bool:
    """Retry only transient infrastructure failures, within the configured limit."""
    return isinstance(exception, RETRYABLE_ERRORS) and retries_so_far < settings.queue.max_retries


def build_analyzer() -> Analyzer:
    """Create the sandbox browser analyzer for this deployment."""
    from src.worker.browser_analyzer import PlaywrightBrowserAnalyzer

    # With an egress proxy, destinations are resolved and enforced by the proxy (the worker network has no DNS)
    resolver = None if settings.worker.egress_proxy_url else system_resolver
    return PlaywrightBrowserAnalyzer(settings, resolver)


async def process_analysis(
    analysis_id: str, analyzer: Analyzer | None = None, client: Redis | None = None
) -> JobOutcome:
    """Run one job with a fresh Redis connection and analyzer."""
    redis_settings = settings.redis
    connection = client or Redis(
        host=redis_settings.host,
        port=redis_settings.port,
        db=redis_settings.db,
        password=redis_settings.password.get_secret_value() if redis_settings.password else None,
        socket_connect_timeout=redis_settings.socket_timeout_seconds,
        socket_timeout=redis_settings.socket_timeout_seconds,
    )
    repository = AnalysisRepository(
        connection,
        ttl_seconds=settings.analysis.report_ttl_seconds,
        screenshot_max_bytes=settings.analysis.screenshot_max_bytes,
        lock_ttl_seconds=settings.queue.job_lock_ttl_seconds,
    )
    threat_intel, unavailable = build_threat_intel_service(settings, cache=connection)
    try:
        return await run_analysis_job(
            analysis_id,
            repository=repository,
            publisher=RepositoryStatusPublisher(repository),
            analyzer=analyzer or build_analyzer(),
            settings=settings,
            owner=f"worker-{uuid.uuid4()}",
            threat_intel=threat_intel,
            unavailable_sources=unavailable,
        )
    finally:
        if client is None:
            await connection.aclose()


@dramatiq.actor(
    actor_name=ANALYZE_URL_ACTOR,
    queue_name=settings.queue.analysis_queue_name,
    max_retries=settings.queue.max_retries,
    retry_when=should_retry,
    time_limit=int((job_timeout_seconds(settings) + 30) * 1000),
)
def analyze_url(analysis_id: str) -> None:
    """Analyze one queued URL inside the sandbox."""
    if not isinstance(analysis_id, str) or not is_valid_analysis_id(analysis_id):
        log_handler.warning("Ignoring malformed analysis message")
        return
    asyncio.run(process_analysis(analysis_id))
