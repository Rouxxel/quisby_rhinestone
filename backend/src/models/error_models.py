"""
#############################################################################
### Error models file
###
### @file error_models.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Stable, machine-readable error codes and the standard error envelope
(``{"detail": ..., "code": ...}``) defined in the API specification.
"""

# Native imports
from enum import StrEnum

# Third-party imports
from pydantic import BaseModel


class ErrorCode(StrEnum):
    """Every application-generated error code exposed by the API."""

    INVALID_REQUEST = "invalid_request"
    REQUEST_TOO_LARGE = "request_too_large"
    INVALID_URL = "invalid_url"
    UNSUPPORTED_URL_SCHEME = "unsupported_url_scheme"
    URL_TOO_LONG = "url_too_long"
    URL_CREDENTIALS_NOT_ALLOWED = "url_credentials_not_allowed"
    DESTINATION_POLICY_BLOCKED = "destination_policy_blocked"
    DESTINATION_UNRESOLVABLE = "destination_unresolvable"
    ANALYSIS_NOT_FOUND = "analysis_not_found"
    SCREENSHOT_NOT_FOUND = "screenshot_not_found"
    RATE_LIMIT_EXCEEDED = "rate_limit_exceeded"
    QUEUE_UNAVAILABLE = "queue_unavailable"
    INTERNAL_ERROR = "internal_error"


class ErrorResponse(BaseModel):
    """Standard error envelope."""

    detail: str
    code: ErrorCode


class ApiError(Exception):
    """Application error rendered as the standard error envelope."""

    def __init__(self, status_code: int, code: ErrorCode, detail: str) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.code = code
        self.detail = detail
