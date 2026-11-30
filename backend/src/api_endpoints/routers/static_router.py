"""
#############################################################################
### Static router file
###
### @file static_router.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Serves the browser tab icon (the Quisby-Rhinestone emblem) so browsers and
the interactive documentation pages do not log 404s for /favicon.ico.
"""

# Third-party imports
from fastapi import APIRouter, Request
from fastapi.responses import FileResponse

# Other files imports
from src.core_specs.configuration.config_loader import BACKEND_ROOT, settings
from src.utils.limiter import limiter

ENDPOINT = settings.endpoints.favicon
FAVICON_PATH = BACKEND_ROOT / "src" / "core_specs" / "assets" / "favicon.ico"

"""API ROUTER-----------------------------------------------------------"""
router = APIRouter(prefix=ENDPOINT.endpoint_prefix, tags=[ENDPOINT.endpoint_tag])


"""ENDPOINT-----------------------------------------------------------"""


@router.get(ENDPOINT.endpoint_route, include_in_schema=False)
@limiter.limit(ENDPOINT.rate_limit)
async def favicon(request: Request) -> FileResponse:
    """Return the emblem as a multi-size ICO (static and not user-specific, so it may be cached)."""
    return FileResponse(
        FAVICON_PATH,
        media_type="image/x-icon",
        headers={"Cache-Control": "public, max-age=86400"},
    )
