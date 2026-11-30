"""
#############################################################################
### Configuration loader file
###
### @file config_loader.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Loads and validates the centralized backend configuration.

Precedence, from lowest to highest:
    1. ``config_file.json`` (single source of all non-secret configuration)
    2. Whitelisted environment-variable overrides for deployment values
       (see ``ENV_OVERRIDES``)
    3. Secrets, which are read from the environment only (see ``ENV_SECRETS``)

The merged result is validated by the ``AppSettings`` Pydantic model. Invalid
configuration fails fast at startup instead of surfacing at request time.
"""

# Native imports
import ipaddress
import json
import os
import sys
from collections.abc import Mapping
from pathlib import Path
from typing import Any, Literal

# Third-party imports
from pydantic import BaseModel, ConfigDict, Field, SecretStr, ValidationError, field_validator, model_validator

"""PATHS-----------------------------------------------------------"""
# Backend root directory (configuration -> core_specs -> src -> backend)
BACKEND_ROOT = Path(__file__).resolve().parents[3]

# Configuration file lives beside this module, independent of the working directory
CONFIG_FILE_PATH = Path(__file__).resolve().parent / "config_file.json"

"""ENVIRONMENT MAPPINGS-----------------------------------------------------------"""
# Deployment overrides: environment variable -> configuration path
ENV_OVERRIDES: dict[str, tuple[str, ...]] = {
    "SERVER_PORT": ("network", "server_port"),
    "HOST": ("network", "host"),
    "WORKERS": ("network", "workers"),
    "RELOAD": ("network", "reload"),
    "LOG_LEVEL": ("logging", "logging_level"),
    "LOG_FILE_ENABLED": ("logging", "file_logging_enabled"),
    "REDIS_ENABLED": ("redis", "enabled"),
    "REDIS_HOST": ("redis", "host"),
    "REDIS_PORT": ("redis", "port"),
    "REDIS_DB": ("redis", "db"),
    "CORS_ALLOWED_ORIGINS": ("cors", "allowed_origins"),
    "WORKER_EGRESS_PROXY_URL": ("worker", "egress_proxy_url"),
    "WORKER_CHROMIUM_SANDBOX": ("worker", "chromium_sandbox"),
}

# Environment variables whose values are lists (comma-separated)
LIST_ENV_VARIABLES = {"CORS_ALLOWED_ORIGINS"}

# Secrets: environment variable -> configuration path (never stored in JSON)
ENV_SECRETS: dict[str, tuple[str, ...]] = {
    "REDIS_PASSWORD": ("redis", "password"),
    "ABUSE_CH_AUTH_KEY": ("threat_intel", "providers", "urlhaus", "auth_key"),
    "GOOGLE_SAFE_BROWSING_API_KEY": ("threat_intel", "providers", "google_safe_browsing", "api_key"),
}


class ConfigurationError(Exception):
    """Raised when the configuration cannot be read, parsed, or validated."""


"""MODELS-----------------------------------------------------------"""


class _StrictModel(BaseModel):
    """Base model rejecting unknown keys so configuration typos fail loudly."""

    model_config = ConfigDict(extra="forbid")


class AppInfoSettings(_StrictModel):
    title: str = Field(min_length=1)
    version: str = Field(min_length=1)
    description: str = Field(min_length=1)
    docs_enabled: bool = True


class LoggingSettings(_StrictModel):
    logging_level: Literal["critical", "error", "warning", "info", "debug", "notset"]
    dir_name: str = Field(min_length=1)
    log_file_name: str = Field(min_length=1)
    file_logging_enabled: bool = True

    @field_validator("logging_level", mode="before")
    @classmethod
    def _lowercase_level(cls, value: Any) -> Any:
        return value.strip().lower() if isinstance(value, str) else value

    @property
    def directory(self) -> Path:
        """Log directory resolved against the backend root when relative."""
        path = Path(self.dir_name)
        return path if path.is_absolute() else BACKEND_ROOT / path


class NetworkSettings(_StrictModel):
    uvicorn_app_reference: str = Field(min_length=1)
    server_port: int = Field(ge=1, le=65535)
    host: str = Field(min_length=1)
    reload: bool
    workers: int = Field(ge=1)
    proxy_headers: bool


class CorsSettings(_StrictModel):
    allowed_origins: list[str]
    allowed_methods: list[str]
    allowed_headers: list[str]
    allow_credentials: bool

    @field_validator("allowed_origins")
    @classmethod
    def _strip_origins(cls, value: list[str]) -> list[str]:
        origins = [origin.strip() for origin in value if origin.strip()]
        if "*" in origins:
            raise ValueError("wildcard origins are not allowed; list explicit origins")
        return origins


class RedisSettings(_StrictModel):
    enabled: bool
    host: str = Field(min_length=1)
    port: int = Field(ge=1, le=65535)
    db: int = Field(ge=0)
    socket_timeout_seconds: float = Field(gt=0)
    password: SecretStr | None = None


class EndpointSettings(_StrictModel):
    request_limit: int = Field(ge=1)
    unit_of_time_for_limit: Literal["second", "minute", "hour", "day"]
    endpoint_prefix: str
    endpoint_tag: str = Field(min_length=1)
    endpoint_route: str = Field(min_length=1)

    @field_validator("endpoint_prefix")
    @classmethod
    def _prefix_format(cls, value: str) -> str:
        if value and (not value.startswith("/") or value.endswith("/")):
            raise ValueError("endpoint_prefix must start with '/' and must not end with '/'")
        return value

    @field_validator("endpoint_route")
    @classmethod
    def _route_format(cls, value: str) -> str:
        if not value.startswith("/"):
            raise ValueError("endpoint_route must start with '/'")
        return value

    @property
    def rate_limit(self) -> str:
        """Rate-limit expression understood by SlowAPI, e.g. ``"30/minute"``."""
        return f"{self.request_limit}/{self.unit_of_time_for_limit}"

    @property
    def full_path(self) -> str:
        """Complete URL path (prefix + route)."""
        return f"{self.endpoint_prefix}{self.endpoint_route}"


class EndpointsSettings(_StrictModel):
    health: EndpointSettings
    create_analysis: EndpointSettings
    get_analysis: EndpointSettings
    get_analysis_screenshot: EndpointSettings
    favicon: EndpointSettings


class AnalysisSettings(_StrictModel):
    report_ttl_seconds: int = Field(ge=60)
    max_request_body_bytes: int = Field(ge=256)
    max_url_length: int = Field(ge=16)
    max_redirects: int = Field(ge=0, le=50)
    navigation_timeout_seconds: int = Field(ge=1)
    max_response_bytes: int = Field(ge=1024)
    screenshot_max_bytes: int = Field(ge=1024)
    screenshot_max_width: int = Field(ge=100)
    screenshot_max_height: int = Field(ge=100)
    dns_timeout_seconds: float = Field(gt=0, le=30)


class QueueSettings(_StrictModel):
    analysis_queue_name: str = Field(min_length=1)
    max_retries: int = Field(ge=0, le=5)
    job_lock_ttl_seconds: int = Field(ge=1)


class SsrfPolicySettings(_StrictModel):
    allowed_schemes: list[Literal["http", "https"]] = Field(min_length=1)
    allowed_ports: list[int] = Field(min_length=1)
    blocked_hostnames: list[str]
    blocked_hostname_suffixes: list[str]
    require_dotted_hostname: bool
    blocked_networks: list[str]

    @field_validator("allowed_ports")
    @classmethod
    def _valid_ports(cls, value: list[int]) -> list[int]:
        for port in value:
            if not 1 <= port <= 65535:
                raise ValueError(f"invalid port {port}")
        return value

    @field_validator("blocked_hostnames")
    @classmethod
    def _normalize_hostnames(cls, value: list[str]) -> list[str]:
        return [hostname.strip().lower().rstrip(".") for hostname in value]

    @field_validator("blocked_hostname_suffixes")
    @classmethod
    def _normalize_suffixes(cls, value: list[str]) -> list[str]:
        suffixes = []
        for suffix in value:
            normalized = suffix.strip().lower().rstrip(".")
            if not normalized.startswith(".") or len(normalized) < 2:
                raise ValueError(f"hostname suffix '{suffix}' must start with '.'")
            suffixes.append(normalized)
        return suffixes

    @field_validator("blocked_networks")
    @classmethod
    def _valid_networks(cls, value: list[str]) -> list[str]:
        for network in value:
            try:
                ipaddress.ip_network(network, strict=True)
            except ValueError as exc:
                raise ValueError(f"invalid network '{network}': {exc}") from exc
        return value

    @property
    def networks(self) -> list[ipaddress.IPv4Network | ipaddress.IPv6Network]:
        """Blocked networks parsed into ``ipaddress`` objects."""
        return [ipaddress.ip_network(network) for network in self.blocked_networks]


class UrlhausSettings(_StrictModel):
    enabled: bool
    api_url: str = Field(pattern=r"^https://")
    auth_key: SecretStr | None = None


class GoogleSafeBrowsingSettings(_StrictModel):
    enabled: bool
    api_url: str = Field(pattern=r"^https://")
    client_id: str = Field(min_length=1)
    api_key: SecretStr | None = None


class ThreatIntelProvidersSettings(_StrictModel):
    urlhaus: UrlhausSettings
    google_safe_browsing: GoogleSafeBrowsingSettings


class ThreatIntelSettings(_StrictModel):
    request_timeout_seconds: float = Field(gt=0, le=30)
    cache_ttl_seconds: int = Field(ge=0, le=86400)
    max_lookups_per_analysis: int = Field(ge=1, le=20)
    providers: ThreatIntelProvidersSettings


class RiskScoringSettings(_StrictModel):
    high_threshold: int = Field(ge=1, le=100)
    suspicious_threshold: int = Field(ge=1, le=100)

    @model_validator(mode="after")
    def _ordered(self) -> "RiskScoringSettings":
        if self.suspicious_threshold >= self.high_threshold:
            raise ValueError("suspicious_threshold must be lower than high_threshold")
        return self


class WorkerSettings(_StrictModel):
    """Sandbox worker and browser settings."""

    egress_proxy_url: str | None = None
    chromium_sandbox: bool = True
    viewport_width: int = Field(ge=200, le=1920)
    viewport_height: int = Field(ge=200, le=4000)
    user_agent: str = Field(min_length=10)
    locale: str = Field(min_length=2)
    settle_time_seconds: float = Field(ge=0, le=15)
    screenshot_jpeg_quality: int = Field(ge=10, le=95)
    max_title_chars: int = Field(ge=10, le=1000)
    max_visible_text_chars: int = Field(ge=0, le=5000)
    heartbeat_interval_seconds: float = Field(gt=0)

    @field_validator("egress_proxy_url")
    @classmethod
    def _proxy_format(cls, value: str | None) -> str | None:
        if value is None or not value.strip():
            return None
        if not value.startswith(("http://", "https://")):
            raise ValueError("egress_proxy_url must be an http(s) proxy URL")
        return value.strip()


class WebSocketTransportSettings(_StrictModel):
    """Reserved for a future WebSocket status transport; not implemented yet."""

    enabled: Literal[False] = False
    endpoint_prefix: str

    @field_validator("endpoint_prefix")
    @classmethod
    def _prefix_format(cls, value: str) -> str:
        if not value.startswith("/") or value.endswith("/"):
            raise ValueError("endpoint_prefix must start with '/' and must not end with '/'")
        return value


class TransportsSettings(_StrictModel):
    websocket: WebSocketTransportSettings


class AppSettings(_StrictModel):
    """Validated, fully merged backend configuration."""

    app: AppInfoSettings
    logging: LoggingSettings
    network: NetworkSettings
    cors: CorsSettings
    redis: RedisSettings
    endpoints: EndpointsSettings
    analysis: AnalysisSettings
    queue: QueueSettings
    ssrf_policy: SsrfPolicySettings
    threat_intel: ThreatIntelSettings
    risk_scoring: RiskScoringSettings
    worker: WorkerSettings
    transports: TransportsSettings


"""METHODS-----------------------------------------------------------"""


def read_config_json(file_path: Path) -> dict[str, Any]:
    """
    Read and parse the JSON configuration file.

    Parameters:
        file_path (Path): Path to the JSON configuration file.

    Returns:
        dict: Parsed configuration data.

    Raises:
        ConfigurationError: If the file is missing, unreadable, or not a JSON object.
    """
    try:
        data = json.loads(Path(file_path).read_text(encoding="utf-8"))
    except FileNotFoundError as exc:
        raise ConfigurationError(f"Configuration file not found: {file_path}") from exc
    except json.JSONDecodeError as exc:
        raise ConfigurationError(f"Configuration file is not valid JSON: {file_path} ({exc})") from exc
    except OSError as exc:
        raise ConfigurationError(f"Configuration file could not be read: {file_path} ({exc})") from exc
    if not isinstance(data, dict):
        raise ConfigurationError(f"Configuration root must be a JSON object: {file_path}")
    return data


def _set_path(data: dict[str, Any], path: tuple[str, ...], value: Any) -> None:
    node = data
    for key in path[:-1]:
        node = node.setdefault(key, {})
    node[path[-1]] = value


def apply_environment(data: dict[str, Any], environ: Mapping[str, str]) -> dict[str, Any]:
    """
    Apply whitelisted environment overrides and secrets on top of JSON data.

    Parameters:
        data (dict): Configuration loaded from JSON (modified in place).
        environ (Mapping): Environment variables to read from.

    Returns:
        dict: The merged configuration data.
    """
    for variable, path in ENV_OVERRIDES.items():
        raw = environ.get(variable)
        if raw is None or raw.strip() == "":
            continue
        value: Any = [item.strip() for item in raw.split(",")] if variable in LIST_ENV_VARIABLES else raw.strip()
        _set_path(data, path, value)

    for variable, path in ENV_SECRETS.items():
        raw = environ.get(variable)
        if raw:
            _set_path(data, path, raw)
    return data


def load_settings(
    config_path: Path = CONFIG_FILE_PATH,
    environ: Mapping[str, str] | None = None,
) -> AppSettings:
    """
    Load, merge, and validate the backend configuration.

    Parameters:
        config_path (Path): JSON configuration file to read.
        environ (Mapping | None): Environment to apply; defaults to ``os.environ``.

    Returns:
        AppSettings: Validated configuration.

    Raises:
        ConfigurationError: If reading, parsing, or validation fails.
    """
    data = apply_environment(read_config_json(config_path), os.environ if environ is None else environ)
    try:
        return AppSettings.model_validate(data)
    except ValidationError as exc:
        raise ConfigurationError(f"Invalid configuration in {config_path}:\n{exc}") from exc


"""VARIABLES-----------------------------------------------------------"""
# Validated configuration used by the rest of the backend (fails fast on error)
try:
    settings = load_settings()
except ConfigurationError as config_error:
    sys.stderr.write(f"FATAL: {config_error}\n")
    raise SystemExit(1) from config_error
