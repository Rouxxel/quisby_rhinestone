"""Tests for small utilities: URL redaction and CORS wiring."""

import pytest
from httpx import ASGITransport, AsyncClient

import main
from src.core_specs.configuration.config_loader import settings
from src.utils.redaction import redact_url


@pytest.mark.parametrize(
    ("url", "expected"),
    [
        ("https://example.com/path?token=1#x", "https://example.com"),
        ("http://user:pw@host.test:8080/a", "http://host.test"),
        ("https://[::1]/", "https://::1"),
        ("not a url", "<unparseable-url>"),
        ("https://[::1", "<unparseable-url>"),
        ("", "<unparseable-url>"),
    ],
)
def test_redact_url(url: str, expected: str) -> None:
    assert redact_url(url) == expected


async def test_cors_allows_configured_origin(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(settings.cors, "allowed_origins", ["https://app.quisby-rhinestone.test"])
    app = main.create_app()
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://testserver") as client:
        allowed = await client.options(
            settings.endpoints.create_analysis.full_path,
            headers={"Origin": "https://app.quisby-rhinestone.test", "Access-Control-Request-Method": "POST"},
        )
        denied = await client.options(
            settings.endpoints.create_analysis.full_path,
            headers={"Origin": "https://evil.test", "Access-Control-Request-Method": "POST"},
        )
    assert allowed.headers["access-control-allow-origin"] == "https://app.quisby-rhinestone.test"
    assert "access-control-allow-origin" not in denied.headers


async def test_docs_can_be_disabled(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(settings.app, "docs_enabled", False)
    app = main.create_app()
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://testserver") as client:
        assert (await client.get("/docs")).status_code == 404
        assert (await client.get("/openapi.json")).status_code == 404


async def test_favicon_is_served(client: AsyncClient) -> None:
    response = await client.get(settings.endpoints.favicon.full_path)
    assert response.status_code == 200
    assert response.headers["content-type"] == "image/x-icon"
    assert response.headers["cache-control"] == "public, max-age=86400"
    assert response.content[:4] == b"\x00\x00\x01\x00"
    paths = (await client.get("/openapi.json")).json()["paths"]
    assert settings.endpoints.favicon.full_path not in paths
