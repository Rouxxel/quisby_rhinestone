"""
#############################################################################
### Analysis queue file
###
### @file analysis_queue.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Producer side of the analysis job queue. Messages carry only the analysis
ID; workers load everything else from the ephemeral state store and
validate it independently.
"""

# Native imports
from typing import Protocol

# Third-party imports
from redis.asyncio import Redis


class AnalysisQueue(Protocol):
    """Anything able to hand an analysis job to the sandbox workers."""

    async def enqueue(self, analysis_id: str) -> None:
        """Submit a job. Raises on failure."""
        ...


class RedisListAnalysisQueue:
    """Minimal queue producer: pushes job IDs onto a Redis list."""

    def __init__(self, client: Redis, queue_name: str) -> None:
        self._client = client
        self._key = f"queue:{queue_name}"

    async def enqueue(self, analysis_id: str) -> None:
        await self._client.rpush(self._key, analysis_id)
