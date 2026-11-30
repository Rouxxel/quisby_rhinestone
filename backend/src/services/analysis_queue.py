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
import asyncio
from typing import Protocol

# Third-party imports
from dramatiq import Broker

# Other files imports
from src.worker.broker import enqueue_analysis


class AnalysisQueue(Protocol):
    """Anything able to hand an analysis job to the sandbox workers."""

    async def enqueue(self, analysis_id: str) -> None:
        """Submit a job. Raises on failure."""
        ...


class DramatiqAnalysisQueue:
    """Enqueues analysis jobs on the Dramatiq broker shared with the workers."""

    def __init__(self, broker: Broker, queue_name: str) -> None:
        self._broker = broker
        self._queue_name = queue_name

    async def enqueue(self, analysis_id: str) -> None:
        # The Dramatiq Redis client is synchronous; keep the event loop free
        await asyncio.to_thread(enqueue_analysis, self._broker, self._queue_name, analysis_id)
