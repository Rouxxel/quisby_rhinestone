"""
#############################################################################
### Analysis models file
###
### @file analysis_models.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Contracts for URL analyses: enums, report building blocks, the public
request/response schemas (camelCase JSON), and the internal ephemeral
``AnalysisRecord`` stored in Redis.

Status payloads are transport-agnostic: the same models serve REST
responses today and can serve as WebSocket message bodies later.
"""

# Native imports
from datetime import UTC, datetime
from enum import StrEnum
from typing import Annotated, Any

# Third-party imports
from pydantic import BaseModel, ConfigDict, Field, PlainSerializer, field_validator
from pydantic.alias_generators import to_camel

"""TIMESTAMPS-----------------------------------------------------------"""


def utc_now() -> datetime:
    """Current UTC time truncated to whole seconds."""
    return datetime.now(UTC).replace(microsecond=0)


def _serialize_timestamp(value: datetime) -> str:
    return value.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


# ISO 8601 UTC with a trailing "Z", e.g. 2026-11-30T12:00:00Z
Timestamp = Annotated[datetime, PlainSerializer(_serialize_timestamp, return_type=str)]


"""ENUMS-----------------------------------------------------------"""


class AnalysisStatus(StrEnum):
    QUEUED = "queued"
    RUNNING = "running"
    COMPLETED = "completed"
    FAILED = "failed"
    EXPIRED = "expired"
    REJECTED = "rejected"

    @property
    def is_active(self) -> bool:
        """Whether the job is still waiting for or undergoing analysis."""
        return self in (AnalysisStatus.QUEUED, AnalysisStatus.RUNNING)


class RiskLevel(StrEnum):
    """Risk levels. There is deliberately no ``safe`` value."""

    HIGH = "high"
    SUSPICIOUS = "suspicious"
    NO_MAJOR_INDICATORS = "no_major_indicators"
    UNKNOWN = "unknown"


class Confidence(StrEnum):
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"


class IndicatorCategory(StrEnum):
    DESTINATION = "destination"
    TRANSPORT = "transport"
    PAGE_BEHAVIOR = "page_behavior"
    REPUTATION = "reputation"
    CONTENT = "content"


class Severity(StrEnum):
    INFO = "info"
    LOW = "low"
    MEDIUM = "medium"
    HIGH = "high"


"""BASE MODELS-----------------------------------------------------------"""


class CamelModel(BaseModel):
    """Public schema serialized with camelCase keys."""

    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True, extra="forbid")


"""REPORT BUILDING BLOCKS-----------------------------------------------------------"""


class RedirectHop(CamelModel):
    sequence: int = Field(ge=0)
    url: str
    status_code: int | None = Field(default=None, ge=100, le=599)


class TlsSummary(CamelModel):
    valid: bool
    issuer: str | None = None
    subject: str | None = None
    expires_at: Timestamp | None = None


class PageSummary(CamelModel):
    title: str | None = None
    visible_text_summary: str | None = None
    requests_credentials: bool = False
    requests_payment_information: bool = False
    requested_permissions: list[str] = Field(default_factory=list)
    download_attempts: int = Field(default=0, ge=0)


class Indicator(CamelModel):
    code: str = Field(min_length=1)
    category: IndicatorCategory
    severity: Severity
    confidence: Confidence
    message: str = Field(min_length=1)


class ThreatIntelScope(StrEnum):
    """Whether a match concerns the exact link or only the website hosting it."""

    URL = "url"
    HOST = "host"


class ThreatIntelMatch(CamelModel):
    source: str
    type: str
    confidence: Confidence
    scope: ThreatIntelScope = ThreatIntelScope.URL
    active: bool | None = None
    reference: str | None = None


class ThreatIntelResult(CamelModel):
    matches: list[ThreatIntelMatch] = Field(default_factory=list)
    sources_checked: list[str] = Field(default_factory=list)
    sources_failed: list[str] = Field(default_factory=list)
    checked_at: Timestamp | None = None


class AnalysisError(CamelModel):
    code: str = Field(min_length=1)
    message: str = Field(min_length=1)


"""PUBLIC REQUEST/RESPONSE SCHEMAS-----------------------------------------------------------"""


class AnalysisCreateRequest(CamelModel):
    """Only the URL is accepted; no identifiers or device data."""

    url: str

    @field_validator("url")
    @classmethod
    def _not_blank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("url must not be empty")
        return value


class AnalysisCreatedResponse(CamelModel):
    analysis_id: str
    status: AnalysisStatus
    created_at: Timestamp
    expires_at: Timestamp


class AnalysisStatusResponse(CamelModel):
    """Status and, once available, the full report. Absent fields are omitted."""

    analysis_id: str
    status: AnalysisStatus
    input_url: str
    canonical_url_hash: str | None = None
    final_url: str | None = None
    risk_score: int | None = Field(default=None, ge=0, le=100)
    risk_level: RiskLevel | None = None
    confidence: Confidence | None = None
    summary: str | None = None
    redirects: list[RedirectHop] | None = None
    tls: TlsSummary | None = None
    page: PageSummary | None = None
    indicators: list[Indicator] | None = None
    threat_intel: ThreatIntelResult | None = None
    screenshot_url: str | None = None
    report_version: int | None = None
    error: AnalysisError | None = None
    created_at: Timestamp
    started_at: Timestamp | None = None
    completed_at: Timestamp | None = None
    expires_at: Timestamp


"""INTERNAL EPHEMERAL RECORD-----------------------------------------------------------"""

REPORT_VERSION = 1


class AnalysisRecord(BaseModel):
    """
    Ephemeral analysis state stored in Redis under a TTL.

    Contains sensitive URLs; it must never be logged and is deleted
    automatically when the TTL expires.
    """

    model_config = ConfigDict(extra="forbid")

    id: str
    status: AnalysisStatus
    input_url: str
    normalized_url: str
    canonical_url_hash: str
    final_url: str | None = None
    risk_score: int | None = Field(default=None, ge=0, le=100)
    risk_level: RiskLevel | None = None
    confidence: Confidence | None = None
    summary: str | None = None
    redirects: list[RedirectHop] = Field(default_factory=list)
    tls: TlsSummary | None = None
    page: PageSummary | None = None
    indicators: list[Indicator] = Field(default_factory=list)
    threat_intel: ThreatIntelResult | None = None
    screenshot_content_type: str | None = None
    report_version: int = REPORT_VERSION
    error: AnalysisError | None = None
    created_at: datetime
    started_at: datetime | None = None
    completed_at: datetime | None = None
    expires_at: datetime

    def to_created_response(self) -> AnalysisCreatedResponse:
        return AnalysisCreatedResponse(
            analysis_id=self.id, status=self.status, created_at=self.created_at, expires_at=self.expires_at
        )

    def to_status_response(self, screenshot_url: str | None = None) -> AnalysisStatusResponse:
        """
        Build the public status/report view of this record.

        Parameters:
            screenshot_url (str | None): Public screenshot path, included only
                for completed analyses that have a stored screenshot.
        """
        response: dict[str, Any] = {
            "analysis_id": self.id,
            "status": self.status,
            "input_url": self.input_url,
            "created_at": self.created_at,
            "started_at": self.started_at,
            "expires_at": self.expires_at,
        }
        if self.status is AnalysisStatus.COMPLETED:
            response.update(
                canonical_url_hash=self.canonical_url_hash,
                final_url=self.final_url,
                risk_score=self.risk_score,
                risk_level=self.risk_level or RiskLevel.UNKNOWN,
                confidence=self.confidence,
                summary=self.summary,
                redirects=self.redirects,
                tls=self.tls,
                page=self.page,
                indicators=self.indicators,
                threat_intel=self.threat_intel,
                screenshot_url=screenshot_url if self.screenshot_content_type else None,
                report_version=self.report_version,
                completed_at=self.completed_at,
            )
        elif self.status in (AnalysisStatus.FAILED, AnalysisStatus.REJECTED):
            response.update(risk_level=RiskLevel.UNKNOWN, error=self.error, completed_at=self.completed_at)
        return AnalysisStatusResponse(**response)
