"""Tests for loading, merging, and validating the centralized configuration."""

import json
from pathlib import Path
from typing import Any

import pytest

from src.core_specs.configuration.config_loader import (
    BACKEND_ROOT,
    CONFIG_FILE_PATH,
    ConfigurationError,
    load_settings,
    read_config_json,
)


def _base_config() -> dict[str, Any]:
    data: dict[str, Any] = json.loads(CONFIG_FILE_PATH.read_text(encoding="utf-8"))
    return data


def _write(tmp_path: Path, data: Any) -> Path:
    path = tmp_path / "config_file.json"
    path.write_text(json.dumps(data), encoding="utf-8")
    return path


def test_default_configuration_is_valid() -> None:
    settings = load_settings(environ={})
    assert settings.app.title == "Quisby-Rhinestone API"
    assert settings.endpoints.health.full_path == "/api/v1/health"
    assert settings.endpoints.create_analysis.full_path == "/api/v1/analyses"


def test_configuration_path_is_independent_of_working_directory(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.chdir(tmp_path)
    settings = load_settings(environ={})
    assert settings.network.server_port == 8000
    assert CONFIG_FILE_PATH.is_absolute()


def test_relative_log_directory_resolves_against_backend_root() -> None:
    settings = load_settings(environ={})
    assert settings.logging.directory == BACKEND_ROOT / "logs"


def test_absolute_log_directory_is_kept(tmp_path: Path) -> None:
    data = _base_config()
    data["logging"]["dir_name"] = str(tmp_path)
    settings = load_settings(_write(tmp_path, data), environ={})
    assert settings.logging.directory == tmp_path


def test_rate_limit_expression() -> None:
    settings = load_settings(environ={})
    assert settings.endpoints.health.rate_limit == "30/minute"


def test_environment_overrides_take_precedence() -> None:
    environ = {
        "SERVER_PORT": "9001",
        "HOST": "127.0.0.1",
        "WORKERS": "3",
        "RELOAD": "true",
        "LOG_LEVEL": "DEBUG",
        "LOG_FILE_ENABLED": "false",
        "REDIS_ENABLED": "false",
        "REDIS_HOST": "redis",
        "REDIS_PORT": "6380",
        "REDIS_DB": "2",
        "CORS_ALLOWED_ORIGINS": "https://a.test, https://b.test",
    }
    settings = load_settings(environ=environ)
    assert settings.network.server_port == 9001
    assert settings.network.host == "127.0.0.1"
    assert settings.network.workers == 3
    assert settings.network.reload is True
    assert settings.logging.logging_level == "debug"
    assert settings.logging.file_logging_enabled is False
    assert settings.redis.enabled is False
    assert settings.redis.host == "redis"
    assert settings.redis.port == 6380
    assert settings.redis.db == 2
    assert settings.cors.allowed_origins == ["https://a.test", "https://b.test"]


def test_blank_environment_values_are_ignored() -> None:
    settings = load_settings(environ={"SERVER_PORT": "  ", "REDIS_HOST": ""})
    assert settings.network.server_port == 8000
    assert settings.redis.host == "localhost"


def test_unknown_environment_variables_do_not_override() -> None:
    settings = load_settings(environ={"API_TITLE": "Something else"})
    assert settings.app.title == "Quisby-Rhinestone API"


def test_secrets_come_only_from_environment() -> None:
    assert load_settings(environ={}).redis.password is None
    settings = load_settings(environ={"REDIS_PASSWORD": "s3cret"})
    assert settings.redis.password is not None
    assert settings.redis.password.get_secret_value() == "s3cret"
    assert "s3cret" not in repr(settings.redis)


def test_missing_file_raises(tmp_path: Path) -> None:
    with pytest.raises(ConfigurationError, match="not found"):
        read_config_json(tmp_path / "missing.json")


def test_invalid_json_raises(tmp_path: Path) -> None:
    path = tmp_path / "config_file.json"
    path.write_text("{not json", encoding="utf-8")
    with pytest.raises(ConfigurationError, match="not valid JSON"):
        load_settings(path, environ={})


def test_non_object_root_raises(tmp_path: Path) -> None:
    with pytest.raises(ConfigurationError, match="JSON object"):
        load_settings(_write(tmp_path, [1, 2, 3]), environ={})


@pytest.mark.parametrize(
    ("section", "key", "value"),
    [
        ("network", "server_port", 70000),
        ("network", "workers", 0),
        ("logging", "logging_level", "verbose"),
        ("cors", "allowed_origins", ["*"]),
        ("redis", "port", 0),
        ("analysis", "report_ttl_seconds", 5),
        ("ssrf_policy", "allowed_schemes", ["ftp"]),
        ("ssrf_policy", "allowed_ports", [0]),
        ("ssrf_policy", "blocked_networks", ["10.0.0.1/8"]),
        ("ssrf_policy", "blocked_networks", ["not-a-network"]),
        ("queue", "max_retries", 10),
    ],
)
def test_invalid_values_fail_validation(tmp_path: Path, section: str, key: str, value: Any) -> None:
    data = _base_config()
    data[section][key] = value
    with pytest.raises(ConfigurationError, match="Invalid configuration"):
        load_settings(_write(tmp_path, data), environ={})


def test_unknown_keys_are_rejected(tmp_path: Path) -> None:
    data = _base_config()
    data["network"]["sever_port"] = 8000
    with pytest.raises(ConfigurationError, match="Invalid configuration"):
        load_settings(_write(tmp_path, data), environ={})


def test_missing_endpoint_is_rejected(tmp_path: Path) -> None:
    data = _base_config()
    del data["endpoints"]["get_analysis"]
    with pytest.raises(ConfigurationError, match="Invalid configuration"):
        load_settings(_write(tmp_path, data), environ={})


@pytest.mark.parametrize(
    ("key", "value"),
    [
        ("endpoint_prefix", "api/v1"),
        ("endpoint_prefix", "/api/v1/"),
        ("endpoint_route", "health"),
        ("unit_of_time_for_limit", "m"),
        ("request_limit", 0),
    ],
)
def test_invalid_endpoint_definitions_are_rejected(tmp_path: Path, key: str, value: Any) -> None:
    data = _base_config()
    data["endpoints"]["health"][key] = value
    with pytest.raises(ConfigurationError, match="Invalid configuration"):
        load_settings(_write(tmp_path, data), environ={})


def test_invalid_environment_override_fails_validation() -> None:
    with pytest.raises(ConfigurationError, match="Invalid configuration"):
        load_settings(environ={"SERVER_PORT": "not-a-number"})


def test_blocked_hostnames_are_normalized_and_networks_parsed(tmp_path: Path) -> None:
    data = _base_config()
    data["ssrf_policy"]["blocked_hostnames"] = [" LocalHost. "]
    data["ssrf_policy"]["blocked_networks"] = ["10.0.0.0/8", "fc00::/7"]
    settings = load_settings(_write(tmp_path, data), environ={})
    assert settings.ssrf_policy.blocked_hostnames == ["localhost"]
    assert [str(network) for network in settings.ssrf_policy.networks] == ["10.0.0.0/8", "fc00::/7"]
