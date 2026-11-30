"""The egress proxy must block at least every network the application policy blocks."""

import re
from pathlib import Path

from src.core_specs.configuration.config_loader import BACKEND_ROOT, settings

SQUID_CONF = BACKEND_ROOT / "docker" / "egress-proxy" / "squid.conf"


def _squid_blocked_networks(path: Path) -> set[str]:
    return set(re.findall(r"^acl blocked_destinations dst (\S+)$", path.read_text(encoding="utf-8"), re.MULTILINE))


def test_proxy_blocks_every_configured_network() -> None:
    assert set(settings.ssrf_policy.blocked_networks) <= _squid_blocked_networks(SQUID_CONF)


def test_proxy_only_allows_web_ports_and_denies_by_default() -> None:
    text = SQUID_CONF.read_text(encoding="utf-8")
    assert "acl web_ports port 80 443" in text
    assert "http_access deny CONNECT !tls_ports" in text
    assert "access_log none" in text
    assert text.rstrip().splitlines().count("http_access deny all") == 1
    rules = [line for line in text.splitlines() if line.startswith("http_access")]
    assert rules[-1] == "http_access deny all"
    assert rules.index("http_access deny blocked_destinations") < rules.index("http_access allow sandbox_clients")
