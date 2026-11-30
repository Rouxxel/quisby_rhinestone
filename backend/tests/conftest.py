"""Shared pytest fixtures for the Quisby-Rhinestone backend."""

import os

# Test environment must be set before any application module is imported
os.environ["LOG_FILE_ENABLED"] = "false"
os.environ["REDIS_ENABLED"] = "true"

# Workers and producers use an in-memory Dramatiq broker during tests
import dramatiq
from dramatiq.brokers.stub import StubBroker

stub_broker = StubBroker()
stub_broker.emit_after("process_boot")
dramatiq.set_broker(stub_broker)

from collections.abc import AsyncIterator, Iterator, Sequence

import fakeredis
import pytest
from fastapi import FastAPI
from httpx import ASGITransport, AsyncClient

from main import create_app
from src.api_endpoints.dependencies import get_analysis_queue, get_resolver
from src.core_specs.configuration.config_loader import settings
from src.resources.cache.redis_client import redis_manager
from src.services.analysis_queue import DramatiqAnalysisQueue
from src.utils.limiter import limiter


@pytest.fixture(autouse=True)
def reset_broker() -> Iterator[StubBroker]:
    """Empty the in-memory queues around every test."""
    stub_broker.flush_all()
    yield stub_broker
    stub_broker.flush_all()


def queued_messages() -> list[str]:
    """Analysis IDs currently waiting on the stub analysis queue."""
    queue_name = settings.queue.analysis_queue_name
    if queue_name not in stub_broker.queues:
        return []
    return [dramatiq.Message.decode(raw).args[0] for raw in list(stub_broker.queues[queue_name].queue)]


@pytest.fixture(autouse=True)
def reset_rate_limits() -> Iterator[None]:
    """Give every test a clean rate-limit window."""
    limiter.reset()
    yield
    limiter.reset()


@pytest.fixture
def fake_redis() -> fakeredis.FakeAsyncRedis:
    """In-memory asynchronous Redis replacement."""
    return fakeredis.FakeAsyncRedis()


@pytest.fixture
async def connected_redis(fake_redis: fakeredis.FakeAsyncRedis) -> AsyncIterator[fakeredis.FakeAsyncRedis]:
    """Connect the shared Redis manager to the fake server for the test duration."""
    await redis_manager.connect(client=fake_redis)
    yield fake_redis
    await redis_manager.close()


# Hostnames mapped to internal addresses, used to simulate DNS-based SSRF attempts
INTERNAL_DNS = {
    "internal.attacker.test": ["10.0.0.7"],
    "metadata.attacker.test": ["169.254.169.254"],
    "mixed.attacker.test": ["93.184.216.34", "127.0.0.1"],
}


async def fake_resolver(host: str) -> Sequence[str]:
    """Deterministic resolver: known attacker hosts resolve internally, everything else publicly."""
    if host == "nxdomain.test":
        raise OSError("NXDOMAIN")
    return INTERNAL_DNS.get(host, ["93.184.216.34"])


@pytest.fixture
def app() -> FastAPI:
    """Fresh application instance that never performs real DNS lookups."""
    application = create_app()
    application.dependency_overrides[get_resolver] = lambda: fake_resolver
    application.dependency_overrides[get_analysis_queue] = lambda: DramatiqAnalysisQueue(
        stub_broker, settings.queue.analysis_queue_name
    )
    return application


@pytest.fixture
async def client(app: FastAPI) -> AsyncIterator[AsyncClient]:
    """HTTP client bound to the application without network access."""
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://testserver") as http_client:
        yield http_client
