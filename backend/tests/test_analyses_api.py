"""HTTP-level tests for the analyses endpoints, error envelopes, and middleware."""

import logging
from collections.abc import AsyncIterator

import fakeredis
import pytest
from fastapi import FastAPI
from httpx import ASGITransport, AsyncClient

from src.core_specs.configuration.config_loader import settings
from src.models.analysis_models import AnalysisStatus
from src.resources.state.analysis_repository import AnalysisRepository

ANALYSES = settings.endpoints.create_analysis.full_path
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 16


def _repository(redis: fakeredis.FakeAsyncRedis) -> AnalysisRepository:
    return AnalysisRepository(
        redis,
        ttl_seconds=settings.analysis.report_ttl_seconds,
        screenshot_max_bytes=settings.analysis.screenshot_max_bytes,
        lock_ttl_seconds=settings.queue.job_lock_ttl_seconds,
    )


async def test_create_returns_202_and_queues(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    response = await client.post(ANALYSES, json={"url": "https://example.com/path?token=secret"})
    assert response.status_code == 202
    body = response.json()
    assert set(body) == {"analysisId", "status", "createdAt", "expiresAt"}
    assert body["status"] == "queued"
    assert body["createdAt"].endswith("Z")
    queue = await connected_redis.lrange(f"queue:{settings.queue.analysis_queue_name}", 0, -1)
    assert queue == [body["analysisId"].encode()]


async def test_get_queued_analysis(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    created = (await client.post(ANALYSES, json={"url": "https://example.com/"})).json()
    response = await client.get(f"{ANALYSES}/{created['analysisId']}")
    assert response.status_code == 200
    assert response.json() == {
        "analysisId": created["analysisId"],
        "status": "queued",
        "inputUrl": "https://example.com/",
        "createdAt": created["createdAt"],
        "expiresAt": created["expiresAt"],
    }
    assert response.headers["cache-control"] == "no-store"


async def test_completed_analysis_and_screenshot(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    created = (await client.post(ANALYSES, json={"url": "https://example.com/"})).json()
    repository = _repository(connected_redis)
    record = await repository.get(created["analysisId"])
    assert record is not None
    await repository.save_screenshot(record.id, PNG, "image/png")
    record.status = AnalysisStatus.COMPLETED
    record.screenshot_content_type = "image/png"
    await repository.save(record)

    report = (await client.get(f"{ANALYSES}/{record.id}")).json()
    assert report["status"] == "completed"
    assert report["riskLevel"] == "unknown"
    assert report["screenshotUrl"] == f"{ANALYSES}/{record.id}/screenshot"

    shot = await client.get(report["screenshotUrl"])
    assert shot.status_code == 200
    assert shot.content == PNG
    assert shot.headers["content-type"] == "image/png"
    assert shot.headers["cache-control"] == "no-store, private"
    assert shot.headers["x-content-type-options"] == "nosniff"


@pytest.mark.parametrize(
    ("payload", "status_code", "code"),
    [
        ({"url": "ftp://example.com/"}, 400, "unsupported_url_scheme"),
        ({"url": "javascript:alert(1)"}, 400, "unsupported_url_scheme"),
        ({"url": "example.com"}, 400, "invalid_url"),
        ({"url": "https://user:pw@example.com/"}, 400, "url_credentials_not_allowed"),
        ({"url": "https://example.com/" + "a" * 3000}, 400, "url_too_long"),
        ({"url": "http://169.254.169.254/latest/meta-data/"}, 403, "destination_policy_blocked"),
        ({"url": "http://localhost:8000/"}, 403, "destination_policy_blocked"),
        ({"url": "https://internal.attacker.test/"}, 403, "destination_policy_blocked"),
        ({"url": "https://metadata.attacker.test/"}, 403, "destination_policy_blocked"),
        ({"url": "https://mixed.attacker.test/"}, 403, "destination_policy_blocked"),
        ({"url": "https://nxdomain.test/"}, 400, "destination_unresolvable"),
        ({}, 422, "invalid_request"),
        ({"url": ""}, 422, "invalid_request"),
        ({"url": 5}, 422, "invalid_request"),
        ({"url": "https://example.com", "deviceId": "123"}, 422, "invalid_request"),
    ],
)
async def test_create_errors(
    client: AsyncClient,
    connected_redis: fakeredis.FakeAsyncRedis,
    payload: dict[str, object],
    status_code: int,
    code: str,
) -> None:
    response = await client.post(ANALYSES, json=payload)
    assert response.status_code == status_code
    body = response.json()
    assert body["code"] == code
    assert set(body) == {"detail", "code"}
    assert await connected_redis.keys("analysis:*") == []


async def test_validation_errors_never_echo_input(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    response = await client.post(ANALYSES, json={"url": 5, "secretToken": "do-not-echo"})
    assert "do-not-echo" not in response.text


async def test_malformed_json(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    response = await client.post(ANALYSES, content=b"{not json", headers={"content-type": "application/json"})
    assert response.status_code == 422
    assert response.json()["code"] == "invalid_request"


async def test_body_size_limit_declared(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    body = b'{"url": "https://example.com/' + b"a" * settings.analysis.max_request_body_bytes + b'"}'
    response = await client.post(ANALYSES, content=body, headers={"content-type": "application/json"})
    assert response.status_code == 413
    assert response.json() == {"detail": "The request body is too large.", "code": "request_too_large"}


async def test_body_size_limit_streamed(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    async def chunks() -> AsyncIterator[bytes]:
        for _ in range(settings.analysis.max_request_body_bytes // 1024 + 2):
            yield b"a" * 1024

    response = await client.post(ANALYSES, content=chunks(), headers={"content-type": "application/json"})
    assert response.status_code == 413


async def test_invalid_content_length(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    response = await client.post(
        ANALYSES, content=b"{}", headers={"content-type": "application/json", "content-length": "abc"}
    )
    assert response.status_code in (400, 413)


@pytest.mark.parametrize("analysis_id", ["unknown", "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b", "..%2F..%2Fetc"])
async def test_unknown_analysis_returns_404(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis, analysis_id: str
) -> None:
    for path in (f"{ANALYSES}/{analysis_id}", f"{ANALYSES}/{analysis_id}/screenshot"):
        response = await client.get(path)
        assert response.status_code == 404
        assert response.json()["code"] in ("analysis_not_found", "not_found")


async def test_screenshot_missing_for_queued_analysis(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis
) -> None:
    created = (await client.post(ANALYSES, json={"url": "https://example.com/"})).json()
    response = await client.get(f"{ANALYSES}/{created['analysisId']}/screenshot")
    assert response.status_code == 404
    assert response.json()["code"] == "screenshot_not_found"


async def test_redis_unavailable_returns_503(client: AsyncClient) -> None:
    for response in (
        await client.post(ANALYSES, json={"url": "https://example.com/"}),
        await client.get(f"{ANALYSES}/3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b"),
    ):
        assert response.status_code == 503
        assert response.json()["code"] == "queue_unavailable"


async def test_create_rate_limit(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    for index in range(settings.endpoints.create_analysis.request_limit):
        response = await client.post(ANALYSES, json={"url": f"https://example.com/{index}"})
        assert response.status_code == 202
    response = await client.post(ANALYSES, json={"url": "https://example.com/over"})
    assert response.status_code == 429
    assert response.json()["code"] == "rate_limit_exceeded"


async def test_unknown_route_and_method(client: AsyncClient) -> None:
    missing = await client.get("/api/v1/does-not-exist")
    assert (missing.status_code, missing.json()["code"]) == (404, "not_found")
    wrong_method = await client.delete(ANALYSES)
    assert (wrong_method.status_code, wrong_method.json()["code"]) == (405, "method_not_allowed")


async def test_security_headers(client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis) -> None:
    headers = (await client.get(settings.endpoints.health.full_path)).headers
    assert headers["x-content-type-options"] == "nosniff"
    assert headers["x-frame-options"] == "DENY"
    assert headers["referrer-policy"] == "no-referrer"
    assert "default-src 'none'" in headers["content-security-policy"]
    assert headers["cache-control"] == "no-store"
    docs = (await client.get("/docs")).headers
    assert "content-security-policy" not in docs


async def test_unhandled_errors_are_generic(app: FastAPI, monkeypatch: pytest.MonkeyPatch) -> None:
    from src.services.analysis_service import AnalysisService

    async def explode(self: AnalysisService, raw_url: str) -> None:
        raise RuntimeError("database password is hunter2")

    monkeypatch.setattr(AnalysisService, "create_analysis", explode)
    fake = fakeredis.FakeAsyncRedis()
    from src.resources.cache.redis_client import redis_manager

    await redis_manager.connect(client=fake)
    # Starlette re-raises after sending the 500 so servers can log it; inspect the response instead
    transport = ASGITransport(app=app, raise_app_exceptions=False)
    try:
        async with AsyncClient(transport=transport, base_url="http://testserver") as raw_client:
            response = await raw_client.post(ANALYSES, json={"url": "https://example.com/"})
    finally:
        await redis_manager.close()
    assert response.status_code == 500
    assert response.json() == {"detail": "An internal error occurred.", "code": "internal_error"}
    assert "hunter2" not in response.text


async def test_logs_never_contain_full_urls(
    client: AsyncClient, connected_redis: fakeredis.FakeAsyncRedis, caplog: pytest.LogCaptureFixture
) -> None:
    from src.utils.custom_logger import log_handler

    log_handler.propagate = True
    try:
        with caplog.at_level(logging.DEBUG, logger=log_handler.name):
            await client.post(ANALYSES, json={"url": "https://example.com/private/path?token=s3cr3t"})
            await client.post(ANALYSES, json={"url": "http://10.0.0.1/admin?token=s3cr3t"})
    finally:
        log_handler.propagate = False
    text = caplog.text
    assert "example.com" in text
    assert "s3cr3t" not in text
    assert "/private/path" not in text
    assert "/admin" not in text


async def test_cors_disabled_by_default(client: AsyncClient) -> None:
    response = await client.options(
        ANALYSES, headers={"Origin": "https://evil.test", "Access-Control-Request-Method": "POST"}
    )
    assert "access-control-allow-origin" not in response.headers


async def test_openapi_documents_all_analysis_routes(client: AsyncClient) -> None:
    paths = (await client.get("/openapi.json")).json()["paths"]
    assert set(paths) == {
        settings.endpoints.health.full_path,
        settings.endpoints.create_analysis.full_path,
        settings.endpoints.get_analysis.full_path,
        settings.endpoints.get_analysis_screenshot.full_path,
    }
    assert "202" in paths[ANALYSES]["post"]["responses"]


async def test_websocket_prefix_is_reserved_but_not_implemented(client: AsyncClient) -> None:
    assert settings.transports.websocket.enabled is False
    paths = (await client.get("/openapi.json")).json()["paths"]
    assert not any(path.startswith(settings.transports.websocket.endpoint_prefix) for path in paths)
