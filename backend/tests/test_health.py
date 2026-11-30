"""Tests for the health endpoint and its rate limit."""

import fakeredis
import pytest
from httpx import AsyncClient

from src.core_specs.configuration.config_loader import settings
from src.resources.cache.redis_client import redis_manager

HEALTH_PATH = settings.endpoints.health.full_path


async def test_health_reports_ok_when_redis_is_available(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    response = await client.get(HEALTH_PATH)
    assert response.status_code == 200
    assert response.json() == {
        "status": "ok",
        "queue": "available",
        "ephemeralStateStore": "available",
        "artifactStore": "available",
        "version": settings.app.version,
    }


async def test_health_reports_degraded_when_redis_is_unavailable(client: AsyncClient) -> None:
    response = await client.get(HEALTH_PATH)
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "degraded"
    assert body["queue"] == "unavailable"


async def test_health_reports_disabled_redis(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(redis_manager._settings, "enabled", False)
    body = (await client.get(HEALTH_PATH)).json()
    assert body["status"] == "degraded"
    assert body["ephemeralStateStore"] == "disabled"


async def test_health_does_not_leak_infrastructure_details(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    text = (await client.get(HEALTH_PATH)).text.lower()
    for leaked in ("localhost", "6379", settings.redis.host.lower(), "password"):
        assert leaked not in text


async def test_health_rate_limit_returns_error_envelope(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    limit = settings.endpoints.health.request_limit
    for _ in range(limit):
        assert (await client.get(HEALTH_PATH)).status_code == 200
    response = await client.get(HEALTH_PATH)
    assert response.status_code == 429
    assert response.json() == {
        "detail": "Request rate limit exceeded. Please try again later.",
        "code": "rate_limit_exceeded",
    }


async def test_openapi_lists_health_route(client: AsyncClient) -> None:
    schema = (await client.get("/openapi.json")).json()
    assert schema["info"]["title"] == settings.app.title
    assert HEALTH_PATH in schema["paths"]
