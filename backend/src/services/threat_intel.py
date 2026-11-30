"""
#############################################################################
### Threat intelligence file
###
### @file threat_intel.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Threat-intelligence enrichment with provider isolation, timeouts, brief
caching, and explicit degradation.

Providers:
    * URLhaus (abuse.ch): only **hostnames** are sent. Exact-link matches are
      determined locally by comparing the analyzed URLs with the malware URLs
      URLhaus returns for each host, so paths and query strings (which may
      contain personal tokens) never leave the service.
    * Google Safe Browsing Lookup API v4 (optional, disabled by default): sends
      full URLs. Its terms restrict it to non-commercial use.

A provider that is disabled, unconfigured, slow, or failing is reported in
``sources_failed``; the absence of matches is never treated as proof that a
link is trustworthy.
"""

# Native imports
import asyncio
import hashlib
import json
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from typing import Any, Protocol
from urllib.parse import urlsplit, urlunsplit

# Third-party imports
import httpx
from pydantic import TypeAdapter, ValidationError
from redis.asyncio import Redis

# Other files imports
from src.core_specs.configuration.config_loader import AppSettings, GoogleSafeBrowsingSettings, UrlhausSettings
from src.models.analysis_models import Confidence, ThreatIntelMatch, ThreatIntelResult, ThreatIntelScope, utc_now
from src.utils.custom_logger import log_handler

USER_AGENT = "quisby-rhinestone-analysis"

# Hosts with this many URLhaus reports are shared platforms (file or code hosting); their reports
# cannot be attributed to the analyzed link, so they only count as weak history
SHARED_HOST_REPORT_COUNT = 50
_MATCH_LIST = TypeAdapter(list[ThreatIntelMatch])


class ProviderUnavailableError(Exception):
    """A provider could not answer (unconfigured, unauthorized, failing, or malformed response)."""


@dataclass(frozen=True)
class LookupTargets:
    """What to check: every URL and host the link passed through."""

    urls: tuple[str, ...]
    hosts: tuple[str, ...]

    @classmethod
    def from_urls(cls, urls: Sequence[str | None], max_items: int) -> "LookupTargets":
        clean = list(dict.fromkeys(url for url in urls if url and url.startswith(("http://", "https://"))))
        hosts = list(dict.fromkeys(host for host in (_host(url) for url in clean) if host))
        return cls(urls=tuple(clean[:max_items]), hosts=tuple(hosts[:max_items]))

    def cache_key(self, provider: str) -> str:
        digest = hashlib.sha256(json.dumps([self.urls, self.hosts]).encode()).hexdigest()
        return f"ti:{provider}:{digest}"


def _host(url: str) -> str:
    try:
        return (urlsplit(url).hostname or "").lower()
    except ValueError:
        return ""


def comparable_url(url: str) -> str:
    """Normalize a URL for local equality checks (case-insensitive scheme/host, no fragment)."""
    try:
        parts = urlsplit(url.strip())
    except ValueError:
        return url.strip()
    return urlunsplit((parts.scheme.lower(), parts.netloc.lower(), parts.path or "/", parts.query, ""))


class ThreatIntelProvider(Protocol):
    name: str

    async def lookup(self, targets: LookupTargets, client: httpx.AsyncClient) -> list[ThreatIntelMatch]:
        """Return matches or raise ``ProviderUnavailableError``."""
        ...


"""PROVIDERS-----------------------------------------------------------"""


class UrlhausProvider:
    """abuse.ch URLhaus host lookups (hostnames only)."""

    name = "urlhaus"

    def __init__(self, provider_settings: UrlhausSettings) -> None:
        self._settings = provider_settings

    async def lookup(self, targets: LookupTargets, client: httpx.AsyncClient) -> list[ThreatIntelMatch]:
        if self._settings.auth_key is None:
            raise ProviderUnavailableError("URLhaus Auth-Key is not configured")
        auth_key = self._settings.auth_key.get_secret_value()
        wanted = {comparable_url(url) for url in targets.urls}
        matches: list[ThreatIntelMatch] = []
        for host in targets.hosts:
            body = await self._query_host(host, client, auth_key)
            matches.extend(self._parse(body, wanted))
        return matches

    async def _query_host(self, host: str, client: httpx.AsyncClient, auth_key: str) -> dict[str, Any]:
        try:
            response = await client.post(
                f"{self._settings.api_url}/host/",
                data={"host": host},
                headers={"Auth-Key": auth_key},
            )
            body = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ProviderUnavailableError(f"URLhaus request failed: {type(exc).__name__}") from exc
        if response.status_code != 200 or not isinstance(body, dict):
            raise ProviderUnavailableError(f"URLhaus answered HTTP {response.status_code}")
        status = body.get("query_status")
        if status in ("ok", "no_results", "invalid_host"):
            return body
        raise ProviderUnavailableError(f"URLhaus query status {status!r}")

    def _parse(self, body: dict[str, Any], wanted: set[str]) -> list[ThreatIntelMatch]:
        if body.get("query_status") != "ok":
            return []
        entries = [entry for entry in body.get("urls") or [] if isinstance(entry, dict)]
        reference = body.get("urlhaus_reference") if isinstance(body.get("urlhaus_reference"), str) else None
        matches: list[ThreatIntelMatch] = []
        for entry in entries:
            if comparable_url(str(entry.get("url", ""))) in wanted:
                matches.append(
                    ThreatIntelMatch(
                        source=self.name,
                        type=str(entry.get("threat") or "malware_download"),
                        confidence=Confidence.HIGH,
                        scope=ThreatIntelScope.URL,
                        active=entry.get("url_status") == "online",
                        reference=entry.get("urlhaus_reference")
                        if isinstance(entry.get("urlhaus_reference"), str)
                        else None,
                    )
                )
        if not entries:
            return matches
        try:
            report_count = int(body.get("url_count") or len(entries))
        except (TypeError, ValueError):
            report_count = len(entries)
        shared_platform = report_count >= SHARED_HOST_REPORT_COUNT
        active = not shared_platform and any(entry.get("url_status") == "online" for entry in entries)
        matches.append(
            ThreatIntelMatch(
                source=self.name,
                type="malware_download",
                confidence=Confidence.MEDIUM if active else Confidence.LOW,
                scope=ThreatIntelScope.HOST,
                active=active,
                reference=reference,
            )
        )
        return matches


class GoogleSafeBrowsingProvider:
    """Google Safe Browsing Lookup API v4 (full URLs; non-commercial use only)."""

    name = "google_safe_browsing"
    THREAT_TYPES = ("MALWARE", "SOCIAL_ENGINEERING", "UNWANTED_SOFTWARE", "POTENTIALLY_HARMFUL_APPLICATION")

    def __init__(self, provider_settings: GoogleSafeBrowsingSettings, client_version: str) -> None:
        self._settings = provider_settings
        self._client_version = client_version

    async def lookup(self, targets: LookupTargets, client: httpx.AsyncClient) -> list[ThreatIntelMatch]:
        if self._settings.api_key is None:
            raise ProviderUnavailableError("Google Safe Browsing API key is not configured")
        payload = {
            "client": {"clientId": self._settings.client_id, "clientVersion": self._client_version},
            "threatInfo": {
                "threatTypes": list(self.THREAT_TYPES),
                "platformTypes": ["ANY_PLATFORM"],
                "threatEntryTypes": ["URL"],
                "threatEntries": [{"url": url} for url in targets.urls],
            },
        }
        try:
            response = await client.post(
                f"{self._settings.api_url}/threatMatches:find",
                params={"key": self._settings.api_key.get_secret_value()},
                json=payload,
            )
            body = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise ProviderUnavailableError(f"Safe Browsing request failed: {type(exc).__name__}") from exc
        if response.status_code != 200 or not isinstance(body, dict):
            raise ProviderUnavailableError(f"Safe Browsing answered HTTP {response.status_code}")
        return [
            ThreatIntelMatch(
                source=self.name,
                type=str(match.get("threatType", "unknown")).lower(),
                confidence=Confidence.HIGH,
                scope=ThreatIntelScope.URL,
                active=True,
            )
            for match in body.get("matches") or []
            if isinstance(match, dict)
        ]


"""SERVICE-----------------------------------------------------------"""

ClientFactory = Callable[[], httpx.AsyncClient]


class ThreatIntelService:
    """Queries every enabled provider concurrently, with timeouts and a short Redis cache."""

    def __init__(
        self,
        providers: Sequence[ThreatIntelProvider],
        client_factory: ClientFactory,
        timeout_seconds: float,
        cache: Redis | None = None,
        cache_ttl_seconds: int = 0,
    ) -> None:
        self._providers = list(providers)
        self._client_factory = client_factory
        self._timeout = timeout_seconds
        self._cache = cache
        self._cache_ttl = cache_ttl_seconds

    @property
    def provider_names(self) -> list[str]:
        return [provider.name for provider in self._providers]

    async def check(self, targets: LookupTargets, unavailable: Sequence[str] = ()) -> ThreatIntelResult:
        """
        Look up ``targets`` with every provider.

        Parameters:
            targets (LookupTargets): URLs and hosts to check.
            unavailable (Sequence[str]): Providers enabled but known to be unusable.

        Returns:
            ThreatIntelResult: Matches plus the sources that answered or failed.
        """
        result = ThreatIntelResult(sources_failed=list(unavailable), checked_at=utc_now())
        if not self._providers or not (targets.urls or targets.hosts):
            return result
        async with self._client_factory() as client:
            outcomes = await asyncio.gather(*(self._run(provider, targets, client) for provider in self._providers))
        for provider, matches in zip(self._providers, outcomes, strict=True):
            if matches is None:
                result.sources_failed.append(provider.name)
            else:
                result.sources_checked.append(provider.name)
                result.matches.extend(matches)
        return result

    async def _run(
        self, provider: ThreatIntelProvider, targets: LookupTargets, client: httpx.AsyncClient
    ) -> list[ThreatIntelMatch] | None:
        key = targets.cache_key(provider.name)
        cached = await self._cache_get(key)
        if cached is not None:
            return cached
        try:
            matches = await asyncio.wait_for(provider.lookup(targets, client), timeout=self._timeout)
        except ProviderUnavailableError as exc:
            log_handler.warning("Threat-intel provider %s unavailable: %s", provider.name, exc)
            return None
        except TimeoutError:
            log_handler.warning("Threat-intel provider %s timed out", provider.name)
            return None
        except Exception as exc:
            log_handler.warning("Threat-intel provider %s failed: %s", provider.name, type(exc).__name__)
            return None
        await self._cache_set(key, matches)
        return matches

    async def _cache_get(self, key: str) -> list[ThreatIntelMatch] | None:
        if self._cache is None or self._cache_ttl <= 0:
            return None
        try:
            raw = await self._cache.get(key)
            return None if raw is None else _MATCH_LIST.validate_json(raw)
        except (ValidationError, Exception):
            return None

    async def _cache_set(self, key: str, matches: list[ThreatIntelMatch]) -> None:
        if self._cache is None or self._cache_ttl <= 0:
            return
        try:
            await self._cache.set(key, _MATCH_LIST.dump_json(matches), ex=self._cache_ttl)
        except Exception as exc:
            log_handler.warning("Threat-intel cache write failed: %s", type(exc).__name__)


def build_threat_intel_service(
    settings: AppSettings, cache: Redis | None = None, client_factory: ClientFactory | None = None
) -> tuple[ThreatIntelService, list[str]]:
    """
    Create the service with every enabled provider.

    Returns:
        tuple: The service and the names of enabled providers that cannot run
        because their secret is missing.
    """
    config = settings.threat_intel
    providers: list[ThreatIntelProvider] = []
    unavailable: list[str] = []
    if config.providers.urlhaus.enabled:
        if config.providers.urlhaus.auth_key is None:
            unavailable.append(UrlhausProvider.name)
        else:
            providers.append(UrlhausProvider(config.providers.urlhaus))
    if config.providers.google_safe_browsing.enabled:
        if config.providers.google_safe_browsing.api_key is None:
            unavailable.append(GoogleSafeBrowsingProvider.name)
        else:
            providers.append(GoogleSafeBrowsingProvider(config.providers.google_safe_browsing, settings.app.version))

    def default_factory() -> httpx.AsyncClient:
        return httpx.AsyncClient(
            proxy=settings.worker.egress_proxy_url,
            timeout=config.request_timeout_seconds,
            follow_redirects=False,
            headers={"User-Agent": USER_AGENT},
            trust_env=False,
        )

    service = ThreatIntelService(
        providers,
        client_factory or default_factory,
        timeout_seconds=config.request_timeout_seconds,
        cache=cache,
        cache_ttl_seconds=config.cache_ttl_seconds,
    )
    return service, unavailable
