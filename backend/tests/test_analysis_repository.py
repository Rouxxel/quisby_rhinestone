"""Tests for the ephemeral Redis repository."""

from datetime import timedelta

import fakeredis
import pytest

from src.models.analysis_models import AnalysisRecord, AnalysisStatus, utc_now
from src.resources.state.analysis_repository import (
    AnalysisRepository,
    ScreenshotRejectedError,
    is_valid_analysis_id,
    new_analysis_id,
)

TTL = 600
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32
JPEG = b"\xff\xd8\xff" + b"\x00" * 32
WEBP = b"RIFF\x00\x00\x00\x00WEBP" + b"\x00" * 32


@pytest.fixture
def redis() -> fakeredis.FakeAsyncRedis:
    return fakeredis.FakeAsyncRedis()


@pytest.fixture
def repository(redis: fakeredis.FakeAsyncRedis) -> AnalysisRepository:
    return AnalysisRepository(redis, ttl_seconds=TTL, screenshot_max_bytes=1024, lock_ttl_seconds=30)


def _record(analysis_id: str | None = None) -> AnalysisRecord:
    now = utc_now()
    return AnalysisRecord(
        id=analysis_id or new_analysis_id(),
        status=AnalysisStatus.QUEUED,
        input_url="https://a.test/x",
        normalized_url="https://a.test/x",
        canonical_url_hash="sha256:abc",
        created_at=now,
        expires_at=now + timedelta(seconds=TTL),
    )


def test_ids_are_random_uuid4() -> None:
    ids = {new_analysis_id() for _ in range(100)}
    assert len(ids) == 100
    assert all(is_valid_analysis_id(value) for value in ids)
    for invalid in ["", "1", "../etc", "3f2b8f1e-6a0c-1d5e-9b7a-1c2d3e4f5a6b", "X" * 36]:
        assert not is_valid_analysis_id(invalid)


async def test_create_get_applies_ttl(repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis) -> None:
    record = _record()
    assert await repository.create(record) is True
    assert await repository.get(record.id) == record
    ttl = await redis.ttl(f"analysis:{record.id}:report")
    assert 0 < ttl <= TTL


async def test_create_does_not_overwrite(repository: AnalysisRepository) -> None:
    record = _record()
    assert await repository.create(record) is True
    assert await repository.create(record) is False


async def test_save_keeps_remaining_ttl_and_requires_existing(
    repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis
) -> None:
    record = _record()
    assert await repository.save(record) is False
    await repository.create(record)
    await redis.expire(f"analysis:{record.id}:report", 100)
    record.status = AnalysisStatus.RUNNING
    assert await repository.save(record) is True
    assert 0 < await redis.ttl(f"analysis:{record.id}:report") <= 100
    stored = await repository.get(record.id)
    assert stored is not None and stored.status is AnalysisStatus.RUNNING


async def test_expired_record_is_gone(repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis) -> None:
    record = _record()
    await repository.create(record)
    await redis.delete(f"analysis:{record.id}:report")
    assert await repository.get(record.id) is None


async def test_corrupt_record_reads_as_missing(repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis) -> None:
    await redis.set("analysis:broken:report", b"{oops", ex=60)
    assert await repository.get("broken") is None


async def test_delete_removes_all_keys(repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis) -> None:
    record = _record()
    await repository.create(record)
    await repository.save_screenshot(record.id, PNG, "image/png")
    await repository.acquire_lock(record.id, "worker-1")
    await repository.delete(record.id)
    assert await redis.keys("analysis:*") == []


async def test_deduplication_pointer(repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis) -> None:
    assert await repository.find_active_id("sha256:abc") is None
    await repository.remember_active("sha256:abc", "job-1")
    assert await repository.find_active_id("sha256:abc") == "job-1"
    assert 0 < await redis.ttl("url:sha256:abc:job") <= TTL
    await repository.forget_active("sha256:abc", "job-2")
    assert await repository.find_active_id("sha256:abc") == "job-1"
    await repository.forget_active("sha256:abc", "job-1")
    assert await repository.find_active_id("sha256:abc") is None


@pytest.mark.parametrize(("data", "content_type"), [(PNG, "image/png"), (JPEG, "image/jpeg"), (WEBP, "image/webp")])
async def test_screenshot_round_trip_expires_with_report(
    repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis, data: bytes, content_type: str
) -> None:
    record = _record()
    await repository.create(record)
    await repository.save_screenshot(record.id, data, content_type)
    assert await repository.get_screenshot(record.id) == data
    report_ttl = await redis.pttl(f"analysis:{record.id}:report")
    shot_ttl = await redis.pttl(f"analysis:{record.id}:screenshot")
    # Copied from the report TTL; allow for the milliseconds elapsed between the two reads
    assert 0 < shot_ttl <= report_ttl + 50


async def test_screenshot_size_cap(repository: AnalysisRepository) -> None:
    record = _record()
    await repository.create(record)
    with pytest.raises(ScreenshotRejectedError, match="size"):
        await repository.save_screenshot(record.id, PNG + b"\x00" * 2048, "image/png")


@pytest.mark.parametrize(
    ("data", "content_type"),
    [
        (b"<html><script>", "image/png"),
        (PNG, "text/html"),
        (PNG, "image/jpeg"),
        (b"RIFF\x00\x00\x00\x00WAVE" + b"\x00" * 8, "image/webp"),
    ],
)
async def test_screenshot_format_is_verified(repository: AnalysisRepository, data: bytes, content_type: str) -> None:
    record = _record()
    await repository.create(record)
    with pytest.raises(ScreenshotRejectedError, match="format"):
        await repository.save_screenshot(record.id, data, content_type)


async def test_screenshot_requires_existing_report(repository: AnalysisRepository) -> None:
    with pytest.raises(ScreenshotRejectedError, match="no longer exists"):
        await repository.save_screenshot(new_analysis_id(), PNG, "image/png")
    assert await repository.get_screenshot("missing") is None


async def test_lock_lifecycle(repository: AnalysisRepository, redis: fakeredis.FakeAsyncRedis) -> None:
    assert await repository.acquire_lock("job", "worker-1") is True
    assert await repository.acquire_lock("job", "worker-2") is False
    assert 0 < await redis.ttl("analysis:job:lock") <= 30
    assert await repository.refresh_lock("job", "worker-2") is False
    assert await repository.refresh_lock("job", "worker-1") is True
    await repository.release_lock("job", "worker-2")
    assert await repository.acquire_lock("job", "worker-3") is False
    await repository.release_lock("job", "worker-1")
    assert await repository.acquire_lock("job", "worker-3") is True
    await repository.release_lock("missing", "worker-1")
    assert await repository.refresh_lock("missing", "worker-1") is False
