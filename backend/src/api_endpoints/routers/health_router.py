"""
#############################################################################
### Health router file
###
### @file health_router.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Health endpoint reporting whether the service and its Redis-backed components
(queue broker, ephemeral state store, screenshot store) are available. It
never reveals hostnames, addresses, credentials, or topology.
"""

# Third-party imports
from fastapi import APIRouter, Request

# Other files imports
from src.core_specs.configuration.config_loader import settings
from src.models.health_models import HealthResponse
from src.resources.cache.redis_client import redis_manager
from src.utils.limiter import limiter

ENDPOINT = settings.endpoints.health

"""API ROUTER-----------------------------------------------------------"""
router = APIRouter(prefix=ENDPOINT.endpoint_prefix, tags=[ENDPOINT.endpoint_tag])


"""ENDPOINT-----------------------------------------------------------"""


@router.get(ENDPOINT.endpoint_route, response_model=HealthResponse, response_model_by_alias=True)
@limiter.limit(ENDPOINT.rate_limit)
async def health(request: Request) -> HealthResponse:
    """
    Report service health.

    Parameters:
        request (Request): Incoming request (required by the rate limiter).

    Returns:
        HealthResponse: Overall status and per-component availability.

    Note:
        Requests above the configured rate limit are answered by
        ``rate_limit_handler`` with HTTP 429.
    """
    redis_status = await redis_manager.status()
    return HealthResponse(
        status="ok" if redis_status == "available" else "degraded",
        queue=redis_status,
        ephemeral_state_store=redis_status,
        artifact_store=redis_status,
        version=settings.app.version,
    )
