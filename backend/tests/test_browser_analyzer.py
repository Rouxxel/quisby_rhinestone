"""
Integration tests for the sandbox browser analyzer using real headless Chromium.

Chromium resolves ``*.fixture.test`` to the local fixture server. The
destination policy sees those hosts through a fake resolver: most resolve to
a public address, while ``internal.fixture.test`` resolves to a private one,
so policy enforcement can be verified without touching real networks.
"""

from collections.abc import Iterator, Sequence
from pathlib import Path

import pytest

from src.core_specs.configuration.config_loader import AppSettings, settings
from src.worker.browser_analyzer import PlaywrightBrowserAnalyzer, clean_text, file_type_of
from src.worker.evidence import (
    NavigationBlockedError,
    NavigationError,
    NavigationTimeoutError,
    NavigationUnresolvableError,
)
from tests.fixture_site import FixtureSite, serve_fixture_site


def _chromium_available() -> bool:
    try:
        from playwright.sync_api import sync_playwright

        with sync_playwright() as playwright:
            return Path(playwright.chromium.executable_path).exists()
    except Exception:
        return False


pytestmark = [
    pytest.mark.browser,
    pytest.mark.skipif(not _chromium_available(), reason="Playwright Chromium is not installed"),
]


async def fixture_resolver(host: str) -> Sequence[str]:
    if host == "internal.fixture.test":
        return ["10.0.0.7"]
    if host.endswith(".fixture.test") or host.endswith(".other.test"):
        return ["93.184.216.34"]
    raise OSError("NXDOMAIN")


@pytest.fixture(scope="module")
def site() -> Iterator[FixtureSite]:
    with serve_fixture_site() as fixture:
        yield fixture


@pytest.fixture
def test_settings(site: FixtureSite) -> AppSettings:
    configured = settings.model_copy(deep=True)
    configured.ssrf_policy.allowed_ports = [80, 443, site.port]
    configured.analysis.navigation_timeout_seconds = 4
    configured.analysis.max_redirects = 5
    configured.analysis.max_response_bytes = 512 * 1024
    configured.worker.settle_time_seconds = 0.7
    configured.worker.egress_proxy_url = None
    return configured


@pytest.fixture
def analyzer(test_settings: AppSettings) -> PlaywrightBrowserAnalyzer:
    return PlaywrightBrowserAnalyzer(
        test_settings,
        fixture_resolver,
        extra_browser_args=["--host-resolver-rules=MAP *.fixture.test 127.0.0.1, MAP *.other.test 127.0.0.1"],
    )


async def test_plain_page_evidence(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/plain"))
    assert evidence.final_url == site.url("/plain")
    assert evidence.final_status == 200
    assert evidence.title == "Plain page"
    assert evidence.visible_text == "Hello from the fixture."
    assert [hop.url for hop in evidence.redirects] == [site.url("/plain")]
    assert evidence.tls is None
    assert evidence.blocked_requests == 0
    assert evidence.screenshot is not None and evidence.screenshot.startswith(b"\xff\xd8\xff")
    assert evidence.screenshot_content_type == "image/jpeg"
    assert len(evidence.screenshot) <= settings.analysis.screenshot_max_bytes


async def test_redirect_chain_is_recorded(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/r1"))
    assert [(hop.url, hop.status_code) for hop in evidence.redirects] == [
        (site.url("/r1"), 302),
        (site.url("/r2"), 302),
        (site.url("/plain", host="other.fixture.test"), 200),
    ]
    assert evidence.final_url == site.url("/plain", host="other.fixture.test")


@pytest.mark.parametrize(
    ("path", "secret"),
    [("/to-internal-host", "/secret"), ("/to-loopback", "/secret"), ("/to-metadata", "/latest")],
)
async def test_redirect_to_prohibited_destination_is_blocked(
    analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite, path: str, secret: str
) -> None:
    site.hits.clear()
    with pytest.raises(NavigationBlockedError):
        await analyzer.analyze(site.url(path))
    assert site.was_requested(path)
    assert not site.was_requested(secret)


async def test_proxy_denied_main_document_is_blocked(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    with pytest.raises(NavigationBlockedError):
        await analyzer.analyze(site.url("/proxy-denied"))


async def test_proxy_denied_subresource_is_counted(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/proxy-denied-subresource"))
    assert evidence.blocked_requests == 1
    assert evidence.visible_text == "visible"


async def test_internal_subresources_are_blocked_but_page_completes(
    analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite
) -> None:
    site.hits.clear()
    evidence = await analyzer.analyze(site.url("/subresources-internal"))
    assert evidence.blocked_requests >= 3
    assert evidence.visible_text == "visible"
    assert not site.was_requested("/secret")


async def test_client_side_redirect_to_internal_address_is_blocked(
    analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite
) -> None:
    site.hits.clear()
    evidence = await analyzer.analyze(site.url("/client-redirect-internal"))
    assert evidence.blocked_requests >= 1
    assert not site.was_requested("/secret")


async def test_client_side_redirect_is_recorded(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/client-redirect"))
    assert evidence.client_side_redirects == 1
    assert evidence.final_url == site.url("/plain")
    assert evidence.redirects[-1].url == site.url("/plain")
    assert evidence.redirects[-1].status_code is None


async def test_redirect_loop_hits_limit(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    with pytest.raises(NavigationError, match="redirects too many times"):
        await analyzer.analyze(site.url("/loop"))


async def test_forms_are_detected(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    login = await analyzer.analyze(site.url("/login"))
    assert login.requests_credentials is True
    assert login.cross_origin_form_action is True
    pay = await analyzer.analyze(site.url("/pay"))
    assert pay.requests_payment_information is True
    otp = await analyzer.analyze(site.url("/otp"))
    assert otp.requests_one_time_code is True
    plain = await analyzer.analyze(site.url("/plain"))
    assert not (plain.requests_credentials or plain.requests_payment_information or plain.requests_one_time_code)


async def test_download_is_recorded_and_discarded(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/download"))
    assert evidence.download_attempts == 1
    assert evidence.download_file_types == [".apk"]


async def test_permission_requests_are_recorded(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/permissions"))
    assert {"notifications", "geolocation"} <= set(evidence.requested_permissions)


async def test_popups_and_dialogs_are_neutralized(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    popup = await analyzer.analyze(site.url("/popup"))
    assert popup.popup_attempts == 1
    dialog = await analyzer.analyze(site.url("/dialog"))
    assert dialog.dialogs == 1
    assert dialog.screenshot is not None


async def test_hidden_iframe_is_detected(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/hidden-iframe"))
    assert evidence.hidden_iframes == 1


async def test_byte_limit(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/big"))
    assert evidence.byte_limit_reached is True


async def test_error_status_is_evidence(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    evidence = await analyzer.analyze(site.url("/not-found"))
    assert evidence.final_status == 404


async def test_navigation_timeout(analyzer: PlaywrightBrowserAnalyzer, site: FixtureSite) -> None:
    with pytest.raises(NavigationTimeoutError):
        await analyzer.analyze(site.url("/slow?s=8"))


async def test_unresolvable_destination(test_settings: AppSettings) -> None:
    analyzer = PlaywrightBrowserAnalyzer(test_settings, fixture_resolver)
    with pytest.raises((NavigationBlockedError, NavigationUnresolvableError)):
        await analyzer.analyze("https://does-not-exist.invalid/")


def test_disabling_worker_dns_requires_egress_proxy(test_settings: AppSettings) -> None:
    with pytest.raises(ValueError, match="egress proxy"):
        PlaywrightBrowserAnalyzer(test_settings, None)
    test_settings.worker.egress_proxy_url = "http://egress-proxy:3128"
    PlaywrightBrowserAnalyzer(test_settings, None)


@pytest.mark.parametrize(
    ("value", "limit", "expected"),
    [
        (None, 10, None),
        ("   ", 10, None),
        ("a\x00b\tc\n\nd", 20, "ab c d"),
        ("abcdefghijkl", 5, "abcd…"),
    ],
)
def test_clean_text(value: str | None, limit: int, expected: str | None) -> None:
    assert clean_text(value, limit) == expected


@pytest.mark.parametrize(
    ("name", "expected"),
    [("update.APK", ".apk"), ("invoice.pdf.exe", ".exe"), ("noext", "unknown"), ("x.<script>", "unknown")],
)
def test_file_type_of(name: str, expected: str) -> None:
    assert file_type_of(name) == expected
