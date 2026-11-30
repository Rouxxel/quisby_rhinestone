"""Tests for application assembly, lifespan, and logger construction."""

import logging
from pathlib import Path

import fakeredis
import pytest
from httpx import ASGITransport, AsyncClient

import main
from src.core_specs.configuration.config_loader import LoggingSettings, settings
from src.resources.cache.redis_client import redis_manager
from src.utils.custom_logger import build_logger


def test_app_metadata_comes_from_configuration() -> None:
    app = main.create_app()
    assert app.title == settings.app.title
    assert app.version == settings.app.version
    assert settings.endpoints.health.full_path in app.openapi()["paths"]


async def test_lifespan_connects_and_closes_redis(monkeypatch: pytest.MonkeyPatch) -> None:
    fake = fakeredis.FakeAsyncRedis()
    original_connect = redis_manager.connect

    async def connect_fake() -> None:
        await original_connect(client=fake)

    monkeypatch.setattr(redis_manager, "connect", connect_fake)
    app = main.create_app()
    async with app.router.lifespan_context(app):
        assert redis_manager.client is fake
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://testserver") as client:
            response = await client.get(settings.endpoints.health.full_path)
        assert response.json()["status"] == "ok"
    assert redis_manager.client is None


def test_build_logger_writes_to_file(tmp_path: Path) -> None:
    logging_settings = LoggingSettings(
        logging_level="debug", dir_name=str(tmp_path), log_file_name="test_logger_file", file_logging_enabled=True
    )
    logger, log_file = build_logger(logging_settings)
    try:
        assert log_file is not None
        assert log_file.parent == tmp_path
        logger.info("hello")
        for handler in logger.handlers:
            handler.flush()
        assert "hello" in log_file.read_text(encoding="utf-8")
        assert logger.level == logging.DEBUG
    finally:
        for handler in logger.handlers[:]:
            handler.close()
            logger.removeHandler(handler)


def test_build_logger_console_only(tmp_path: Path) -> None:
    logging_settings = LoggingSettings(
        logging_level="info", dir_name=str(tmp_path), log_file_name="test_logger_console", file_logging_enabled=False
    )
    logger, log_file = build_logger(logging_settings)
    try:
        assert log_file is None
        assert not list(tmp_path.iterdir())
        assert all(not isinstance(handler, logging.FileHandler) for handler in logger.handlers)
    finally:
        for handler in logger.handlers[:]:
            logger.removeHandler(handler)


def test_build_logger_falls_back_when_directory_is_unwritable(tmp_path: Path) -> None:
    blocker = tmp_path / "not_a_directory"
    blocker.write_text("x", encoding="utf-8")
    logging_settings = LoggingSettings(
        logging_level="info", dir_name=str(blocker), log_file_name="test_logger_fallback", file_logging_enabled=True
    )
    logger, log_file = build_logger(logging_settings)
    try:
        assert log_file is None
        assert len(logger.handlers) == 1
    finally:
        for handler in logger.handlers[:]:
            logger.removeHandler(handler)
