"""Tests for the Redis manager and TTL-enforcing cache helpers."""

from unittest.mock import AsyncMock

import fakeredis
import pytest

from src.core_specs.configuration.config_loader import RedisSettings
from src.resources.cache import redis_service
from src.resources.cache.redis_client import RedisManager, redis_manager


def _settings(enabled: bool = True) -> RedisSettings:
    return RedisSettings(enabled=enabled, host="localhost", port=6379, db=0, socket_timeout_seconds=1)


async def test_connect_and_status_available() -> None:
    manager = RedisManager(_settings())
    await manager.connect(client=fakeredis.FakeAsyncRedis())
    assert manager.client is not None
    assert await manager.status() == "available"
    await manager.close()
    assert manager.client is None
    assert await manager.status() == "unavailable"


async def test_disabled_manager_never_connects() -> None:
    manager = RedisManager(_settings(enabled=False))
    await manager.connect(client=fakeredis.FakeAsyncRedis())
    assert manager.client is None
    assert await manager.status() == "disabled"


async def test_failed_ping_leaves_manager_unavailable() -> None:
    broken = AsyncMock()
    broken.ping.side_effect = ConnectionError("refused")
    manager = RedisManager(_settings())
    await manager.connect(client=broken)
    assert manager.client is None
    broken.aclose.assert_awaited_once()
    assert await manager.status() == "unavailable"


async def test_status_unavailable_when_ping_fails_after_connect() -> None:
    client = AsyncMock()
    manager = RedisManager(_settings())
    await manager.connect(client=client)
    client.ping.side_effect = ConnectionError("lost")
    assert await manager.status() == "unavailable"


async def test_close_swallows_errors() -> None:
    client = AsyncMock()
    client.aclose.side_effect = RuntimeError("boom")
    manager = RedisManager(_settings())
    await manager.connect(client=client)
    await manager.close()
    assert manager.client is None


async def test_close_without_client_is_noop() -> None:
    await RedisManager(_settings()).close()


async def test_cache_round_trip_applies_ttl(connected_redis: fakeredis.FakeAsyncRedis) -> None:
    assert await redis_service.cache_set("key", {"a": 1}, ttl_seconds=60) is True
    assert await redis_service.cache_get("key") == {"a": 1}
    ttl = await connected_redis.ttl("key")
    assert 0 < ttl <= 60
    assert await redis_service.cache_delete("key") is True
    assert await redis_service.cache_get("key") is None


async def test_cache_requires_positive_ttl(connected_redis: fakeredis.FakeAsyncRedis) -> None:
    with pytest.raises(ValueError, match="positive"):
        await redis_service.cache_set("key", 1, ttl_seconds=0)


async def test_cache_get_ignores_invalid_json(connected_redis: fakeredis.FakeAsyncRedis) -> None:
    await connected_redis.set("broken", b"{not json", ex=60)
    assert await redis_service.cache_get("broken") is None


async def test_cache_helpers_without_redis() -> None:
    assert redis_manager.client is None
    assert await redis_service.cache_get("key") is None
    assert await redis_service.cache_set("key", 1, ttl_seconds=10) is False
    assert await redis_service.cache_delete("key") is False


async def test_cache_helpers_handle_redis_errors(monkeypatch: pytest.MonkeyPatch) -> None:
    failing = AsyncMock()
    failing.get.side_effect = ConnectionError()
    failing.set.side_effect = ConnectionError()
    failing.delete.side_effect = ConnectionError()
    monkeypatch.setattr(redis_manager, "_client", failing)
    assert await redis_service.cache_get("key") is None
    assert await redis_service.cache_set("key", 1, ttl_seconds=10) is False
    assert await redis_service.cache_delete("key") is False
