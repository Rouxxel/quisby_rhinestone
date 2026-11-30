"""
#############################################################################
### Analysis repository file
###
### @file analysis_repository.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Ephemeral Redis storage for analysis jobs, reports, and screenshots.

Key layout (every key carries a TTL; nothing is durable):
    analysis:{id}:report       JSON ``AnalysisRecord``
    analysis:{id}:screenshot   capped image bytes, expires with the report
    analysis:{id}:lock         worker ownership lock
    url:{canonical_hash}:job   active-job deduplication pointer

Key names are internal and must never appear in API responses.
"""

# Native imports
import re
import uuid

# Third-party imports
from pydantic import ValidationError
from redis.asyncio import Redis

# Other files imports
from src.models.analysis_models import AnalysisRecord

# Random UUIDv4 identifiers: non-sequential and hard to guess
ANALYSIS_ID_PATTERN = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")

# Accepted screenshot formats and their file signatures
SCREENSHOT_SIGNATURES: dict[str, tuple[bytes, ...]] = {
    "image/png": (b"\x89PNG\r\n\x1a\n",),
    "image/jpeg": (b"\xff\xd8\xff",),
    "image/webp": (b"RIFF",),
}


class ScreenshotRejectedError(Exception):
    """Raised when a screenshot exceeds the size cap or has an unexpected format."""


def new_analysis_id() -> str:
    """Generate a random, non-sequential analysis identifier."""
    return str(uuid.uuid4())


def is_valid_analysis_id(value: str) -> bool:
    """Whether ``value`` has the shape of an analysis identifier."""
    return bool(ANALYSIS_ID_PATTERN.match(value))


def _text(raw: bytes | str) -> str:
    return raw.decode() if isinstance(raw, bytes) else raw


def _report_key(analysis_id: str) -> str:
    return f"analysis:{analysis_id}:report"


def _screenshot_key(analysis_id: str) -> str:
    return f"analysis:{analysis_id}:screenshot"


def _lock_key(analysis_id: str) -> str:
    return f"analysis:{analysis_id}:lock"


def _dedup_key(canonical_hash: str) -> str:
    return f"url:{canonical_hash}:job"


"""CLASS-----------------------------------------------------------"""


class AnalysisRepository:
    """TTL-bound persistence of analysis state in Redis."""

    def __init__(self, client: Redis, ttl_seconds: int, screenshot_max_bytes: int, lock_ttl_seconds: int) -> None:
        self._client = client
        self._ttl = ttl_seconds
        self._screenshot_max_bytes = screenshot_max_bytes
        self._lock_ttl = lock_ttl_seconds

    async def create(self, record: AnalysisRecord) -> bool:
        """Store a new record with the configured TTL. Returns False if the ID already exists."""
        stored = await self._client.set(_report_key(record.id), record.model_dump_json(), ex=self._ttl, nx=True)
        return bool(stored)

    async def get(self, analysis_id: str) -> AnalysisRecord | None:
        """Load a record, or ``None`` if missing, expired, or unreadable."""
        raw = await self._client.get(_report_key(analysis_id))
        if raw is None:
            return None
        try:
            return AnalysisRecord.model_validate_json(raw)
        except ValidationError:
            return None

    async def save(self, record: AnalysisRecord) -> bool:
        """Overwrite an existing record, keeping its remaining TTL. Returns False if it expired."""
        stored = await self._client.set(_report_key(record.id), record.model_dump_json(), xx=True, keepttl=True)
        return bool(stored)

    async def delete(self, analysis_id: str) -> None:
        """Remove a record and its artifacts immediately."""
        await self._client.delete(_report_key(analysis_id), _screenshot_key(analysis_id), _lock_key(analysis_id))

    async def remember_active(self, canonical_hash: str, analysis_id: str) -> None:
        """Point the canonical URL hash at its active job for deduplication."""
        await self._client.set(_dedup_key(canonical_hash), analysis_id, ex=self._ttl)

    async def find_active_id(self, canonical_hash: str) -> str | None:
        """Return the job ID remembered for a canonical URL hash, if any."""
        raw = await self._client.get(_dedup_key(canonical_hash))
        return None if raw is None else _text(raw)

    async def forget_active(self, canonical_hash: str, analysis_id: str) -> None:
        """Clear the deduplication pointer if it still refers to ``analysis_id``."""
        if await self.find_active_id(canonical_hash) == analysis_id:
            await self._client.delete(_dedup_key(canonical_hash))

    async def save_screenshot(self, analysis_id: str, data: bytes, content_type: str) -> None:
        """
        Store a screenshot that expires together with its report.

        Raises:
            ScreenshotRejectedError: If the report is gone, the image is too large,
                or its bytes do not match the declared format.
        """
        if len(data) > self._screenshot_max_bytes:
            raise ScreenshotRejectedError("screenshot exceeds the configured size limit")
        signatures = SCREENSHOT_SIGNATURES.get(content_type)
        if signatures is None or not data.startswith(signatures):
            raise ScreenshotRejectedError("screenshot format is not allowed")
        if content_type == "image/webp" and data[8:12] != b"WEBP":
            raise ScreenshotRejectedError("screenshot format is not allowed")
        remaining_ms = await self._client.pttl(_report_key(analysis_id))
        if remaining_ms <= 0:
            raise ScreenshotRejectedError("analysis report no longer exists")
        await self._client.set(_screenshot_key(analysis_id), data, px=remaining_ms)

    async def get_screenshot(self, analysis_id: str) -> bytes | None:
        """Return screenshot bytes, or ``None`` if missing or expired."""
        raw = await self._client.get(_screenshot_key(analysis_id))
        return None if raw is None else raw if isinstance(raw, bytes) else raw.encode()

    async def acquire_lock(self, analysis_id: str, owner: str) -> bool:
        """Claim exclusive processing of a job for ``lock_ttl_seconds``."""
        return bool(await self._client.set(_lock_key(analysis_id), owner, ex=self._lock_ttl, nx=True))

    async def refresh_lock(self, analysis_id: str, owner: str) -> bool:
        """Extend the lock while processing continues (heartbeat)."""
        current = await self._client.get(_lock_key(analysis_id))
        if current is None or _text(current) != owner:
            return False
        return bool(await self._client.expire(_lock_key(analysis_id), self._lock_ttl))

    async def is_locked(self, analysis_id: str) -> bool:
        """Whether some worker currently holds the job lock."""
        return bool(await self._client.exists(_lock_key(analysis_id)))

    async def release_lock(self, analysis_id: str, owner: str) -> None:
        """Release the lock if it is still held by ``owner``."""
        current = await self._client.get(_lock_key(analysis_id))
        if current is not None and _text(current) == owner:
            await self._client.delete(_lock_key(analysis_id))
