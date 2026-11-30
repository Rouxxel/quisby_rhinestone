"""Tests for deterministic risk scoring, confidence, the indicator catalog, and report language."""

import json
import re
from pathlib import Path

import pytest

from src.core_specs.catalog.catalog_loader import CATALOG_FILE_PATH, IndicatorCatalog, catalog, load_catalog
from src.core_specs.configuration.config_loader import RiskScoringSettings, settings
from src.models.analysis_models import (
    Confidence,
    Indicator,
    RedirectHop,
    RiskLevel,
    ThreatIntelResult,
    TlsSummary,
)
from src.services.risk_scoring import (
    COMBINATION_BONUS,
    SUMMARIES,
    EvidenceQuality,
    assess_confidence,
    assess_risk,
)
from src.worker.evidence import BrowserEvidence, NavigationError
from src.worker.indicators import derive_indicators, domain_indicators

THRESHOLDS = settings.risk_scoring
FULL = EvidenceQuality(page_loaded=True, complete=True, screenshot_captured=True)
CHECKED = ThreatIntelResult(sources_checked=["urlhaus"])
UNCHECKED = ThreatIntelResult(sources_failed=["urlhaus"])


def _indicators(*codes: str) -> list[Indicator]:
    values = {
        "source": "URLhaus",
        "threat": "malware",
        "file_types": ".apk",
        "permissions": "camera",
        "hops": "twice",
        "final_host": "other.test",
        "host": "xn--test.test",
        "status": 404,
    }
    return [
        catalog.build(code, **{k: v for k, v in values.items() if k in catalog.indicators[code].placeholders})
        for code in codes
    ]


"""SCORING RULES-----------------------------------------------------------"""


def test_no_indicators_with_full_evidence_is_no_major_indicators() -> None:
    result = assess_risk([], CHECKED, FULL, THRESHOLDS)
    assert (result.score, result.level, result.confidence) == (0, RiskLevel.NO_MAJOR_INDICATORS, Confidence.HIGH)
    assert result.summary == SUMMARIES[RiskLevel.NO_MAJOR_INDICATORS]


@pytest.mark.parametrize("code", ["known_malicious_url", "reputation_list_match"])
def test_reputation_match_is_always_high(code: str) -> None:
    result = assess_risk(_indicators(code), UNCHECKED, EvidenceQuality(False, False, False), THRESHOLDS)
    assert result.level is RiskLevel.HIGH


@pytest.mark.parametrize(
    ("codes", "level"),
    [
        (("credential_form",), RiskLevel.SUSPICIOUS),
        (("payment_form",), RiskLevel.SUSPICIOUS),
        (("executable_download_attempt",), RiskLevel.SUSPICIOUS),
        (("blocked_network_requests",), RiskLevel.SUSPICIOUS),
        (("invalid_certificate",), RiskLevel.SUSPICIOUS),
        (("host_serving_malware",), RiskLevel.NO_MAJOR_INDICATORS),
        (("host_serving_malware", "download_attempt"), RiskLevel.SUSPICIOUS),
        (("credential_form", "invalid_certificate"), RiskLevel.HIGH),
        (("credential_form", "payment_form", "cross_site_redirect"), RiskLevel.HIGH),
        (("executable_download_attempt", "ip_address_host"), RiskLevel.HIGH),
        (("redirect_chain",), RiskLevel.NO_MAJOR_INDICATORS),
        (("redirect_chain", "cross_site_redirect"), RiskLevel.NO_MAJOR_INDICATORS),
        (("insecure_transport",), RiskLevel.NO_MAJOR_INDICATORS),
        (("host_malware_history",), RiskLevel.NO_MAJOR_INDICATORS),
        (("previously_reported_url", "host_malware_history"), RiskLevel.SUSPICIOUS),
        (("previously_reported_url",), RiskLevel.NO_MAJOR_INDICATORS),
        (("popup_attempt", "hidden_frames", "client_side_redirect"), RiskLevel.NO_MAJOR_INDICATORS),
        (("error_status", "analysis_truncated"), RiskLevel.NO_MAJOR_INDICATORS),
    ],
)
def test_scoring_rules(codes: tuple[str, ...], level: RiskLevel) -> None:
    assert assess_risk(_indicators(*codes), CHECKED, FULL, THRESHOLDS).level is level


def test_score_is_sum_of_distinct_weights_with_cap() -> None:
    result = assess_risk(_indicators("credential_form", "credential_form", "popup_attempt"), CHECKED, FULL, THRESHOLDS)
    assert result.score == catalog.weight("credential_form") + catalog.weight("popup_attempt")
    everything = assess_risk(_indicators(*catalog.indicators), CHECKED, FULL, THRESHOLDS)
    assert everything.score == 100


def test_combination_bonus() -> None:
    plain = assess_risk(_indicators("credential_form", "redirect_chain"), CHECKED, FULL, THRESHOLDS)
    combined = assess_risk(_indicators("credential_form", "insecure_transport"), CHECKED, FULL, THRESHOLDS)
    expected = catalog.weight("credential_form") + catalog.weight("insecure_transport") + COMBINATION_BONUS
    assert combined.score == expected
    assert plain.score == catalog.weight("credential_form") + catalog.weight("redirect_chain")


def test_thresholds_come_from_configuration() -> None:
    strict = RiskScoringSettings(high_threshold=20, suspicious_threshold=5)
    assert assess_risk(_indicators("credential_form"), CHECKED, FULL, strict).level is RiskLevel.HIGH
    assert assess_risk(_indicators("redirect_chain"), CHECKED, FULL, strict).level is RiskLevel.SUSPICIOUS
    with pytest.raises(ValueError):
        RiskScoringSettings(high_threshold=20, suspicious_threshold=20)


def test_summary_explains_top_reasons() -> None:
    result = assess_risk(
        _indicators("credential_form", "invalid_certificate", "popup_attempt", "redirect_chain"),
        CHECKED,
        FULL,
        THRESHOLDS,
    )
    assert result.summary.startswith("This link shows strong warning signs: ")
    assert "invalid security certificate" in result.summary and "asks for a password" in result.summary
    assert "opens extra windows" in result.summary
    assert "redirects" not in result.summary.split(":")[1].split(".")[0]
    single = assess_risk(_indicators("payment_form"), CHECKED, FULL, THRESHOLDS)
    assert "asks for payment details." in single.summary


"""CONFIDENCE AND UNKNOWN-----------------------------------------------------------"""


@pytest.mark.parametrize(
    ("quality", "threat_intel", "expected"),
    [
        (FULL, CHECKED, Confidence.HIGH),
        (FULL, UNCHECKED, Confidence.MEDIUM),
        (FULL, None, Confidence.MEDIUM),
        (EvidenceQuality(True, False, True), CHECKED, Confidence.MEDIUM),
        (EvidenceQuality(True, True, False), CHECKED, Confidence.MEDIUM),
        (EvidenceQuality(True, False, False), UNCHECKED, Confidence.LOW),
        (EvidenceQuality(False, True, True), CHECKED, Confidence.LOW),
    ],
)
def test_confidence(quality: EvidenceQuality, threat_intel: ThreatIntelResult | None, expected: Confidence) -> None:
    assert assess_confidence(quality, threat_intel) is expected


@pytest.mark.parametrize(
    "quality",
    [EvidenceQuality(False, True, True), EvidenceQuality(True, False, False), EvidenceQuality(False, False, False)],
)
def test_incomplete_analysis_without_warning_signs_is_unknown(quality: EvidenceQuality) -> None:
    result = assess_risk(_indicators("redirect_chain"), UNCHECKED, quality, THRESHOLDS)
    assert (result.level, result.score, result.confidence) == (RiskLevel.UNKNOWN, None, Confidence.LOW)
    assert result.summary == SUMMARIES[RiskLevel.UNKNOWN]


def test_incomplete_analysis_still_reports_warning_signs() -> None:
    result = assess_risk(_indicators("payment_form"), UNCHECKED, EvidenceQuality(False, False, False), THRESHOLDS)
    assert result.level is RiskLevel.SUSPICIOUS
    assert result.confidence is Confidence.LOW


"""INDICATOR DERIVATION FIXTURES-----------------------------------------------------------"""


@pytest.mark.parametrize(
    ("urls", "codes"),
    [
        (["https://93.184.216.34/x"], {"ip_address_host"}),
        (["https://[2606:4700::1111]/"], {"ip_address_host"}),
        (["https://xn--pypal-4ve.test/"], {"punycode_domain"}),
        (["https://login.bank.example.com.attacker.test/"], {"deep_subdomain"}),
        (["https://www.example.com/"], set()),
    ],
)
def test_domain_indicators(urls: list[str], codes: set[str]) -> None:
    assert {indicator.code for indicator in domain_indicators(urls)} == codes


@pytest.mark.parametrize(
    ("file_types", "code"),
    [([".apk"], "executable_download_attempt"), ([".pdf"], "download_attempt"), ([], "download_attempt")],
)
def test_download_classification(file_types: list[str], code: str) -> None:
    evidence = BrowserEvidence(final_url="https://a.test/", download_attempts=1, download_file_types=file_types)
    codes = {indicator.code for indicator in derive_indicators("https://a.test/", evidence)}
    assert code in codes


def test_redirect_severity_grows_with_hops() -> None:
    one = BrowserEvidence(
        final_url="https://a.test/b", redirects=[RedirectHop(sequence=i, url="https://a.test/") for i in range(2)]
    )
    three = BrowserEvidence(
        final_url="https://a.test/b", redirects=[RedirectHop(sequence=i, url="https://a.test/") for i in range(4)]
    )
    first = next(i for i in derive_indicators("https://a.test/", one) if i.code == "redirect_chain")
    second = next(i for i in derive_indicators("https://a.test/", three) if i.code == "redirect_chain")
    assert (first.severity, "once" in first.message) == ("low", True)
    assert (second.severity, "3 times" in second.message) == ("medium", True)


def test_quiet_https_page_has_no_indicators() -> None:
    evidence = BrowserEvidence(
        final_url="https://a.test/",
        final_status=200,
        redirects=[RedirectHop(sequence=0, url="https://a.test/")],
        tls=TlsSummary(valid=True),
    )
    assert derive_indicators("https://a.test/", evidence) == []


"""CATALOG-----------------------------------------------------------"""

INDICATOR_SOURCE = Path("src/worker/indicators.py")


def test_catalog_and_indicator_code_stay_in_sync() -> None:
    source = INDICATOR_SOURCE.read_text(encoding="utf-8")
    built = set(re.findall(r'build\(\s*"([a-z_]+)"', source))
    quoted = set(re.findall(r'"([a-z_]+)"', source))
    # Every code the code builds exists in the catalog ...
    assert built <= set(catalog.indicators)
    # ... and every catalog entry is produced somewhere
    assert set(catalog.indicators) <= quoted


def test_catalog_is_valid_and_complete() -> None:
    loaded = load_catalog()
    assert loaded == catalog
    assert loaded.version >= 1
    raw = json.loads(CATALOG_FILE_PATH.read_text(encoding="utf-8"))
    assert set(raw["indicators"]) == set(loaded.indicators)
    for code, entry in loaded.indicators.items():
        assert re.fullmatch(r"[a-z][a-z_]+", code)
        assert entry.explanation.endswith(".") and entry.message.endswith((".", ")."))


def test_catalog_build_requires_placeholders() -> None:
    with pytest.raises(KeyError, match="missing values"):
        catalog.build("known_malicious_url")
    with pytest.raises(KeyError):
        catalog.build("not_a_code")
    assert catalog.weight("not_a_code") == 0


def test_invalid_catalog_is_rejected(tmp_path: Path) -> None:
    broken = tmp_path / "catalog.json"
    broken.write_text(json.dumps({"version": 1, "indicators": {"x": {"category": "nope"}}}), encoding="utf-8")
    with pytest.raises(ValueError):
        load_catalog(broken)
    assert isinstance(catalog, IndicatorCatalog)


"""REPORT LANGUAGE REVIEW-----------------------------------------------------------"""

# Wording that promises safety. Reports may only describe observations and uncertainty.
FORBIDDEN_WORDING = re.compile(
    r"\b(safe|safely|safety|virus[- ]free|malware[- ]free|clean|harmless|guaranteed? (safe|secure)|100% secure|"
    r"risk[- ]free|verified safe|no threats?)\b",
    re.IGNORECASE,
)


def _user_facing_texts() -> list[str]:
    texts: list[str] = []
    for entry in catalog.indicators.values():
        texts += [entry.title, entry.message, entry.explanation]
    texts += list(SUMMARIES.values())
    from src.worker import evidence

    for name in dir(evidence):
        candidate = getattr(evidence, name)
        if isinstance(candidate, type) and issubclass(candidate, NavigationError):
            texts.append(candidate.message)
    from src.services.analysis_service import WORKER_LOST_MESSAGE

    texts.append(WORKER_LOST_MESSAGE)
    return texts


def test_no_safety_promises_in_user_facing_text() -> None:
    offenders = [text for text in _user_facing_texts() if FORBIDDEN_WORDING.search(text)]
    assert offenders == []


def test_risk_levels_never_include_safe() -> None:
    assert all("safe" not in level.value for level in RiskLevel)
