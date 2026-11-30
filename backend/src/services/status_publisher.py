"""
#############################################################################
### Status publisher file
###
### @file status_publisher.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Publishes analysis status changes. Clients currently poll the REST API, so
the initial publisher only writes the updated record to the ephemeral state
store. A future WebSocket transport can add a publisher that also fans the
update out (for example through Redis pub/sub) without changing callers.
"""

# Native imports
from typing import Protocol

# Other files imports
from src.models.analysis_models import AnalysisRecord
from src.resources.state.analysis_repository import AnalysisRepository


class StatusPublisher(Protocol):
    """Receives every status change of an analysis."""

    async def publish(self, record: AnalysisRecord) -> bool:
        """Persist/announce ``record``. Returns False if the analysis expired."""
        ...


class RepositoryStatusPublisher:
    """Stores status changes in Redis, where polling clients read them."""

    def __init__(self, repository: AnalysisRepository) -> None:
        self._repository = repository

    async def publish(self, record: AnalysisRecord) -> bool:
        return await self._repository.save(record)
