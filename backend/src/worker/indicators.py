"""
#############################################################################
### Evidence indicators file
###
### @file indicators.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Turns passive browser evidence into explainable indicators. Each indicator
states what was observed in plain language; none of them, alone or combined,
claims that a destination is safe.
"""

# Native imports
from urllib.parse import urlsplit

# Other files imports
from src.models.analysis_models import Confidence, Indicator, IndicatorCategory, Severity
from src.worker.evidence import BrowserEvidence


def _host(url: str | None) -> str:
    try:
        return (urlsplit(url or "").hostname or "").lower()
    except ValueError:
        return ""


def site_of(host: str) -> str:
    """Approximate the registrable site (last two labels) of a hostname."""
    labels = [label for label in host.split(".") if label]
    return ".".join(labels[-2:]) if len(labels) >= 2 else host


def _indicator(
    code: str, category: IndicatorCategory, severity: Severity, confidence: Confidence, message: str
) -> Indicator:
    return Indicator(code=code, category=category, severity=severity, confidence=confidence, message=message)


def derive_indicators(input_url: str, evidence: BrowserEvidence) -> list[Indicator]:
    """
    Build the indicator list for a report.

    Parameters:
        input_url (str): Normalized URL that was analyzed.
        evidence (BrowserEvidence): What the sandbox observed.

    Returns:
        list: Indicators ordered by severity (highest first).
    """
    found: list[Indicator] = []
    start_site = site_of(_host(input_url))
    final_host = _host(evidence.final_url)

    hops = len(evidence.redirects) - 1
    if hops >= 1:
        found.append(
            _indicator(
                "redirect_chain",
                IndicatorCategory.DESTINATION,
                Severity.LOW if hops == 1 else Severity.MEDIUM,
                Confidence.HIGH,
                f"The link redirects {hops} time{'s' if hops > 1 else ''} before reaching its final destination.",
            )
        )
    if final_host and start_site and site_of(final_host) != start_site:
        found.append(
            _indicator(
                "cross_site_redirect",
                IndicatorCategory.DESTINATION,
                Severity.MEDIUM,
                Confidence.HIGH,
                f"The link ends up on a different website ({final_host}) than the one it first points to.",
            )
        )
    if evidence.client_side_redirects:
        found.append(
            _indicator(
                "client_side_redirect",
                IndicatorCategory.DESTINATION,
                Severity.LOW,
                Confidence.MEDIUM,
                "The page automatically sent the browser to another address after loading.",
            )
        )
    if evidence.redirect_limit_reached:
        found.append(
            _indicator(
                "excessive_redirects",
                IndicatorCategory.DESTINATION,
                Severity.MEDIUM,
                Confidence.HIGH,
                "The link redirects an unusually large number of times; analysis stopped following it.",
            )
        )
    if evidence.blocked_requests:
        found.append(
            _indicator(
                "blocked_network_requests",
                IndicatorCategory.DESTINATION,
                Severity.HIGH,
                Confidence.MEDIUM,
                "The page tried to contact private or otherwise prohibited network addresses; those requests were "
                "blocked.",
            )
        )
    if evidence.final_url and evidence.final_url.startswith("http://"):
        found.append(
            _indicator(
                "insecure_transport",
                IndicatorCategory.TRANSPORT,
                Severity.MEDIUM,
                Confidence.HIGH,
                "The final page is not protected by HTTPS, so information sent to it can be read or altered in "
                "transit.",
            )
        )
    if evidence.tls is not None and not evidence.tls.valid:
        found.append(
            _indicator(
                "invalid_certificate",
                IndicatorCategory.TRANSPORT,
                Severity.HIGH,
                Confidence.HIGH,
                "The site's security certificate is not valid; browsers would show a security warning.",
            )
        )
    if evidence.requests_credentials:
        found.append(
            _indicator(
                "credential_form",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.HIGH,
                Confidence.MEDIUM,
                "The page asks for a password. Only sign in if you independently trust this website.",
            )
        )
    if evidence.requests_payment_information:
        found.append(
            _indicator(
                "payment_form",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.HIGH,
                Confidence.MEDIUM,
                "The page appears to ask for payment card or bank details.",
            )
        )
    if evidence.requests_one_time_code:
        found.append(
            _indicator(
                "one_time_code_form",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.MEDIUM,
                Confidence.MEDIUM,
                "The page asks for a verification or one-time code, which attackers use to take over accounts.",
            )
        )
    if evidence.cross_origin_form_action:
        found.append(
            _indicator(
                "cross_origin_form",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.MEDIUM,
                Confidence.LOW,
                "A form on the page sends its contents to a different website.",
            )
        )
    if evidence.download_attempts:
        types = ", ".join(evidence.download_file_types) or "unknown type"
        found.append(
            _indicator(
                "download_attempt",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.HIGH,
                Confidence.HIGH,
                f"The page tried to download a file ({types}). The file was discarded inside the sandbox.",
            )
        )
    if evidence.requested_permissions:
        found.append(
            _indicator(
                "permission_request",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.MEDIUM,
                Confidence.HIGH,
                "The page requested access to: " + ", ".join(sorted(evidence.requested_permissions)) + ".",
            )
        )
    if evidence.popup_attempts:
        found.append(
            _indicator(
                "popup_attempt",
                IndicatorCategory.PAGE_BEHAVIOR,
                Severity.LOW,
                Confidence.HIGH,
                "The page tried to open additional windows or tabs.",
            )
        )
    if evidence.hidden_iframes:
        found.append(
            _indicator(
                "hidden_frames",
                IndicatorCategory.CONTENT,
                Severity.LOW,
                Confidence.LOW,
                "The page contains hidden embedded frames.",
            )
        )
    if evidence.final_status is not None and evidence.final_status >= 400:
        found.append(
            _indicator(
                "error_status",
                IndicatorCategory.DESTINATION,
                Severity.INFO,
                Confidence.HIGH,
                f"The destination answered with HTTP status {evidence.final_status}.",
            )
        )
    if evidence.byte_limit_reached:
        found.append(
            _indicator(
                "analysis_truncated",
                IndicatorCategory.CONTENT,
                Severity.INFO,
                Confidence.HIGH,
                "The page was very large; analysis stopped loading additional content.",
            )
        )

    order = {Severity.HIGH: 0, Severity.MEDIUM: 1, Severity.LOW: 2, Severity.INFO: 3}
    return sorted(found, key=lambda indicator: order[indicator.severity])
