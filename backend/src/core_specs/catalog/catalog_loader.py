"""
#############################################################################
### Indicator catalog loader file
###
### @file catalog_loader.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Loads ``indicator_catalog.json``: the single source of wording, category,
severity, confidence, and scoring weight for every indicator. The mobile app
bundles the same file so explanations match the backend exactly.
"""

# Native imports
import string
from pathlib import Path

# Third-party imports
from pydantic import BaseModel, ConfigDict, Field

# Other files imports
from src.models.analysis_models import Confidence, Indicator, IndicatorCategory, Severity

CATALOG_FILE_PATH = Path(__file__).resolve().parent / "indicator_catalog.json"


class CatalogEntry(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)

    category: IndicatorCategory
    severity: Severity
    confidence: Confidence
    weight: int = Field(ge=0, le=100)
    title: str = Field(min_length=1, max_length=60)
    message: str = Field(min_length=1)
    explanation: str = Field(min_length=1)

    @property
    def placeholders(self) -> set[str]:
        """Names of the ``{placeholders}`` used by ``message``."""
        return {name for _, name, _, _ in string.Formatter().parse(self.message) if name}


class IndicatorCatalog(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)

    version: int = Field(ge=1)
    indicators: dict[str, CatalogEntry]

    def build(self, code: str, **values: object) -> Indicator:
        """
        Create an indicator from its catalog entry.

        Raises:
            KeyError: If ``code`` or a required placeholder value is missing.
        """
        entry = self.indicators[code]
        missing = entry.placeholders - values.keys()
        if missing:
            raise KeyError(f"missing values for indicator '{code}': {sorted(missing)}")
        return Indicator(
            code=code,
            category=entry.category,
            severity=entry.severity,
            confidence=entry.confidence,
            message=entry.message.format(**values),
        )

    def weight(self, code: str) -> int:
        """Scoring weight of an indicator (0 for unknown codes)."""
        entry = self.indicators.get(code)
        return entry.weight if entry else 0


def load_catalog(path: Path = CATALOG_FILE_PATH) -> IndicatorCatalog:
    """Read and validate the indicator catalog."""
    return IndicatorCatalog.model_validate_json(path.read_text(encoding="utf-8"))


# Validated catalog shared by indicator derivation and risk scoring
catalog = load_catalog()
