"""Tests for the transport-agnostic AnalysisService (no HTTP objects involved)."""

import inspect
from collections.abc import Sequence

import fakeredis
import pytest

import src.services.analysis_service as service_module
from src.core_specs.configuration.config_loader import settings
from src.models.analysis_models import AnalysisStatus, utc_now
from src.models.error_models import ApiError, ErrorCode
from src.resources.state.analysis_repository import AnalysisRepository
from src.services.analysis_queue import DramatiqAnalysisQueue
from src.services.analysis_service import AnalysisService
from src.services.status_publisher import RepositoryStatusPublisher
from tests.conftest import queued_messages, stub_broker

PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 16


async def public_resolver(host: str) -> Sequence[str]:
    return {"internal.test": ["10.0.0.1"]}.get(host, ["93.184.216.34"])


class FailingQueue:
    async def enqueue(self, analysis_id: str) -> None:
        raise ConnectionError("broker down")


@pytest.fixture
def redis() -> fakeredis.FakeAsyncRedis:
    return fakeredis.FakeAsyncRedis()


@pytest.fixture
def repository(redis: fakeredis.FakeAsyncRedis) -> AnalysisRepository:
    return AnalysisRepository(redis, ttl_seconds=600, screenshot_max_bytes=4096, lock_ttl_seconds=30)


@pytest.fixture
def service(redis: fakeredis.FakeAsyncRedis, repository: AnalysisRepository) -> AnalysisService:
    return AnalysisService(
        repository=repository,
        queue=DramatiqAnalysisQueue(stub_broker, settings.queue.analysis_queue_name),
        publisher=RepositoryStatusPublisher(repository),
        settings=settings,
        resolver=public_resolver,
    )


def test_service_module_has_no_http_dependencies() -> None:
    source = inspect.getsource(service_module)
    for forbidden in ("fastapi", "starlette", "Request", "Response"):
        assert forbidden not in source.replace("AnalysisStatusResponse", "").replace("AnalysisCreatedResponse", "")


async def test_create_queues_job(service: AnalysisService, redis: fakeredis.FakeAsyncRedis) -> None:
    created = await service.create_analysis("  https://Example.com/path  ")
    assert created.status is AnalysisStatus.QUEUED
    assert queued_messages() == [created.analysis_id]
    status = await service.get_analysis(created.analysis_id)
    assert status.input_url == "https://Example.com/path"
    assert (created.expires_at - created.created_at).total_seconds() == settings.analysis.report_ttl_seconds


async def test_duplicate_active_url_reuses_job(service: AnalysisService, redis: fakeredis.FakeAsyncRedis) -> None:
    first = await service.create_analysis("https://example.com/a#one")
    second = await service.create_analysis("https://EXAMPLE.com/a#two")
    assert first.analysis_id == second.analysis_id
    assert len(queued_messages()) == 1


async def test_finished_job_is_not_reused(service: AnalysisService, repository: AnalysisRepository) -> None:
    first = await service.create_analysis("https://example.com/a")
    record = await repository.get(first.analysis_id)
    assert record is not None
    record.status = AnalysisStatus.COMPLETED
    record.completed_at = utc_now()
    assert await service.publish_status(record) is True
    second = await service.create_analysis("https://example.com/a")
    assert second.analysis_id != first.analysis_id


async def test_stale_dedup_pointer_is_ignored(service: AnalysisService, repository: AnalysisRepository) -> None:
    first = await service.create_analysis("https://example.com/a")
    await repository.delete(first.analysis_id)
    second = await service.create_analysis("https://example.com/a")
    assert second.analysis_id != first.analysis_id


@pytest.mark.parametrize(
    ("url", "status_code", "code"),
    [
        ("ftp://example.com", 400, ErrorCode.UNSUPPORTED_URL_SCHEME),
        ("not a url", 400, ErrorCode.INVALID_URL),
        ("http://127.0.0.1", 403, ErrorCode.DESTINATION_POLICY_BLOCKED),
        ("https://internal.test/", 403, ErrorCode.DESTINATION_POLICY_BLOCKED),
    ],
)
async def test_policy_rejections_become_api_errors(
    service: AnalysisService, redis: fakeredis.FakeAsyncRedis, url: str, status_code: int, code: ErrorCode
) -> None:
    with pytest.raises(ApiError) as info:
        await service.create_analysis(url)
    assert (info.value.status_code, info.value.code) == (status_code, code)
    assert await redis.keys("*") == []


async def test_queue_failure_cleans_up(redis: fakeredis.FakeAsyncRedis, repository: AnalysisRepository) -> None:
    service = AnalysisService(
        repository, FailingQueue(), RepositoryStatusPublisher(repository), settings, public_resolver
    )
    with pytest.raises(ApiError) as info:
        await service.create_analysis("https://example.com/")
    assert (info.value.status_code, info.value.code) == (503, ErrorCode.QUEUE_UNAVAILABLE)
    assert await redis.keys("*") == []


@pytest.mark.parametrize("analysis_id", ["unknown", "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b", "../../etc/passwd"])
async def test_unknown_analysis(service: AnalysisService, analysis_id: str) -> None:
    with pytest.raises(ApiError) as info:
        await service.get_analysis(analysis_id)
    assert (info.value.status_code, info.value.code) == (404, ErrorCode.ANALYSIS_NOT_FOUND)


async def test_screenshot_only_for_completed_analyses(service: AnalysisService, repository: AnalysisRepository) -> None:
    created = await service.create_analysis("https://example.com/")
    with pytest.raises(ApiError) as info:
        await service.get_screenshot(created.analysis_id)
    assert info.value.code is ErrorCode.SCREENSHOT_NOT_FOUND

    record = await repository.get(created.analysis_id)
    assert record is not None
    await repository.save_screenshot(record.id, PNG, "image/png")
    record.status = AnalysisStatus.COMPLETED
    record.screenshot_content_type = "image/png"
    await service.publish_status(record)

    screenshot = await service.get_screenshot(record.id)
    assert (screenshot.data, screenshot.content_type) == (PNG, "image/png")
    status = await service.get_analysis(record.id)
    assert status.screenshot_url == f"/api/v1/analyses/{record.id}/screenshot"


async def test_publish_status_on_expired_analysis(service: AnalysisService, repository: AnalysisRepository) -> None:
    created = await service.create_analysis("https://example.com/")
    record = await repository.get(created.analysis_id)
    assert record is not None
    await repository.delete(record.id)
    record.status = AnalysisStatus.FAILED
    assert await service.publish_status(record) is False


async def test_running_status_keeps_dedup_pointer(service: AnalysisService, repository: AnalysisRepository) -> None:
    created = await service.create_analysis("https://example.com/")
    record = await repository.get(created.analysis_id)
    assert record is not None
    record.status = AnalysisStatus.RUNNING
    record.started_at = utc_now()
    await service.publish_status(record)
    assert await repository.find_active_id(record.canonical_url_hash) == record.id
