"""
#############################################################################
### Risk scoring file
###
### @file risk_scoring.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Deterministic, explainable risk scoring.

    risk       how dangerous the observed destination appears
    confidence how much trustworthy evidence was collected

Rules:
    * The score is the sum of catalog weights of the distinct indicators
      found (plus a combination bonus), capped at 100.
    * A threat-intelligence match on the exact link is always ``high``.
    * Thresholds from ``risk_scoring`` in the configuration map the score to
      ``high`` / ``suspicious`` / ``no_major_indicators``.
    * Missing evidence lowers confidence. With low confidence and no warning
      signs the result is ``unknown``: an incomplete analysis is never
      presented as low risk.
"""

# Native imports
from dataclasses import dataclass

# Other files imports
from src.core_specs.catalog.catalog_loader import IndicatorCatalog, catalog
from src.core_specs.configuration.config_loader import RiskScoringSettings
from src.models.analysis_models import Confidence, Indicator, RiskLevel, ThreatIntelResult

# Indicators that alone justify a high rating
DECISIVE_CODES = {"known_malicious_url", "reputation_list_match"}

# Sensitive data requested on a destination that already looks untrustworthy
SENSITIVE_FORM_CODES = {"credential_form", "payment_form", "one_time_code_form"}
UNTRUSTED_CONTEXT_CODES = {"insecure_transport", "invalid_certificate", "cross_site_redirect", "ip_address_host"}
COMBINATION_BONUS = 15

_CONFIDENCE_ORDER = [Confidence.LOW, Confidence.MEDIUM, Confidence.HIGH]

SUMMARIES = {
    RiskLevel.HIGH: "This link shows strong warning signs: {reasons}. Avoid opening it or entering any information.",
    RiskLevel.SUSPICIOUS: "This link shows some warning signs: {reasons}. Be cautious and confirm it through a "
    "channel you trust before entering any information.",
    RiskLevel.NO_MAJOR_INDICATORS: "No major warning signs were found in the sandbox. This is not a guarantee: "
    "attackers can hide their behavior, so stay careful with personal information.",
    RiskLevel.UNKNOWN: "The sandbox could not collect enough evidence to assess this link. Treat it with caution.",
}


@dataclass(frozen=True)
class EvidenceQuality:
    """How complete the sandbox evidence is."""

    page_loaded: bool
    complete: bool
    screenshot_captured: bool


@dataclass(frozen=True)
class RiskAssessment:
    score: int | None
    level: RiskLevel
    confidence: Confidence
    summary: str


def _lower(confidence: Confidence, steps: int = 1) -> Confidence:
    return _CONFIDENCE_ORDER[max(_CONFIDENCE_ORDER.index(confidence) - steps, 0)]


def assess_confidence(quality: EvidenceQuality, threat_intel: ThreatIntelResult | None) -> Confidence:
    """Rate how much trustworthy evidence the analysis collected."""
    confidence = Confidence.HIGH
    if threat_intel is None or not threat_intel.sources_checked:
        confidence = _lower(confidence)
    if not quality.complete:
        confidence = _lower(confidence)
    if not quality.screenshot_captured:
        confidence = _lower(confidence)
    if not quality.page_loaded:
        confidence = Confidence.LOW
    return confidence


def _reasons(indicators: list[Indicator], indicator_catalog: IndicatorCatalog) -> str:
    ranked = sorted(
        {indicator.code for indicator in indicators if indicator_catalog.weight(indicator.code) > 0},
        key=lambda code: (-indicator_catalog.weight(code), code),
    )
    titles = [indicator_catalog.indicators[code].title.lower() for code in ranked[:3]]
    if len(titles) <= 1:
        return "".join(titles)
    return ", ".join(titles[:-1]) + " and " + titles[-1]


def assess_risk(
    indicators: list[Indicator],
    threat_intel: ThreatIntelResult | None,
    quality: EvidenceQuality,
    thresholds: RiskScoringSettings,
    indicator_catalog: IndicatorCatalog = catalog,
) -> RiskAssessment:
    """
    Combine indicators into a score, level, confidence, and summary.

    Parameters:
        indicators (list[Indicator]): All indicators of the report (including threat intelligence).
        threat_intel (ThreatIntelResult | None): Which sources answered.
        quality (EvidenceQuality): Completeness of the sandbox evidence.
        thresholds (RiskScoringSettings): Score thresholds from configuration.
        indicator_catalog (IndicatorCatalog): Source of weights and titles.

    Returns:
        RiskAssessment: The explainable rating.
    """
    codes = {indicator.code for indicator in indicators}
    score = sum(indicator_catalog.weight(code) for code in codes)
    if codes & SENSITIVE_FORM_CODES and codes & UNTRUSTED_CONTEXT_CODES:
        score += COMBINATION_BONUS
    score = min(score, 100)

    if codes & DECISIVE_CODES or score >= thresholds.high_threshold:
        level = RiskLevel.HIGH
    elif score >= thresholds.suspicious_threshold:
        level = RiskLevel.SUSPICIOUS
    else:
        level = RiskLevel.NO_MAJOR_INDICATORS

    confidence = assess_confidence(quality, threat_intel)
    if level is RiskLevel.NO_MAJOR_INDICATORS and confidence is Confidence.LOW:
        return RiskAssessment(
            score=None, level=RiskLevel.UNKNOWN, confidence=confidence, summary=SUMMARIES[RiskLevel.UNKNOWN]
        )

    summary = SUMMARIES[level].format(reasons=_reasons(indicators, indicator_catalog))
    return RiskAssessment(score=score, level=level, confidence=confidence, summary=summary)
