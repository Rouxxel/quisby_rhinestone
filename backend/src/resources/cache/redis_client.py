"""
#############################################################################
### Redis client module
###
### @file redis_client.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Manages the asynchronous Redis connection used for the queue broker and the
ephemeral (TTL-based) analysis state. Connection failures are logged and
reported through the health endpoint instead of crashing the application.
"""

# Native imports
from typing import Literal

# Third-party imports
from redis.asyncio import Redis

# Other files imports
from src.core_specs.configuration.config_loader import RedisSettings, settings
from src.utils.custom_logger import log_handler

RedisStatus = Literal["available", "unavailable", "disabled"]


"""CLASS-----------------------------------------------------------"""


class RedisManager:
    """Owns the lifecycle of the shared asynchronous Redis client."""

    def __init__(self, redis_settings: RedisSettings) -> None:
        self._settings = redis_settings
        self._client: Redis | None = None

    @property
    def enabled(self) -> bool:
        """Whether Redis is enabled in the configuration."""
        return self._settings.enabled

    @property
    def client(self) -> Redis | None:
        """The connected client, or ``None`` when disabled or unavailable."""
        return self._client

    async def connect(self, client: Redis | None = None) -> None:
        """
        Create (or adopt) the Redis client and verify connectivity.

        Parameters:
            client (Redis | None): Optional pre-built client (used by tests).
        """
        if not self.enabled:
            log_handler.info("Redis is disabled by configuration")
            return
        candidate = client or Redis(
            host=self._settings.host,
            port=self._settings.port,
            db=self._settings.db,
            password=self._settings.password.get_secret_value() if self._settings.password else None,
            socket_connect_timeout=self._settings.socket_timeout_seconds,
            socket_timeout=self._settings.socket_timeout_seconds,
            decode_responses=False,
        )
        try:
            await candidate.ping()
        except Exception as exc:
            log_handler.warning("Redis connection failed: %s", type(exc).__name__)
            await candidate.aclose()
            self._client = None
            return
        self._client = candidate
        log_handler.info("Redis connection established")

    async def status(self) -> RedisStatus:
        """
        Report Redis health without exposing connection details.

        Returns:
            str: ``"available"``, ``"unavailable"``, or ``"disabled"``.
        """
        if not self.enabled:
            return "disabled"
        if self._client is None:
            return "unavailable"
        try:
            await self._client.ping()
        except Exception:
            return "unavailable"
        return "available"

    async def close(self) -> None:
        """Close the Redis connection pool on application shutdown."""
        if self._client is None:
            return
        try:
            await self._client.aclose()
            log_handler.info("Redis connection closed")
        except Exception as exc:
            log_handler.warning("Error closing Redis connection: %s", type(exc).__name__)
        finally:
            self._client = None


"""VARIABLES-----------------------------------------------------------"""
# Shared Redis manager
redis_manager = RedisManager(settings.redis)
