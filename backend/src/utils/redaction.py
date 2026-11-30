"""
#############################################################################
### Redaction utilities file
###
### @file redaction.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Helpers for logging URLs without leaking paths, query strings, or tokens.
Logs may contain at most the scheme and host plus the canonical hash.
"""

# Native imports
from urllib.parse import urlsplit


def redact_url(url: str) -> str:
    """
    Reduce a URL to ``scheme://host`` for logging.

    Parameters:
        url (str): Any URL, possibly containing sensitive path or query data.

    Returns:
        str: The scheme and host only, or ``"<unparseable-url>"``.
    """
    try:
        parts = urlsplit(url)
        host = parts.hostname
    except ValueError:
        return "<unparseable-url>"
    if not parts.scheme or not host:
        return "<unparseable-url>"
    return f"{parts.scheme}://{host}"
