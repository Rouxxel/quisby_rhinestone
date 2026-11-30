"""
#############################################################################
### API dependencies file
###
### @file dependencies.py
### @author Sebastian Russo
### @date 2025
#############################################################################

FastAPI dependency providers. Tests override ``get_resolver`` to avoid real
DNS lookups; everything else is assembled from the shared configuration and
Redis connection.
"""

# Third-party imports
from fastapi import Depends

# Other files imports
from src.core_specs.configuration.config_loader import settings
from src.models.error_models import ApiError, ErrorCode
from src.resources.cache.redis_client import redis_manager
from src.resources.state.analysis_repository import AnalysisRepository
from src.security.url_policy import Resolver, system_resolver
from src.services.analysis_queue import RedisListAnalysisQueue
from src.services.analysis_service import AnalysisService
from src.services.status_publisher import RepositoryStatusPublisher


def get_resolver() -> Resolver:
    """DNS resolver used for destination checks."""
    return system_resolver


def get_analysis_service(resolver: Resolver = Depends(get_resolver)) -> AnalysisService:  # noqa: B008
    """
    Build the analysis service for one request.

    Raises:
        ApiError: ``queue_unavailable`` (503) when Redis is not connected.
    """
    client = redis_manager.client
    if client is None:
        raise ApiError(
            503, ErrorCode.QUEUE_UNAVAILABLE, "The analysis service is temporarily unavailable. Please retry later."
        )
    repository = AnalysisRepository(
        client,
        ttl_seconds=settings.analysis.report_ttl_seconds,
        screenshot_max_bytes=settings.analysis.screenshot_max_bytes,
        lock_ttl_seconds=settings.queue.job_lock_ttl_seconds,
    )
    return AnalysisService(
        repository=repository,
        queue=RedisListAnalysisQueue(client, settings.queue.analysis_queue_name),
        publisher=RepositoryStatusPublisher(repository),
        settings=settings,
        resolver=resolver,
    )
