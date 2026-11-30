"""
#############################################################################
### Redis cache service module
###
### @file redis_service.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Asynchronous helpers for short-lived JSON values in Redis. Every write
requires a TTL so no value can accidentally become durable state.
"""

# Native imports
import json
from typing import Any

# Other files imports
from src.resources.cache.redis_client import redis_manager

"""METHODS-----------------------------------------------------------"""


async def cache_get(key: str) -> Any | None:
    """
    Retrieve and deserialize a JSON value.

    Returns:
        The stored value, or ``None`` if missing, invalid, or Redis is unavailable.
    """
    client = redis_manager.client
    if client is None:
        return None
    try:
        raw = await client.get(key)
        return None if raw is None else json.loads(raw)
    except Exception:
        return None


async def cache_set(key: str, value: Any, ttl_seconds: int) -> bool:
    """
    Store a JSON value with a mandatory TTL.

    Returns:
        True if stored, False otherwise.

    Raises:
        ValueError: If ``ttl_seconds`` is not positive.
    """
    if ttl_seconds <= 0:
        raise ValueError("ttl_seconds must be positive")
    client = redis_manager.client
    if client is None:
        return False
    try:
        await client.set(key, json.dumps(value), ex=ttl_seconds)
    except Exception:
        return False
    return True


async def cache_delete(key: str) -> bool:
    """
    Delete a key.

    Returns:
        True if deleted (or absent), False if Redis is unavailable.
    """
    client = redis_manager.client
    if client is None:
        return False
    try:
        await client.delete(key)
    except Exception:
        return False
    return True
