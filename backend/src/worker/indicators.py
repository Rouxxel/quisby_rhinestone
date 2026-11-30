"""
#############################################################################
### Evidence indicators file
###
### @file indicators.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Turns passive browser evidence and URL structure into explainable
indicators. Wording, category, severity, and confidence come from the shared
indicator catalog; none of them claims that a destination is trustworthy.
"""

# Native imports
import ipaddress
from urllib.parse import urlsplit

# Other files imports
from src.core_specs.catalog.catalog_loader import IndicatorCatalog, catalog
from src.models.analysis_models import Indicator, Severity, ThreatIntelResult, ThreatIntelScope
from src.worker.evidence import BrowserEvidence

# File types that install or execute code on phones and computers
EXECUTABLE_FILE_TYPES = {
    ".apk", ".xapk", ".aab", ".ipa", ".exe", ".msi", ".dmg", ".pkg", ".scr", ".bat", ".cmd", ".com",
    ".ps1", ".vbs", ".js", ".jar", ".sh", ".appimage", ".deb", ".rpm", ".mobileconfig",
}  # fmt: skip

# User-facing names of threat-intelligence sources
SOURCE_NAMES = {"urlhaus": "URLhaus", "google_safe_browsing": "Google Safe Browsing"}

SEVERITY_ORDER = {Severity.HIGH: 0, Severity.MEDIUM: 1, Severity.LOW: 2, Severity.INFO: 3}


def host_of(url: str | None) -> str:
    """Lowercase hostname of ``url`` (empty when unparseable)."""
    try:
        return (urlsplit(url or "").hostname or "").lower()
    except ValueError:
        return ""


def site_of(host: str) -> str:
    """Approximate the registrable site (last two labels) of a hostname."""
    labels = [label for label in host.split(".") if label]
    return ".".join(labels[-2:]) if len(labels) >= 2 else host


def _is_ip(host: str) -> bool:
    try:
        ipaddress.ip_address(host.strip("[]"))
    except ValueError:
        return False
    return True


def domain_indicators(urls: list[str], indicator_catalog: IndicatorCatalog = catalog) -> list[Indicator]:
    """Structural signals of the hosts a link passes through."""
    found: list[Indicator] = []
    hosts = list(dict.fromkeys(host for host in map(host_of, urls) if host))
    if any(_is_ip(host) for host in hosts):
        found.append(indicator_catalog.build("ip_address_host"))
    punycode = next((host for host in hosts if any(label.startswith("xn--") for label in host.split("."))), None)
    if punycode:
        found.append(indicator_catalog.build("punycode_domain", host=punycode))
    deep = next((host for host in hosts if not _is_ip(host) and len(host.split(".")) >= 5), None)
    if deep:
        found.append(indicator_catalog.build("deep_subdomain", host=deep))
    return found


def threat_intel_indicators(
    result: ThreatIntelResult | None, indicator_catalog: IndicatorCatalog = catalog
) -> list[Indicator]:
    """Indicators for threat-intelligence matches (exact links outrank host-level reports)."""
    if result is None:
        return []
    found: list[Indicator] = []
    url_matches = [match for match in result.matches if match.scope is ThreatIntelScope.URL]
    host_matches = [match for match in result.matches if match.scope is ThreatIntelScope.HOST]
    for source in dict.fromkeys(match.source for match in url_matches):
        name = SOURCE_NAMES.get(source, source)
        source_matches = [match for match in url_matches if match.source == source]
        if source == "urlhaus":
            # Only currently active reports are decisive; old reports can be outdated or mistaken
            active = any(match.active for match in source_matches)
            found.append(
                indicator_catalog.build("known_malicious_url" if active else "previously_reported_url", source=name)
            )
        else:
            found.append(
                indicator_catalog.build(
                    "reputation_list_match", source=name, threat=source_matches[0].type.replace("_", " ")
                )
            )
    if not url_matches and host_matches:
        name = SOURCE_NAMES.get(host_matches[0].source, host_matches[0].source)
        active = any(match.active for match in host_matches)
        found.append(indicator_catalog.build("host_serving_malware" if active else "host_malware_history", source=name))
    return found


def derive_indicators(
    input_url: str, evidence: BrowserEvidence, indicator_catalog: IndicatorCatalog = catalog
) -> list[Indicator]:
    """
    Build the indicator list for a report.

    Parameters:
        input_url (str): Normalized URL that was analyzed.
        evidence (BrowserEvidence): What the sandbox observed.
        indicator_catalog (IndicatorCatalog): Wording and classification source.

    Returns:
        list: Indicators ordered by severity (highest first).
    """
    build = indicator_catalog.build
    found: list[Indicator] = []
    start_site = site_of(host_of(input_url))
    final_host = host_of(evidence.final_url)

    hops = len(evidence.redirects) - 1
    if hops >= 1:
        redirect = build("redirect_chain", hops="once" if hops == 1 else f"{hops} times")
        if hops >= 2:
            redirect = redirect.model_copy(update={"severity": Severity.MEDIUM})
        found.append(redirect)
    if final_host and start_site and site_of(final_host) != start_site:
        found.append(build("cross_site_redirect", final_host=final_host))
    if evidence.client_side_redirects:
        found.append(build("client_side_redirect"))
    if evidence.redirect_limit_reached:
        found.append(build("excessive_redirects"))
    if evidence.blocked_requests:
        found.append(build("blocked_network_requests"))
    if evidence.final_url and evidence.final_url.startswith("http://"):
        found.append(build("insecure_transport"))
    if evidence.tls is not None and not evidence.tls.valid:
        found.append(build("invalid_certificate"))
    if evidence.requests_credentials:
        found.append(build("credential_form"))
    if evidence.requests_payment_information:
        found.append(build("payment_form"))
    if evidence.requests_one_time_code:
        found.append(build("one_time_code_form"))
    if evidence.cross_origin_form_action:
        found.append(build("cross_origin_form"))
    if evidence.download_attempts:
        file_types = ", ".join(evidence.download_file_types) or "unknown type"
        executable = any(file_type in EXECUTABLE_FILE_TYPES for file_type in evidence.download_file_types)
        found.append(build("executable_download_attempt" if executable else "download_attempt", file_types=file_types))
    if evidence.requested_permissions:
        found.append(build("permission_request", permissions=", ".join(sorted(evidence.requested_permissions))))
    if evidence.popup_attempts:
        found.append(build("popup_attempt"))
    if evidence.hidden_iframes:
        found.append(build("hidden_frames"))
    if evidence.final_status is not None and evidence.final_status >= 400:
        found.append(build("error_status", status=evidence.final_status))
    if evidence.byte_limit_reached:
        found.append(build("analysis_truncated"))

    chain = [input_url, *(hop.url for hop in evidence.redirects), evidence.final_url or ""]
    found.extend(domain_indicators(chain, indicator_catalog))
    return sorted(found, key=lambda indicator: SEVERITY_ORDER[indicator.severity])
