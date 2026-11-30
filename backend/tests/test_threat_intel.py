"""Tests for threat-intelligence providers and the enrichment service (no real network access)."""

import asyncio
import json
from collections.abc import Callable, Mapping
from typing import Any
from urllib.parse import parse_qs

import fakeredis
import httpx
import pytest

from src.core_specs.configuration.config_loader import AppSettings
from src.models.analysis_models import Confidence, ThreatIntelMatch, ThreatIntelScope
from src.services.threat_intel import (
    GoogleSafeBrowsingProvider,
    LookupTargets,
    ProviderUnavailableError,
    ThreatIntelService,
    UrlhausProvider,
    build_threat_intel_service,
    comparable_url,
)
from src.worker.indicators import threat_intel_indicators

Handler = Callable[[httpx.Request], httpx.Response]


def _client(handler: Handler) -> Callable[[], httpx.AsyncClient]:
    return lambda: httpx.AsyncClient(transport=httpx.MockTransport(handler))


def _settings(urlhaus_key: str | None = "test-key", gsb_key: str | None = None, gsb: bool = False) -> AppSettings:
    environ = {}
    if urlhaus_key:
        environ["ABUSE_CH_AUTH_KEY"] = urlhaus_key
    if gsb_key:
        environ["GOOGLE_SAFE_BROWSING_API_KEY"] = gsb_key
    from src.core_specs.configuration.config_loader import load_settings

    configured = load_settings(environ=environ)
    configured.threat_intel.providers.google_safe_browsing.enabled = gsb
    return configured


TARGETS = LookupTargets.from_urls(
    ["https://short.test/abc", "https://evil.test/payload.apk?token=secret#x", None, "mailto:x"], max_items=6
)


def urlhaus_handler(responses: Mapping[str, Mapping[str, Any]], seen: list[dict[str, str]]) -> Handler:
    def handle(request: httpx.Request) -> httpx.Response:
        form = {key: values[0] for key, values in parse_qs(request.content.decode()).items()}
        seen.append({"path": request.url.path, "auth": request.headers.get("Auth-Key", ""), **form})
        return httpx.Response(200, json=responses.get(form.get("host", ""), {"query_status": "no_results"}))

    return handle


"""TARGETS-----------------------------------------------------------"""


def test_lookup_targets_deduplicate_and_skip_non_web() -> None:
    assert TARGETS.urls == ("https://short.test/abc", "https://evil.test/payload.apk?token=secret#x")
    assert TARGETS.hosts == ("short.test", "evil.test")
    limited = LookupTargets.from_urls([f"https://h{i}.test/" for i in range(10)], max_items=3)
    assert len(limited.urls) == 3 and len(limited.hosts) == 3
    assert TARGETS.cache_key("urlhaus") == TARGETS.cache_key("urlhaus")
    assert TARGETS.cache_key("urlhaus") != TARGETS.cache_key("google_safe_browsing")


def test_comparable_url() -> None:
    assert comparable_url("HTTPS://Evil.Test/a?b=1#frag") == "https://evil.test/a?b=1"
    assert comparable_url("https://evil.test") == "https://evil.test/"


"""URLHAUS-----------------------------------------------------------"""


async def test_urlhaus_sends_only_hostnames_and_matches_exact_url_locally() -> None:
    seen: list[dict[str, str]] = []
    responses = {
        "evil.test": {
            "query_status": "ok",
            "urlhaus_reference": "https://urlhaus.abuse.ch/host/evil.test/",
            "urls": [
                {
                    "url": "https://evil.test/payload.apk?token=secret",
                    "url_status": "online",
                    "threat": "malware_download",
                },
                {"url": "https://evil.test/other", "url_status": "offline", "threat": "malware_download"},
            ],
        }
    }
    provider = UrlhausProvider(_settings().threat_intel.providers.urlhaus)
    async with _client(urlhaus_handler(responses, seen))() as client:
        matches = await provider.lookup(TARGETS, client)

    assert [entry["host"] for entry in seen] == ["short.test", "evil.test"]
    assert all(entry["path"] == "/v1/host/" and entry["auth"] == "test-key" for entry in seen)
    assert all(set(entry) == {"path", "auth", "host"} for entry in seen)
    assert not any("token" in value or "/payload" in value for entry in seen for value in entry.values())

    url_match = next(m for m in matches if m.scope is ThreatIntelScope.URL)
    assert (url_match.confidence, url_match.active, url_match.type) == (Confidence.HIGH, True, "malware_download")
    host_match = next(m for m in matches if m.scope is ThreatIntelScope.HOST)
    assert (host_match.confidence, host_match.active) == (Confidence.MEDIUM, True)


async def test_urlhaus_offline_only_host_is_low_confidence() -> None:
    responses = {
        "short.test": {"query_status": "ok", "urls": [{"url": "https://short.test/old", "url_status": "offline"}]}
    }
    provider = UrlhausProvider(_settings().threat_intel.providers.urlhaus)
    async with _client(urlhaus_handler(responses, []))() as client:
        matches = await provider.lookup(TARGETS, client)
    assert len(matches) == 1
    assert (matches[0].scope, matches[0].active, matches[0].confidence) == (
        ThreatIntelScope.HOST,
        False,
        Confidence.LOW,
    )


async def test_urlhaus_shared_platform_host_reports_are_weak() -> None:
    responses = {
        "short.test": {
            "query_status": "ok",
            "url_count": "4321",
            "urls": [{"url": "https://short.test/someone-elses-file", "url_status": "online"}],
        }
    }
    provider = UrlhausProvider(_settings().threat_intel.providers.urlhaus)
    async with _client(urlhaus_handler(responses, []))() as client:
        matches = await provider.lookup(TARGETS, client)
    assert [(m.scope, m.active, m.confidence) for m in matches] == [(ThreatIntelScope.HOST, False, Confidence.LOW)]


async def test_urlhaus_no_results_and_invalid_host() -> None:
    responses = {"evil.test": {"query_status": "invalid_host"}}
    provider = UrlhausProvider(_settings().threat_intel.providers.urlhaus)
    async with _client(urlhaus_handler(responses, []))() as client:
        assert await provider.lookup(TARGETS, client) == []


@pytest.mark.parametrize(
    "response",
    [
        httpx.Response(401, json={}),
        httpx.Response(403, json={"query_status": "unknown_auth_key"}),
        httpx.Response(200, json={"query_status": "unexpected"}),
        httpx.Response(200, text="<html>not json</html>"),
        httpx.Response(500, json={"query_status": "ok"}),
        httpx.Response(200, json=["not", "an", "object"]),
    ],
)
async def test_urlhaus_errors_raise_unavailable(response: httpx.Response) -> None:
    provider = UrlhausProvider(_settings().threat_intel.providers.urlhaus)
    async with _client(lambda request: response)() as client:
        with pytest.raises(ProviderUnavailableError):
            await provider.lookup(TARGETS, client)


async def test_urlhaus_network_error_and_missing_key() -> None:
    def fail(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("down")

    provider = UrlhausProvider(_settings().threat_intel.providers.urlhaus)
    async with _client(fail)() as client:
        with pytest.raises(ProviderUnavailableError, match="ConnectError"):
            await provider.lookup(TARGETS, client)
        with pytest.raises(ProviderUnavailableError, match="not configured"):
            await UrlhausProvider(_settings(urlhaus_key=None).threat_intel.providers.urlhaus).lookup(TARGETS, client)


"""GOOGLE SAFE BROWSING-----------------------------------------------------------"""


async def test_safe_browsing_request_and_matches() -> None:
    captured: list[httpx.Request] = []

    def handle(request: httpx.Request) -> httpx.Response:
        captured.append(request)
        return httpx.Response(200, json={"matches": [{"threatType": "SOCIAL_ENGINEERING"}, "garbage"]})

    provider = GoogleSafeBrowsingProvider(
        _settings(gsb_key="g-key", gsb=True).threat_intel.providers.google_safe_browsing, "1.0"
    )
    async with _client(handle)() as client:
        matches = await provider.lookup(TARGETS, client)
    body = json.loads(captured[0].content)
    assert captured[0].url.params["key"] == "g-key"
    assert body["client"]["clientId"] == "quisby-rhinestone"
    assert [entry["url"] for entry in body["threatInfo"]["threatEntries"]] == list(TARGETS.urls)
    assert [(m.type, m.scope, m.confidence) for m in matches] == [
        ("social_engineering", ThreatIntelScope.URL, Confidence.HIGH)
    ]


async def test_safe_browsing_no_match_and_errors() -> None:
    provider = GoogleSafeBrowsingProvider(
        _settings(gsb_key="g-key", gsb=True).threat_intel.providers.google_safe_browsing, "1.0"
    )
    async with _client(lambda request: httpx.Response(200, json={}))() as client:
        assert await provider.lookup(TARGETS, client) == []
    async with _client(lambda request: httpx.Response(400, json={"error": {}}))() as client:
        with pytest.raises(ProviderUnavailableError):
            await provider.lookup(TARGETS, client)
    unconfigured = GoogleSafeBrowsingProvider(_settings(gsb=True).threat_intel.providers.google_safe_browsing, "1.0")
    async with _client(lambda request: httpx.Response(200, json={}))() as client:
        with pytest.raises(ProviderUnavailableError, match="not configured"):
            await unconfigured.lookup(TARGETS, client)


"""SERVICE-----------------------------------------------------------"""


class StaticProvider:
    def __init__(self, name: str, matches: list[ThreatIntelMatch] | None = None, error: BaseException | None = None):
        self.name = name
        self.matches = matches or []
        self.error = error
        self.calls = 0

    async def lookup(self, targets: LookupTargets, client: httpx.AsyncClient) -> list[ThreatIntelMatch]:
        self.calls += 1
        if self.error:
            raise self.error
        return self.matches


class SlowProvider(StaticProvider):
    async def lookup(self, targets: LookupTargets, client: httpx.AsyncClient) -> list[ThreatIntelMatch]:
        await asyncio.sleep(1)
        return []


MATCH = ThreatIntelMatch(source="a", type="malware_download", confidence=Confidence.HIGH)


async def test_service_degrades_per_provider() -> None:
    service = ThreatIntelService(
        [
            StaticProvider("a", [MATCH]),
            StaticProvider("b", error=ProviderUnavailableError("nope")),
            StaticProvider("c", error=RuntimeError("bug")),
            SlowProvider("d"),
        ],
        _client(lambda request: httpx.Response(200)),
        timeout_seconds=0.05,
    )
    result = await service.check(TARGETS, unavailable=["e"])
    assert result.sources_checked == ["a"]
    assert result.sources_failed == ["e", "b", "c", "d"]
    assert result.matches == [MATCH]
    assert result.checked_at is not None


async def test_service_without_providers_or_targets() -> None:
    empty = ThreatIntelService([], _client(lambda request: httpx.Response(200)), timeout_seconds=1)
    assert (await empty.check(TARGETS, unavailable=["urlhaus"])).sources_failed == ["urlhaus"]
    provider = StaticProvider("a", [MATCH])
    service = ThreatIntelService([provider], _client(lambda request: httpx.Response(200)), timeout_seconds=1)
    result = await service.check(LookupTargets(urls=(), hosts=()))
    assert result.sources_checked == [] and provider.calls == 0


async def test_service_caches_results_briefly() -> None:
    redis = fakeredis.FakeAsyncRedis()
    provider = StaticProvider("a", [MATCH])
    service = ThreatIntelService(
        [provider], _client(lambda request: httpx.Response(200)), timeout_seconds=1, cache=redis, cache_ttl_seconds=60
    )
    first = await service.check(TARGETS)
    second = await service.check(TARGETS)
    assert provider.calls == 1
    assert first.matches == second.matches == [MATCH]
    assert 0 < await redis.ttl(TARGETS.cache_key("a")) <= 60
    await redis.set(TARGETS.cache_key("a"), b"{corrupt", ex=60)
    await service.check(TARGETS)
    assert provider.calls == 2


async def test_failures_are_not_cached() -> None:
    redis = fakeredis.FakeAsyncRedis()
    provider = StaticProvider("a", error=ProviderUnavailableError("down"))
    service = ThreatIntelService(
        [provider], _client(lambda request: httpx.Response(200)), timeout_seconds=1, cache=redis, cache_ttl_seconds=60
    )
    await service.check(TARGETS)
    await service.check(TARGETS)
    assert provider.calls == 2
    assert await redis.keys("ti:*") == []


def test_build_service_reports_unconfigured_providers() -> None:
    service, unavailable = build_threat_intel_service(_settings(urlhaus_key=None, gsb=True))
    assert service.provider_names == []
    assert unavailable == ["urlhaus", "google_safe_browsing"]
    service, unavailable = build_threat_intel_service(_settings(gsb_key="k", gsb=True))
    assert service.provider_names == ["urlhaus", "google_safe_browsing"]
    assert unavailable == []
    disabled = _settings()
    disabled.threat_intel.providers.urlhaus.enabled = False
    assert build_threat_intel_service(disabled)[0].provider_names == []


async def test_default_client_uses_egress_proxy(monkeypatch: pytest.MonkeyPatch) -> None:
    configured = _settings()
    configured.worker.egress_proxy_url = "http://egress-proxy:3128"
    captured: dict[str, object] = {}
    original = httpx.AsyncClient.__init__

    def spy(self: httpx.AsyncClient, **kwargs: object) -> None:
        captured.update(kwargs)
        original(self, **kwargs)  # type: ignore[arg-type]

    monkeypatch.setattr(httpx.AsyncClient, "__init__", spy)
    service, _ = build_threat_intel_service(configured)
    async with service._client_factory():
        pass
    assert captured["proxy"] == "http://egress-proxy:3128"
    assert captured["follow_redirects"] is False
    assert captured["trust_env"] is False


"""INDICATORS-----------------------------------------------------------"""


def test_threat_intel_indicators() -> None:
    from src.models.analysis_models import ThreatIntelResult

    assert threat_intel_indicators(None) == []
    exact = ThreatIntelResult(
        matches=[
            ThreatIntelMatch(source="urlhaus", type="malware_download", confidence=Confidence.HIGH, active=True),
            ThreatIntelMatch(
                source="urlhaus",
                type="malware_download",
                confidence=Confidence.MEDIUM,
                scope=ThreatIntelScope.HOST,
                active=True,
            ),
            ThreatIntelMatch(source="google_safe_browsing", type="social_engineering", confidence=Confidence.HIGH),
        ]
    )
    indicators = threat_intel_indicators(exact)
    assert [i.code for i in indicators] == ["known_malicious_url", "reputation_list_match"]
    assert "URLhaus" in indicators[0].message
    assert "social engineering" in indicators[1].message

    offline_exact = ThreatIntelResult(
        matches=[
            ThreatIntelMatch(source="urlhaus", type="malware_download", confidence=Confidence.HIGH, active=False),
            ThreatIntelMatch(
                source="urlhaus", type="m", confidence=Confidence.LOW, scope=ThreatIntelScope.HOST, active=False
            ),
        ]
    )
    assert [i.code for i in threat_intel_indicators(offline_exact)] == ["previously_reported_url"]

    online_host = ThreatIntelResult(
        matches=[
            ThreatIntelMatch(
                source="urlhaus", type="m", confidence=Confidence.MEDIUM, scope=ThreatIntelScope.HOST, active=True
            )
        ]
    )
    assert [i.code for i in threat_intel_indicators(online_host)] == ["host_serving_malware"]
    offline_host = ThreatIntelResult(
        matches=[
            ThreatIntelMatch(
                source="urlhaus", type="m", confidence=Confidence.LOW, scope=ThreatIntelScope.HOST, active=False
            )
        ]
    )
    assert [i.code for i in threat_intel_indicators(offline_host)] == ["host_malware_history"]
