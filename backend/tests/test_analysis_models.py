"""Tests for analysis contracts: serialization, aliasing, and validation."""

from datetime import UTC, datetime, timedelta

import pytest
from pydantic import ValidationError

from src.models.analysis_models import (
    AnalysisCreateRequest,
    AnalysisError,
    AnalysisRecord,
    AnalysisStatus,
    Confidence,
    Indicator,
    IndicatorCategory,
    PageSummary,
    RedirectHop,
    RiskLevel,
    Severity,
    ThreatIntelResult,
    TlsSummary,
    utc_now,
)
from src.models.error_models import ApiError, ErrorCode, ErrorResponse

CREATED = datetime(2026, 11, 30, 12, 0, 0, tzinfo=UTC)


def _record(**overrides: object) -> AnalysisRecord:
    data: dict[str, object] = {
        "id": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
        "status": AnalysisStatus.QUEUED,
        "input_url": "https://short.example.com/abc",
        "normalized_url": "https://short.example.com/abc",
        "canonical_url_hash": "sha256:" + "0" * 64,
        "created_at": CREATED,
        "expires_at": CREATED + timedelta(minutes=30),
    }
    data.update(overrides)
    return AnalysisRecord.model_validate(data)


def test_no_safe_risk_level_exists() -> None:
    assert "safe" not in {level.value for level in RiskLevel}


def test_active_statuses() -> None:
    assert {status for status in AnalysisStatus if status.is_active} == {AnalysisStatus.QUEUED, AnalysisStatus.RUNNING}


def test_utc_now_has_no_microseconds() -> None:
    now = utc_now()
    assert now.microsecond == 0
    assert now.tzinfo is UTC


def test_create_request_rejects_extra_fields_and_blank_url() -> None:
    assert AnalysisCreateRequest.model_validate({"url": "https://a.test"}).url == "https://a.test"
    with pytest.raises(ValidationError):
        AnalysisCreateRequest.model_validate({"url": "https://a.test", "deviceId": "abc"})
    with pytest.raises(ValidationError):
        AnalysisCreateRequest.model_validate({"url": "   "})
    with pytest.raises(ValidationError):
        AnalysisCreateRequest.model_validate({})


def test_created_response_uses_camel_case_and_z_timestamps() -> None:
    body = _record().to_created_response().model_dump(by_alias=True, mode="json")
    assert body == {
        "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
        "status": "queued",
        "createdAt": "2026-11-30T12:00:00Z",
        "expiresAt": "2026-11-30T12:30:00Z",
    }


def test_queued_status_response_omits_report_fields() -> None:
    body = _record().to_status_response("/shot").model_dump(by_alias=True, mode="json", exclude_none=True)
    assert body == {
        "analysisId": "3f2b8f1e-6a0c-4d5e-9b7a-1c2d3e4f5a6b",
        "status": "queued",
        "inputUrl": "https://short.example.com/abc",
        "createdAt": "2026-11-30T12:00:00Z",
        "expiresAt": "2026-11-30T12:30:00Z",
    }


def test_completed_status_response_contains_full_report() -> None:
    record = _record(
        status=AnalysisStatus.COMPLETED,
        final_url="https://destination.example.com/login",
        risk_score=72,
        risk_level=RiskLevel.HIGH,
        confidence=Confidence.MEDIUM,
        summary="Redirects and asks for credentials.",
        redirects=[RedirectHop(sequence=0, url="https://short.example.com/abc", status_code=302)],
        tls=TlsSummary(valid=True, issuer="CA", subject="destination.example.com", expires_at=CREATED),
        page=PageSummary(title="Sign in", requests_credentials=True, requested_permissions=["notifications"]),
        indicators=[
            Indicator(
                code="credential_form",
                category=IndicatorCategory.PAGE_BEHAVIOR,
                severity=Severity.HIGH,
                confidence=Confidence.MEDIUM,
                message="The page asks for credentials.",
            )
        ],
        threat_intel=ThreatIntelResult(sources_checked=["urlhaus"], checked_at=CREATED),
        screenshot_content_type="image/png",
        started_at=CREATED,
        completed_at=CREATED + timedelta(seconds=18),
    )
    body = record.to_status_response("/api/v1/analyses/x/screenshot").model_dump(
        by_alias=True, mode="json", exclude_none=True
    )
    assert body["riskLevel"] == "high"
    assert body["screenshotUrl"] == "/api/v1/analyses/x/screenshot"
    assert body["redirects"] == [{"sequence": 0, "url": "https://short.example.com/abc", "statusCode": 302}]
    assert body["tls"]["expiresAt"] == "2026-11-30T12:00:00Z"
    assert body["page"]["requestsCredentials"] is True
    assert body["indicators"][0]["category"] == "page_behavior"
    assert body["threatIntel"] == {
        "matches": [],
        "sourcesChecked": ["urlhaus"],
        "sourcesFailed": [],
        "checkedAt": "2026-11-30T12:00:00Z",
    }
    assert body["reportVersion"] == 1
    assert body["completedAt"] == "2026-11-30T12:00:18Z"
    assert "normalizedUrl" not in body
    assert "screenshotContentType" not in body


def test_completed_without_screenshot_or_risk_level() -> None:
    body = (
        _record(status=AnalysisStatus.COMPLETED)
        .to_status_response("/shot")
        .model_dump(by_alias=True, mode="json", exclude_none=True)
    )
    assert "screenshotUrl" not in body
    assert body["riskLevel"] == "unknown"


@pytest.mark.parametrize("status", [AnalysisStatus.FAILED, AnalysisStatus.REJECTED])
def test_failed_status_response_is_unknown_with_error(status: AnalysisStatus) -> None:
    record = _record(
        status=status,
        error=AnalysisError(code="navigation_timeout", message="Timed out."),
        completed_at=CREATED,
        risk_score=10,
    )
    body = record.to_status_response("/shot").model_dump(by_alias=True, mode="json", exclude_none=True)
    assert body["riskLevel"] == "unknown"
    assert body["error"] == {"code": "navigation_timeout", "message": "Timed out."}
    assert "riskScore" not in body


def test_record_round_trips_through_json() -> None:
    record = _record(indicators=[], redirects=[RedirectHop(sequence=0, url="https://a.test/")])
    assert AnalysisRecord.model_validate_json(record.model_dump_json()) == record


@pytest.mark.parametrize(
    "overrides",
    [{"risk_score": 101}, {"risk_score": -1}, {"status": "safe"}, {"unexpected": True}],
)
def test_record_validation(overrides: dict[str, object]) -> None:
    with pytest.raises(ValidationError):
        _record(**overrides)


def test_redirect_and_indicator_validation() -> None:
    with pytest.raises(ValidationError):
        RedirectHop(sequence=-1, url="https://a.test")
    with pytest.raises(ValidationError):
        RedirectHop(sequence=0, url="https://a.test", status_code=99)
    with pytest.raises(ValidationError):
        Indicator.model_validate(
            {"code": "x", "category": "unknown", "severity": "high", "confidence": "high", "message": "m"}
        )


def test_error_envelope_and_api_error() -> None:
    assert ErrorResponse(detail="d", code=ErrorCode.INVALID_URL).model_dump(mode="json") == {
        "detail": "d",
        "code": "invalid_url",
    }
    error = ApiError(403, ErrorCode.DESTINATION_POLICY_BLOCKED, "blocked")
    assert (error.status_code, error.code, error.detail, str(error)) == (
        403,
        ErrorCode.DESTINATION_POLICY_BLOCKED,
        "blocked",
        "blocked",
    )
