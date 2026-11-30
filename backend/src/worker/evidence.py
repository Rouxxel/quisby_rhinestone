"""
#############################################################################
### Browser evidence file
###
### @file evidence.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Passive evidence extracted by the sandbox browser, plus the navigation
errors the analyzer can raise. Evidence only contains sanitized metadata,
text excerpts, and a capped screenshot: never HTML, scripts, cookies, or
downloaded files.
"""

# Native imports
from dataclasses import dataclass, field

# Other files imports
from src.models.analysis_models import RedirectHop, TlsSummary


@dataclass
class BrowserEvidence:
    """Everything the sandbox observed while loading one URL."""

    redirects: list[RedirectHop] = field(default_factory=list)
    final_url: str | None = None
    final_status: int | None = None
    tls: TlsSummary | None = None
    title: str | None = None
    visible_text: str | None = None
    requests_credentials: bool = False
    requests_payment_information: bool = False
    requests_one_time_code: bool = False
    cross_origin_form_action: bool = False
    requested_permissions: list[str] = field(default_factory=list)
    download_attempts: int = 0
    download_file_types: list[str] = field(default_factory=list)
    blocked_requests: int = 0
    client_side_redirects: int = 0
    hidden_iframes: int = 0
    popup_attempts: int = 0
    dialogs: int = 0
    response_bytes: int = 0
    byte_limit_reached: bool = False
    redirect_limit_reached: bool = False
    screenshot: bytes | None = None
    screenshot_content_type: str | None = None


class NavigationError(Exception):
    """Base class for navigation outcomes that end an analysis without a report."""

    code = "navigation_failed"
    message = "The destination could not be loaded."

    def __init__(self, message: str | None = None) -> None:
        super().__init__(message or self.message)
        if message:
            self.message = message


class NavigationBlockedError(NavigationError):
    """The main document (or a redirect hop) violated the destination policy."""

    code = "destination_policy_blocked"
    message = "The link leads to a destination that is not allowed by the network policy."


class NavigationTimeoutError(NavigationError):
    code = "navigation_timeout"
    message = "The destination did not finish loading before the analysis timeout."


class NavigationUnresolvableError(NavigationError):
    code = "destination_unresolvable"
    message = "The destination host could not be resolved."
