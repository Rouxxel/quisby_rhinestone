"""
#############################################################################
### Analyses router file
###
### @file analyses_router.py
### @author Sebastian Russo
### @date 2025
#############################################################################

REST endpoints for URL analyses. Routers stay thin: validation, state, and
queueing live in ``AnalysisService`` so other transports can reuse them.
Paths, tags, and rate limits come from the centralized JSON configuration.
"""

# Native imports
from typing import Any

# Third-party imports
from fastapi import APIRouter, Depends, Request, Response, status

# Other files imports
from src.api_endpoints.dependencies import get_analysis_service
from src.core_specs.configuration.config_loader import settings
from src.models.analysis_models import AnalysisCreatedResponse, AnalysisCreateRequest, AnalysisStatusResponse
from src.models.error_models import ErrorResponse
from src.services.analysis_service import AnalysisService
from src.utils.limiter import limiter

CREATE = settings.endpoints.create_analysis
GET = settings.endpoints.get_analysis
SCREENSHOT = settings.endpoints.get_analysis_screenshot

ERRORS: dict[int | str, dict[str, Any]] = {
    429: {"model": ErrorResponse, "description": "Rate limit exceeded"},
    503: {"model": ErrorResponse, "description": "Analysis service unavailable"},
}

"""API ROUTER-----------------------------------------------------------"""
router = APIRouter()


"""ENDPOINTS-----------------------------------------------------------"""


@router.post(
    CREATE.full_path,
    tags=[CREATE.endpoint_tag],
    status_code=status.HTTP_202_ACCEPTED,
    response_model=AnalysisCreatedResponse,
    response_model_by_alias=True,
    responses={
        400: {"model": ErrorResponse, "description": "Invalid or unsupported URL"},
        403: {"model": ErrorResponse, "description": "Destination blocked by network policy"},
        413: {"model": ErrorResponse, "description": "Request body too large"},
        422: {"model": ErrorResponse, "description": "Malformed request body"},
        **ERRORS,
    },
)
@limiter.limit(CREATE.rate_limit)
async def create_analysis(
    request: Request,
    payload: AnalysisCreateRequest,
    service: AnalysisService = Depends(get_analysis_service),  # noqa: B008
) -> AnalysisCreatedResponse:
    """
    Queue a URL for remote sandbox analysis.

    Only the URL is accepted. ``202 Accepted`` means the job was queued; it
    says nothing about whether the destination is trustworthy.
    """
    return await service.create_analysis(payload.url)


@router.get(
    GET.full_path,
    tags=[GET.endpoint_tag],
    response_model=AnalysisStatusResponse,
    response_model_by_alias=True,
    response_model_exclude_none=True,
    responses={404: {"model": ErrorResponse, "description": "Unknown or expired analysis"}, **ERRORS},
)
@limiter.limit(GET.rate_limit)
async def get_analysis(
    request: Request,
    analysis_id: str,
    service: AnalysisService = Depends(get_analysis_service),  # noqa: B008
) -> AnalysisStatusResponse:
    """Return the status of an analysis and, once completed, its report."""
    return await service.get_analysis(analysis_id)


@router.get(
    SCREENSHOT.full_path,
    tags=[SCREENSHOT.endpoint_tag],
    response_class=Response,
    responses={
        200: {"content": {"image/png": {}, "image/jpeg": {}, "image/webp": {}}, "description": "Screenshot image"},
        404: {"model": ErrorResponse, "description": "Unknown analysis or no screenshot available"},
        **ERRORS,
    },
)
@limiter.limit(SCREENSHOT.rate_limit)
async def get_analysis_screenshot(
    request: Request,
    analysis_id: str,
    service: AnalysisService = Depends(get_analysis_service),  # noqa: B008
) -> Response:
    """Return the temporary screenshot captured by the sandbox (image bytes only)."""
    screenshot = await service.get_screenshot(analysis_id)
    return Response(
        content=screenshot.data,
        media_type=screenshot.content_type,
        headers={"Cache-Control": "no-store, private", "Content-Disposition": "inline"},
    )
