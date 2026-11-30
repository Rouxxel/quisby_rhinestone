"""
#############################################################################
### Error handlers file
###
### @file error_handlers.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Renders every error as the standard envelope ``{"detail": ..., "code": ...}``.
Responses never include stack traces, submitted values, or internal topology.
"""

# Third-party imports
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

# Other files imports
from src.models.error_models import ApiError, ErrorCode
from src.utils.custom_logger import log_handler


def error_response(status_code: int, code: ErrorCode | str, detail: str) -> JSONResponse:
    """Build an error envelope response with no-store caching."""
    return JSONResponse(
        status_code=status_code,
        content={"detail": detail, "code": str(code)},
        headers={"Cache-Control": "no-store"},
    )


async def api_error_handler(request: Request, exc: Exception) -> JSONResponse:
    if not isinstance(exc, ApiError):
        return await unhandled_error_handler(request, exc)
    return error_response(exc.status_code, exc.code, exc.detail)


async def validation_error_handler(request: Request, exc: Exception) -> JSONResponse:
    # Field names only; submitted values (which may be sensitive URLs) are never echoed
    fields = []
    if isinstance(exc, RequestValidationError):
        fields = sorted({".".join(str(part) for part in error["loc"][1:]) or "body" for error in exc.errors()})
    detail = "The request is invalid." + (f" Check: {', '.join(fields)}." if fields else "")
    return error_response(422, ErrorCode.INVALID_REQUEST, detail)


async def http_exception_handler(request: Request, exc: Exception) -> JSONResponse:
    status_code = exc.status_code if isinstance(exc, StarletteHTTPException) else 500
    if status_code == 404:
        return error_response(404, "not_found", "The requested resource does not exist.")
    if status_code == 405:
        return error_response(405, "method_not_allowed", "The HTTP method is not allowed for this resource.")
    return error_response(status_code, ErrorCode.INVALID_REQUEST, "The request could not be processed.")


async def unhandled_error_handler(request: Request, exc: Exception) -> JSONResponse:
    log_handler.error("Unhandled error on %s %s: %s", request.method, request.url.path, type(exc).__name__)
    return error_response(500, ErrorCode.INTERNAL_ERROR, "An internal error occurred.")


def register_error_handlers(app: FastAPI) -> None:
    """Attach all error handlers to ``app``."""
    app.add_exception_handler(ApiError, api_error_handler)
    app.add_exception_handler(RequestValidationError, validation_error_handler)
    app.add_exception_handler(StarletteHTTPException, http_exception_handler)
    app.add_exception_handler(Exception, unhandled_error_handler)
