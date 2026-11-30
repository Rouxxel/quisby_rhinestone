"""
#############################################################################
### Request limiter file
###
### @file request_limiter.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Handles requests that exceed the configured rate limits, returning the
standard error envelope defined in the API specification.
"""

# Third-party imports
from fastapi import Request
from fastapi.responses import JSONResponse
from slowapi.errors import RateLimitExceeded

# Other files imports
from src.utils.custom_logger import log_handler


async def rate_limit_handler(request: Request, exc: Exception) -> JSONResponse:
    """
    Build the HTTP 429 response for rate-limited requests.

    Parameters:
        request (Request): The request that exceeded the limit.
        exc (Exception): The ``RateLimitExceeded`` instance.

    Returns:
        JSONResponse: ``{"detail": ..., "code": "rate_limit_exceeded"}`` with status 429.
    """
    limit = exc.detail if isinstance(exc, RateLimitExceeded) else "unknown"
    log_handler.warning("Rate limit exceeded on %s (limit %s)", request.url.path, limit)
    return JSONResponse(
        status_code=429,
        content={
            "detail": "Request rate limit exceeded. Please try again later.",
            "code": "rate_limit_exceeded",
        },
    )
