"""Tests for URL normalization and the SSRF destination policy."""

import ipaddress
from collections.abc import Sequence

import pytest

from src.core_specs.configuration.config_loader import settings
from src.models.error_models import ErrorCode
from src.security.url_policy import (
    UrlPolicyError,
    check_destination,
    is_address_blocked,
    normalize_url,
    parse_legacy_ipv4,
)

POLICY = settings.ssrf_policy
MAX_LENGTH = settings.analysis.max_url_length


def _normalize(url: str) -> str:
    return normalize_url(url, POLICY, MAX_LENGTH).url


def _error(url: str) -> UrlPolicyError:
    with pytest.raises(UrlPolicyError) as info:
        normalize_url(url, POLICY, MAX_LENGTH)
    return info.value


def _resolver(mapping: dict[str, Sequence[str]]):  # type: ignore[no-untyped-def]
    async def resolve(host: str) -> Sequence[str]:
        if host not in mapping:
            raise OSError("NXDOMAIN")
        return mapping[host]

    return resolve


"""NORMALIZATION-----------------------------------------------------------"""


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("https://Example.COM", "https://example.com/"),
        ("HTTPS://example.com/Path?q=1#frag", "https://example.com/Path?q=1"),
        ("http://example.com:80/a", "http://example.com/a"),
        ("https://example.com:443/a", "https://example.com/a"),
        ("https://example.com./", "https://example.com/"),
        ("  https://example.com/  ", "https://example.com/"),
        ("https://bücher.de/", "https://xn--bcher-kva.de/"),
        ("https://xn--bcher-kva.de/", "https://xn--bcher-kva.de/"),
        ("https://sub_domain.example.com/", "https://sub_domain.example.com/"),
        ("https://93.184.216.34/", "https://93.184.216.34/"),
        ("https://[2606:2800:220:1:248:1893:25c8:1946]/", "https://[2606:2800:220:1:248:1893:25c8:1946]/"),
    ],
)
def test_normalization(raw: str, expected: str) -> None:
    assert _normalize(raw) == expected


def test_canonical_hash_is_stable_and_prefixed() -> None:
    first = normalize_url("https://Example.com#a", POLICY, MAX_LENGTH)
    second = normalize_url("https://example.com/", POLICY, MAX_LENGTH)
    assert first.canonical_hash == second.canonical_hash
    assert first.canonical_hash.startswith("sha256:")
    assert len(first.canonical_hash) == len("sha256:") + 64


@pytest.mark.parametrize(
    ("raw", "code"),
    [
        ("ftp://example.com/file", ErrorCode.UNSUPPORTED_URL_SCHEME),
        ("javascript:alert(1)", ErrorCode.UNSUPPORTED_URL_SCHEME),
        ("file:///etc/passwd", ErrorCode.UNSUPPORTED_URL_SCHEME),
        ("data:text/html,<script>", ErrorCode.UNSUPPORTED_URL_SCHEME),
        ("intent://scan/#Intent;scheme=zxing;end", ErrorCode.UNSUPPORTED_URL_SCHEME),
        ("example.com/path", ErrorCode.INVALID_URL),
        ("https:example.com", ErrorCode.INVALID_URL),
        ("https:///path", ErrorCode.INVALID_URL),
        ("https://exa mple.com", ErrorCode.INVALID_URL),
        ("https://example.com/\x00", ErrorCode.INVALID_URL),
        ("https://example.com\\@evil.com", ErrorCode.INVALID_URL),
        ("https://[::1", ErrorCode.INVALID_URL),
        ("https://example.com:99999/", ErrorCode.INVALID_URL),
        ("https://example.com:abc/", ErrorCode.INVALID_URL),
        ("https://-bad-.example.com/", ErrorCode.INVALID_URL),
        ("https://exa%6dple.com/", ErrorCode.INVALID_URL),
        ("https://" + "a" * 64 + ".com/", ErrorCode.INVALID_URL),
        ("https://user:pass@example.com/", ErrorCode.URL_CREDENTIALS_NOT_ALLOWED),
        ("https://user@example.com/", ErrorCode.URL_CREDENTIALS_NOT_ALLOWED),
        ("https://example.com@127.0.0.1/", ErrorCode.URL_CREDENTIALS_NOT_ALLOWED),
        ("", ErrorCode.INVALID_URL),
    ],
)
def test_rejected_urls(raw: str, code: ErrorCode) -> None:
    assert _error(raw).code is code


def test_url_too_long() -> None:
    error = _error("https://example.com/" + "a" * MAX_LENGTH)
    assert error.code is ErrorCode.URL_TOO_LONG
    assert error.status_code == 400


@pytest.mark.parametrize(
    "raw",
    [
        # Loopback in every notation
        "http://127.0.0.1/",
        "http://127.1/",
        "http://2130706433/",
        "http://0x7f000001/",
        "http://0x7f.0x0.0x0.0x1/",
        "http://0177.0.0.1/",
        "http://017700000001/",
        "http://127.0.0.1./",
        "http://[::1]/",
        "http://[0:0:0:0:0:0:0:1]/",
        "http://[::ffff:127.0.0.1]/",
        "http://[::ffff:7f00:1]/",
        "http://0/",
        "http://0.0.0.0/",
        # Private, link-local, metadata, CGNAT, reserved
        "http://10.0.0.1/",
        "http://172.16.5.4/",
        "http://192.168.1.1/",
        "http://169.254.169.254/latest/meta-data/",
        "http://[fe80::1]/",
        "http://[fd00::1]/",
        "http://100.64.0.1/",
        "http://198.18.0.1/",
        "http://192.0.2.1/",
        "http://224.0.0.1/",
        "http://255.255.255.255/",
        "http://[2002:7f00:1::]/",
        "http://[2001:db8::1]/",
        # Blocked hostnames and suffixes
        "http://localhost/",
        "http://LOCALHOST./",
        "http://api.localhost/",
        "http://metadata.google.internal/computeMetadata/v1/",
        "http://printer.local/",
        "http://router.home.arpa/",
        "http://intranet/",
        "http://metadata/",
        # Ports
        "http://example.com:8080/",
        "https://example.com:22/",
        "http://example.com:6379/",
    ],
)
def test_destinations_blocked_by_policy(raw: str) -> None:
    error = _error(raw)
    assert error.code is ErrorCode.DESTINATION_POLICY_BLOCKED
    assert error.status_code == 403


@pytest.mark.parametrize(
    "raw",
    ["http://08.0.0.1/", "http://0x1g.1.1.1/", "http://1.2.3.4.5/", "http://256.1.1.1/", "http://1.2.3.400/"],
)
def test_malformed_numeric_hosts_are_invalid(raw: str) -> None:
    assert _error(raw).code is ErrorCode.INVALID_URL


"""LEGACY IPV4 PARSING-----------------------------------------------------------"""


@pytest.mark.parametrize(
    ("host", "expected"),
    [
        ("127.0.0.1", "127.0.0.1"),
        ("127.1", "127.0.0.1"),
        ("10.1.2", "10.1.0.2"),
        ("2130706433", "127.0.0.1"),
        ("0x7f000001", "127.0.0.1"),
        ("0177.0.0.01", "127.0.0.1"),
        ("8.8.8.8", "8.8.8.8"),
    ],
)
def test_parse_legacy_ipv4(host: str, expected: str) -> None:
    assert str(parse_legacy_ipv4(host)) == expected


@pytest.mark.parametrize("host", ["example.com", "cafe.be", "a1.be", "1e100.net", "deadbeef"])
def test_parse_legacy_ipv4_ignores_domain_names(host: str) -> None:
    assert parse_legacy_ipv4(host) is None


"""ADDRESS CHECKS-----------------------------------------------------------"""


@pytest.mark.parametrize(
    ("address", "blocked"),
    [
        ("8.8.8.8", False),
        ("93.184.216.34", False),
        ("2606:4700:4700::1111", False),
        ("127.0.0.1", True),
        ("10.10.10.10", True),
        ("169.254.169.254", True),
        ("::1", True),
        ("::ffff:10.0.0.1", True),
        ("::ffff:8.8.8.8", True),
        ("2002:0a00:0001::1", True),
        ("2001:0:4136:e378:8000:63bf:f5ff:fffe", True),
        ("ff02::1", True),
    ],
)
def test_is_address_blocked(address: str, blocked: bool) -> None:
    assert is_address_blocked(ipaddress.ip_address(address), POLICY.networks) is blocked


"""DNS CHECKS-----------------------------------------------------------"""


async def test_public_resolution_is_allowed() -> None:
    target = normalize_url("https://example.com/", POLICY, MAX_LENGTH)
    resolver = _resolver({"example.com": ["93.184.216.34", "2606:2800:220:1:248:1893:25c8:1946"]})
    addresses = await check_destination(target, POLICY, resolver)
    assert [str(address) for address in addresses] == ["93.184.216.34", "2606:2800:220:1:248:1893:25c8:1946"]


@pytest.mark.parametrize(
    "addresses",
    [["127.0.0.1"], ["10.0.0.5"], ["169.254.169.254"], ["93.184.216.34", "192.168.0.10"], ["::1"], ["fe80::1%eth0"]],
)
async def test_dns_pointing_to_internal_addresses_is_blocked(addresses: list[str]) -> None:
    target = normalize_url("https://rebind.attacker.test/", POLICY, MAX_LENGTH)
    with pytest.raises(UrlPolicyError) as info:
        await check_destination(target, POLICY, _resolver({"rebind.attacker.test": addresses}))
    assert info.value.code is ErrorCode.DESTINATION_POLICY_BLOCKED


async def test_unresolvable_host() -> None:
    target = normalize_url("https://does-not-exist.test/", POLICY, MAX_LENGTH)
    with pytest.raises(UrlPolicyError) as info:
        await check_destination(target, POLICY, _resolver({}))
    assert info.value.code is ErrorCode.DESTINATION_UNRESOLVABLE


async def test_empty_resolution_is_unresolvable() -> None:
    target = normalize_url("https://empty.test/", POLICY, MAX_LENGTH)
    with pytest.raises(UrlPolicyError) as info:
        await check_destination(target, POLICY, _resolver({"empty.test": []}))
    assert info.value.code is ErrorCode.DESTINATION_UNRESOLVABLE


async def test_garbage_resolution_is_blocked() -> None:
    target = normalize_url("https://weird.test/", POLICY, MAX_LENGTH)
    with pytest.raises(UrlPolicyError) as info:
        await check_destination(target, POLICY, _resolver({"weird.test": ["not-an-ip"]}))
    assert info.value.code is ErrorCode.DESTINATION_POLICY_BLOCKED


async def test_resolution_timeout() -> None:
    import asyncio

    async def slow(host: str) -> Sequence[str]:
        await asyncio.sleep(1)
        return ["93.184.216.34"]

    target = normalize_url("https://slow.test/", POLICY, MAX_LENGTH)
    with pytest.raises(UrlPolicyError) as info:
        await check_destination(target, POLICY, slow, timeout_seconds=0.01)
    assert info.value.code is ErrorCode.DESTINATION_UNRESOLVABLE


async def test_ip_literal_skips_dns() -> None:
    target = normalize_url("https://93.184.216.34/", POLICY, MAX_LENGTH)

    async def must_not_resolve(host: str) -> Sequence[str]:
        raise AssertionError("resolver must not be called for IP literals")

    assert [str(a) for a in await check_destination(target, POLICY, must_not_resolve)] == ["93.184.216.34"]


async def test_system_resolver_resolves_localhost_to_blocked_address() -> None:
    from src.security.url_policy import system_resolver

    addresses = await system_resolver("localhost")
    assert addresses
    assert all(is_address_blocked(ipaddress.ip_address(a.split("%")[0]), POLICY.networks) for a in addresses)
