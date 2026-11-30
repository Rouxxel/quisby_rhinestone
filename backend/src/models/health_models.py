"""
#############################################################################
### Health models file
###
### @file health_models.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Response schema for the health endpoint, serialized with camelCase keys as
defined in the API specification.
"""

# Native imports
from typing import Literal

# Third-party imports
from pydantic import BaseModel, ConfigDict
from pydantic.alias_generators import to_camel

ComponentStatus = Literal["available", "unavailable", "disabled"]


class HealthResponse(BaseModel):
    """Service health without infrastructure details."""

    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)

    status: Literal["ok", "degraded"]
    queue: ComponentStatus
    ephemeral_state_store: ComponentStatus
    artifact_store: ComponentStatus
    version: str
