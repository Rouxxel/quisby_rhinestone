"""
#############################################################################
### URL policy file
###
### @file url_policy.py
### @author Sebastian Russo
### @date 2025
#############################################################################

URL normalization and destination policy (SSRF protection, application layer).

Two stages are exposed and must both be used:
    1. ``normalize_url`` - pure, offline checks: length, scheme, credentials,
       host syntax (IDNA), IP-literal encodings, ports, blocked hostnames.
    2. ``check_destination`` - DNS resolution; every resolved address must be
       public. The sandbox worker reuses this function for every navigation
       request and redirect hop, because validating only the submitted URL is
       insufficient.

This layer is defense in depth. Network-level egress controls must enforce the
same policy independently.
"""

# Native imports
import asyncio
import hashlib
import ipaddress
import re
import socket
from collections.abc import Awaitable, Callable, Sequence
from dataclasses import dataclass
from urllib.parse import urlsplit, urlunsplit

# Other files imports
from src.core_specs.configuration.config_loader import SsrfPolicySettings
from src.models.error_models import ErrorCode

IPAddress = ipaddress.IPv4Address | ipaddress.IPv6Address
IPNetwork = ipaddress.IPv4Network | ipaddress.IPv6Network

# Resolver contract: hostname -> list of resolved IP address strings
Resolver = Callable[[str], Awaitable[Sequence[str]]]

DEFAULT_PORTS = {"http": 80, "https": 443}

# Characters never allowed anywhere in a submitted URL (whitespace, controls, backslash)
_FORBIDDEN_CHARACTERS = re.compile(r"[\x00-\x20\x7f\\]")

# Host labels made only of characters used by legacy numeric IPv4 notations
_NUMERIC_HOST = re.compile(r"^[0-9a-fx.]+$", re.IGNORECASE)

_HOST_LABEL = re.compile(r"^(?!-)[a-z0-9_-]{1,63}(?<!-)$")


"""ERRORS-----------------------------------------------------------"""


class UrlPolicyError(Exception):
    """A URL was rejected; carries a stable error code and HTTP status."""

    def __init__(self, code: ErrorCode, message: str, status_code: int = 400) -> None:
        super().__init__(message)
        self.code = code
        self.message = message
        self.status_code = status_code


def _invalid(message: str = "The URL could not be parsed.") -> UrlPolicyError:
    return UrlPolicyError(ErrorCode.INVALID_URL, message)


def _blocked(message: str = "The destination is not allowed by the network policy.") -> UrlPolicyError:
    return UrlPolicyError(ErrorCode.DESTINATION_POLICY_BLOCKED, message, status_code=403)


"""RESULT-----------------------------------------------------------"""


@dataclass(frozen=True)
class NormalizedUrl:
    """A URL that passed offline validation."""

    url: str
    scheme: str
    host: str
    port: int
    ip_literal: IPAddress | None

    @property
    def canonical_hash(self) -> str:
        """Stable hash used for deduplication and minimized logging."""
        return "sha256:" + hashlib.sha256(self.url.encode("utf-8")).hexdigest()


"""IP HELPERS-----------------------------------------------------------"""


def parse_legacy_ipv4(host: str) -> ipaddress.IPv4Address | None:
    """
    Parse IPv4 notations accepted by ``inet_aton``-style parsers.

    Handles decimal (``2130706433``), hexadecimal (``0x7f000001``), octal
    (``0177.0.0.1``), and shortened (``127.1``) forms that attackers use to
    disguise internal addresses.

    Returns:
        The address, or ``None`` if ``host`` is not a numeric IPv4 form.

    Raises:
        UrlPolicyError: If the host looks numeric but is malformed.
    """
    if not _NUMERIC_HOST.match(host) or not any(ch.isdigit() for ch in host):
        return None
    parts = host.split(".")
    if host.endswith(".") or len(parts) > 4:
        raise _invalid("The URL host is not a valid address.")
    values: list[int] = []
    for part in parts:
        try:
            if part.lower().startswith("0x"):
                values.append(int(part[2:] or "0", 16))
            elif len(part) > 1 and part.startswith("0"):
                values.append(int(part, 8))
            else:
                values.append(int(part, 10))
        except ValueError:
            # Looks numeric but is not (for example "deadbeef.com" would never reach here,
            # but "0x1g" or "08" would)
            if all(re.fullmatch(r"[0-9]+|0x[0-9a-f]*", p, re.IGNORECASE) for p in parts):
                raise _invalid("The URL host is not a valid address.") from None
            return None
    *head, last = values
    if any(value > 255 for value in head) or last >= 256 ** (5 - len(values)):
        raise _invalid("The URL host is not a valid address.")
    number = 0
    for value in head:
        number = number * 256 + value
    number = number * 256 ** (5 - len(values)) + last
    return ipaddress.IPv4Address(number)


def _embedded_ipv4(address: ipaddress.IPv6Address) -> list[ipaddress.IPv4Address]:
    embedded: list[ipaddress.IPv4Address] = []
    if address.ipv4_mapped:
        embedded.append(address.ipv4_mapped)
    if address.sixtofour:
        embedded.append(address.sixtofour)
    if address.teredo:
        embedded.extend(address.teredo)
    return embedded


def is_address_blocked(address: IPAddress, networks: Sequence[IPNetwork]) -> bool:
    """
    Decide whether an IP address is a prohibited destination.

    An address is blocked if it is inside a configured network, is not
    globally routable, or embeds (IPv4-mapped, 6to4, Teredo) a blocked IPv4
    address.
    """
    candidates: list[IPAddress] = [address]
    if isinstance(address, ipaddress.IPv6Address):
        candidates.extend(_embedded_ipv4(address))
    for candidate in candidates:
        if not candidate.is_global or candidate.is_multicast:
            return True
        if any(candidate.version == network.version and candidate in network for network in networks):
            return True
    return False


"""NORMALIZATION-----------------------------------------------------------"""


def _normalize_hostname(raw_host: str) -> str:
    host = raw_host.lower().rstrip(".")
    if not host:
        raise _invalid("The URL has no host.")
    try:
        ascii_host = host.encode("idna").decode("ascii")
    except UnicodeError as exc:
        raise _invalid("The URL host is not a valid domain name.") from exc
    if len(ascii_host) > 253:
        raise _invalid("The URL host is too long.")
    labels = ascii_host.split(".")
    for label in labels:
        if not _HOST_LABEL.match(label):
            raise _invalid("The URL host is not a valid domain name.")
    # Per the WHATWG URL standard a host ending in a numeric label is an IPv4 address,
    # never a domain; reaching here means it was not a valid one
    if re.fullmatch(r"[0-9]+|0x[0-9a-f]*", labels[-1]):
        raise _invalid("The URL host is not a valid address.")
    return ascii_host


def _check_hostname_policy(host: str, policy: SsrfPolicySettings) -> None:
    if host in policy.blocked_hostnames:
        raise _blocked()
    if any(host.endswith(suffix) for suffix in policy.blocked_hostname_suffixes):
        raise _blocked()
    if policy.require_dotted_hostname and "." not in host:
        raise _blocked("Single-label hostnames are not allowed.")


def normalize_url(raw_url: str, policy: SsrfPolicySettings, max_length: int) -> NormalizedUrl:
    """
    Validate and canonicalize a submitted URL without network access.

    Parameters:
        raw_url (str): URL as submitted by the client.
        policy (SsrfPolicySettings): Destination policy from configuration.
        max_length (int): Maximum accepted URL length.

    Returns:
        NormalizedUrl: Canonical URL plus parsed components.

    Raises:
        UrlPolicyError: If the URL is malformed or prohibited.
    """
    url = raw_url.strip()
    if len(url) > max_length:
        raise UrlPolicyError(ErrorCode.URL_TOO_LONG, f"The URL exceeds the maximum length of {max_length} characters.")
    if not url or _FORBIDDEN_CHARACTERS.search(url):
        raise _invalid("The URL contains characters that are not allowed.")

    try:
        parts = urlsplit(url)
    except ValueError as exc:
        raise _invalid() from exc

    scheme = parts.scheme.lower()
    if not scheme:
        raise _invalid("The URL must include a scheme such as https://.")
    if scheme not in policy.allowed_schemes:
        raise UrlPolicyError(ErrorCode.UNSUPPORTED_URL_SCHEME, "Only http and https URLs are supported.")
    if not url[len(scheme) :].startswith("://"):
        raise _invalid("The URL must include a scheme such as https://.")
    if "@" in parts.netloc or parts.username is not None or parts.password is not None:
        raise UrlPolicyError(
            ErrorCode.URL_CREDENTIALS_NOT_ALLOWED, "URLs containing embedded usernames or passwords are not allowed."
        )
    if parts.hostname is None:
        raise _invalid("The URL has no host.")
    if "%" in parts.netloc:
        raise _invalid("The URL host contains encoded characters.")

    try:
        explicit_port = parts.port
    except ValueError as exc:
        raise _invalid("The URL port is not valid.") from exc
    port = explicit_port if explicit_port is not None else DEFAULT_PORTS[scheme]
    if port not in policy.allowed_ports:
        raise _blocked("The destination port is not allowed.")

    networks = policy.networks
    ip_literal: IPAddress | None = None
    host_for_url: str
    if parts.netloc.lstrip().startswith("[") or ":" in parts.hostname:
        try:
            ip_literal = ipaddress.IPv6Address(parts.hostname)
        except ValueError as exc:
            raise _invalid("The URL host is not a valid address.") from exc
        host = ip_literal.compressed
        host_for_url = f"[{host}]"
    else:
        ip_literal = parse_legacy_ipv4(parts.hostname.rstrip("."))
        if ip_literal is not None:
            host = host_for_url = str(ip_literal)
        else:
            host = host_for_url = _normalize_hostname(parts.hostname)
            _check_hostname_policy(host, policy)

    if ip_literal is not None and is_address_blocked(ip_literal, networks):
        raise _blocked()

    netloc = host_for_url if port == DEFAULT_PORTS[scheme] else f"{host_for_url}:{port}"
    canonical = urlunsplit((scheme, netloc, parts.path or "/", parts.query, ""))
    return NormalizedUrl(url=canonical, scheme=scheme, host=host, port=port, ip_literal=ip_literal)


"""DNS CHECK-----------------------------------------------------------"""


async def system_resolver(host: str) -> Sequence[str]:
    """Resolve ``host`` with the operating-system resolver (A and AAAA)."""
    loop = asyncio.get_running_loop()
    results = await loop.getaddrinfo(host, None, type=socket.SOCK_STREAM)
    return sorted({str(result[4][0]) for result in results})


async def check_destination(
    target: NormalizedUrl,
    policy: SsrfPolicySettings,
    resolver: Resolver = system_resolver,
    timeout_seconds: float = 3.0,
) -> list[IPAddress]:
    """
    Resolve the destination and ensure every address is public.

    Parameters:
        target (NormalizedUrl): Output of ``normalize_url``.
        policy (SsrfPolicySettings): Destination policy from configuration.
        resolver (Resolver): Async hostname resolver (injectable for tests).
        timeout_seconds (float): Resolution timeout.

    Returns:
        list: The validated addresses.

    Raises:
        UrlPolicyError: If resolution fails or any address is prohibited.
    """
    networks = policy.networks
    if target.ip_literal is not None:
        if is_address_blocked(target.ip_literal, networks):
            raise _blocked()
        return [target.ip_literal]

    try:
        raw_addresses = await asyncio.wait_for(resolver(target.host), timeout=timeout_seconds)
    except (OSError, TimeoutError, UnicodeError) as exc:
        raise UrlPolicyError(ErrorCode.DESTINATION_UNRESOLVABLE, "The destination host could not be resolved.") from exc

    addresses: list[IPAddress] = []
    for raw in raw_addresses:
        try:
            addresses.append(ipaddress.ip_address(raw.split("%", 1)[0]))
        except ValueError:
            raise _blocked() from None
    if not addresses:
        raise UrlPolicyError(ErrorCode.DESTINATION_UNRESOLVABLE, "The destination host could not be resolved.")
    if any(is_address_blocked(address, networks) for address in addresses):
        raise _blocked()
    return addresses
