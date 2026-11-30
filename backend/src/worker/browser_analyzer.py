"""
#############################################################################
### Browser analyzer file
###
### @file browser_analyzer.py
### @author Sebastian Russo
### @date 2025
#############################################################################

Loads one untrusted URL in a disposable headless Chromium and extracts
passive evidence.

Isolation and policy per job:
    * A brand-new browser process with a temporary profile, downloads
      directory, and HOME/TMPDIR, all deleted afterwards.
    * Every network request, including every redirect hop, is paused through
      the DevTools ``Fetch`` domain and checked against the destination
      policy before it may proceed. (Playwright's ``route()`` does not see
      redirect hops, so it is deliberately not used.)
    * Site isolation is disabled so iframes share the intercepted target;
      popups are closed immediately; service workers are blocked; downloads
      are refused; permission prompts are denied and recorded.
    * Navigation time, redirect count, and total response bytes are capped.

An egress proxy must enforce the same destination policy independently at
the network layer (see ``docker-compose.yml``).
"""

# Native imports
import asyncio
import contextlib
import re
import tempfile
import time
from collections.abc import Sequence
from datetime import UTC, datetime
from pathlib import PurePosixPath
from typing import Any
from urllib.parse import urlsplit

# Third-party imports
from playwright.async_api import (
    Browser,
    BrowserContext,
    CDPSession,
    Download,
    FloatRect,
    Page,
    Playwright,
    ProxySettings,
    Request,
    async_playwright,
)
from playwright.async_api import Error as PlaywrightError
from playwright.async_api import Response as PlaywrightResponse
from playwright.async_api import TimeoutError as PlaywrightTimeoutError

# Other files imports
from src.core_specs.configuration.config_loader import AppSettings
from src.models.analysis_models import RedirectHop, TlsSummary
from src.security.url_policy import IPAddress, Resolver, UrlPolicyError, check_destination, normalize_url
from src.worker.evidence import (
    BrowserEvidence,
    NavigationBlockedError,
    NavigationError,
    NavigationTimeoutError,
    NavigationUnresolvableError,
)
from src.worker.indicators import site_of

# Sub-resource URLs can be long (tracking parameters); anything beyond this is refused
MAX_SUBRESOURCE_URL_LENGTH = 16384

# Header the egress proxy (Squid) adds to the error pages it generates
PROXY_ERROR_HEADER = "x-squid-error"

# Fixed browser hardening flags
CHROMIUM_ARGS = [
    "--disable-site-isolation-trials",
    "--disable-features=IsolateOrigins,site-per-process",
    "--disable-dev-shm-usage",
    "--disable-background-networking",
    "--disable-component-update",
    "--disable-client-side-phishing-detection",
    "--disable-default-apps",
    "--disable-domain-reliability",
    "--disable-extensions",
    "--disable-sync",
    "--disable-breakpad",
    "--no-first-run",
    "--no-default-browser-check",
    "--mute-audio",
]

# Records permission-sensitive API calls made by the page (best effort; the page is hostile)
SIGNALS_INIT_SCRIPT = """
(() => {
  const seen = new Set();
  const record = (name) => { try { seen.add(name); } catch (e) {} };
  Object.defineProperty(window, '__qrSignals', { value: () => Array.from(seen), enumerable: false });
  const wrap = (owner, method, name) => {
    try {
      const original = owner[method];
      if (typeof original !== 'function') return;
      owner[method] = function (...args) { record(typeof name === 'function' ? name(args) : name);
        return original.apply(this, args); };
    } catch (e) {}
  };
  try { wrap(Notification, 'requestPermission', 'notifications'); } catch (e) {}
  if (navigator.geolocation) {
    wrap(navigator.geolocation, 'getCurrentPosition', 'geolocation');
    wrap(navigator.geolocation, 'watchPosition', 'geolocation');
  }
  if (navigator.mediaDevices) {
    wrap(navigator.mediaDevices, 'getUserMedia', (args) => {
      const c = args[0] || {}; return c.video ? 'camera' : (c.audio ? 'microphone' : 'media'); });
    wrap(navigator.mediaDevices, 'getDisplayMedia', 'screen_capture');
  }
  if (navigator.clipboard) {
    wrap(navigator.clipboard, 'readText', 'clipboard_read');
    wrap(navigator.clipboard, 'read', 'clipboard_read');
    wrap(navigator.clipboard, 'writeText', 'clipboard_write');
    wrap(navigator.clipboard, 'write', 'clipboard_write');
  }
})();
"""

# Collects passive DOM signals after the page settled
DOM_SIGNALS_SCRIPT = """
() => {
  const all = (selector) => Array.from(document.querySelectorAll(selector));
  const describe = (el) => [el.name, el.id, el.getAttribute('autocomplete'), el.getAttribute('placeholder'),
    el.getAttribute('aria-label')].filter(Boolean).join(' ').toLowerCase();
  const inputs = all('input, select');
  const iframes = all('iframe');
  const hiddenIframes = iframes.filter((frame) => {
    const rect = frame.getBoundingClientRect();
    const style = getComputedStyle(frame);
    return rect.width < 2 || rect.height < 2 || style.visibility === 'hidden' || style.display === 'none'
      || Number(style.opacity) === 0;
  }).length;
  return {
    title: document.title || '',
    text: document.body ? document.body.innerText.slice(0, 20000) : '',
    password: inputs.some((el) => el.type === 'password'),
    payment: inputs.some((el) => /cc-|card|cvv|cvc|expir|iban|security code/.test(describe(el))),
    otp: inputs.some((el) => /one-time-code|otp|2fa|verification|passcode|auth code/.test(describe(el))),
    formActions: all('form').map((form) => form.action || '').slice(0, 50),
    hiddenIframes,
  };
}
"""

_CONTROL_CHARACTERS = re.compile(r"[\x00-\x08\x0b-\x1f\x7f]")
_WHITESPACE = re.compile(r"\s+")


def clean_text(value: str | None, limit: int) -> str | None:
    """Strip control characters, collapse whitespace, and truncate."""
    if not value:
        return None
    text = _WHITESPACE.sub(" ", _CONTROL_CHARACTERS.sub("", value)).strip()
    if not text:
        return None
    return text if len(text) <= limit else text[: max(limit - 1, 0)].rstrip() + "…"


def file_type_of(filename: str) -> str:
    """Return a lowercase extension such as ``.apk`` (never the full file name)."""
    suffix = PurePosixPath(filename).suffix.lower()
    return suffix if re.fullmatch(r"\.[a-z0-9]{1,10}", suffix) else "unknown"


class _JobState:
    """Mutable per-job bookkeeping shared by event handlers."""

    def __init__(self) -> None:
        self.main_frame_id: str | None = None
        self.main_document_blocked = False
        self.blocked_requests = 0
        self.redirect_hops = 0
        self.redirect_limit_reached = False
        self.response_bytes = 0
        self.byte_limit_reached = False
        self.download_attempts = 0
        self.download_file_types: list[str] = []
        self.popup_attempts = 0
        self.dialogs = 0
        self.main_navigations: list[str] = []
        self.dns_cache: dict[str, list[IPAddress] | UrlPolicyError] = {}
        self.tasks: set[asyncio.Task[None]] = set()

    def spawn(self, coroutine: Any) -> None:
        task = asyncio.ensure_future(coroutine)
        self.tasks.add(task)
        task.add_done_callback(self.tasks.discard)


"""CLASS-----------------------------------------------------------"""


class PlaywrightBrowserAnalyzer:
    """Analyze a URL inside a disposable Chromium instance."""

    def __init__(
        self,
        settings: AppSettings,
        resolver: Resolver | None,
        extra_browser_args: Sequence[str] = (),
    ) -> None:
        """
        Parameters:
            settings (AppSettings): Validated configuration.
            resolver (Resolver | None): DNS resolver used for per-request destination
                checks. ``None`` skips worker-side DNS checks; only valid when an egress
                proxy resolves and enforces destinations at the network layer.
            extra_browser_args (Sequence[str]): Additional Chromium flags (tests).
        """
        if resolver is None and settings.worker.egress_proxy_url is None:
            raise ValueError("worker-side DNS checks may only be disabled when an egress proxy is configured")
        self._settings = settings
        self._resolver = resolver
        self._extra_args = list(extra_browser_args)

    async def analyze(self, url: str) -> BrowserEvidence:
        """
        Load ``url`` and collect evidence.

        Raises:
            NavigationError: When the main document is blocked, times out, or
                cannot be loaded at all.
        """
        with tempfile.TemporaryDirectory(prefix="qr-job-") as workspace:
            async with async_playwright() as playwright:
                browser = await self._launch(playwright, workspace)
                try:
                    try:
                        return await self._analyze_with(browser, url, ignore_https_errors=False)
                    except _CertificateError:
                        evidence = await self._analyze_with(browser, url, ignore_https_errors=True)
                        evidence.tls = TlsSummary(valid=False, issuer=None, subject=None, expires_at=None)
                        return evidence
                finally:
                    with contextlib.suppress(Exception):
                        await browser.close()

    async def _launch(self, playwright: Playwright, workspace: str) -> Browser:
        worker = self._settings.worker
        proxy: ProxySettings | None = {"server": worker.egress_proxy_url} if worker.egress_proxy_url else None
        return await playwright.chromium.launch(
            headless=True,
            chromium_sandbox=worker.chromium_sandbox,
            downloads_path=workspace,
            proxy=proxy,
            args=CHROMIUM_ARGS + self._extra_args,
            env={"HOME": workspace, "TMPDIR": workspace, "XDG_CONFIG_HOME": workspace, "XDG_CACHE_HOME": workspace},
        )

    async def _new_context(self, browser: Browser, ignore_https_errors: bool) -> BrowserContext:
        worker = self._settings.worker
        return await browser.new_context(
            viewport={"width": worker.viewport_width, "height": worker.viewport_height},
            screen={"width": worker.viewport_width, "height": worker.viewport_height},
            user_agent=worker.user_agent,
            locale=worker.locale,
            is_mobile=True,
            has_touch=True,
            device_scale_factor=1,
            accept_downloads=False,
            service_workers="block",
            permissions=[],
            ignore_https_errors=ignore_https_errors,
            java_script_enabled=True,
        )

    async def _analyze_with(self, browser: Browser, url: str, ignore_https_errors: bool) -> BrowserEvidence:
        analysis = self._settings.analysis
        state = _JobState()
        context = await self._new_context(browser, ignore_https_errors)
        try:
            await context.add_init_script(SIGNALS_INIT_SCRIPT)
            page = await context.new_page()
            # Registered after the main page exists: every later page is a popup opened by the target
            context.on("page", lambda popup: self._on_popup(popup, state))
            cdp = await context.new_cdp_session(page)
            await self._enable_interception(cdp, state)
            page.on("download", lambda download: self._on_download(download, state))
            page.on("dialog", lambda dialog: self._on_dialog(dialog, state))
            page.on("framenavigated", lambda frame: self._on_frame_navigated(page, frame, state))
            page.on("response", lambda response: self._on_response(page, response, state))

            deadline = time.monotonic() + analysis.navigation_timeout_seconds
            response = await self._navigate(page, url, state, analysis.navigation_timeout_seconds)
            if state.main_document_blocked:
                raise NavigationBlockedError()
            remaining = max(deadline - time.monotonic(), 0.5)
            with contextlib.suppress(PlaywrightTimeoutError, PlaywrightError):
                await page.wait_for_load_state("load", timeout=remaining * 1000)
            await asyncio.sleep(self._settings.worker.settle_time_seconds)

            evidence = await self._collect(page, response, state, ignore_https_errors)
            await self._capture_screenshot(page, evidence)
            return evidence
        finally:
            for task in list(state.tasks):
                task.cancel()
            with contextlib.suppress(Exception):
                await context.close()

    """INTERCEPTION-----------------------------------------------------------"""

    async def _enable_interception(self, cdp: CDPSession, state: _JobState) -> None:
        tree = await cdp.send("Page.getFrameTree")
        state.main_frame_id = tree["frameTree"]["frame"]["id"]
        cdp.on("Fetch.requestPaused", lambda event: state.spawn(self._on_request_paused(cdp, event, state)))
        cdp.on("Network.loadingFinished", lambda event: self._on_loading_finished(event, state))
        await cdp.send("Network.enable")
        await cdp.send("Fetch.enable", {"patterns": [{"urlPattern": "*", "requestStage": "Request"}]})

    def _on_loading_finished(self, event: dict[str, Any], state: _JobState) -> None:
        state.response_bytes += int(event.get("encodedDataLength", 0) or 0)
        if state.response_bytes > self._settings.analysis.max_response_bytes:
            state.byte_limit_reached = True

    async def _on_request_paused(self, cdp: CDPSession, event: dict[str, Any], state: _JobState) -> None:
        request_id = event["requestId"]
        url = str(event.get("request", {}).get("url", ""))
        is_main_document = event.get("resourceType") == "Document" and event.get("frameId") == state.main_frame_id
        reason: str | None = None

        if is_main_document and event.get("redirectedRequestId"):
            state.redirect_hops += 1
            if state.redirect_hops > self._settings.analysis.max_redirects:
                state.redirect_limit_reached = True
                reason = "BlockedByClient"
        if reason is None and state.byte_limit_reached and not is_main_document:
            reason = "BlockedByClient"
        if reason is None and not await self._is_allowed(url, state):
            state.blocked_requests += 1
            if is_main_document:
                state.main_document_blocked = True
            reason = "BlockedByClient"

        with contextlib.suppress(PlaywrightError):
            if reason is None:
                await cdp.send("Fetch.continueRequest", {"requestId": request_id})
            else:
                await cdp.send("Fetch.failRequest", {"requestId": request_id, "errorReason": reason})

    async def _is_allowed(self, url: str, state: _JobState) -> bool:
        if url.startswith(("data:", "blob:", "about:")):
            return True
        policy = self._settings.ssrf_policy
        try:
            target = normalize_url(url, policy, MAX_SUBRESOURCE_URL_LENGTH)
        except UrlPolicyError:
            return False
        if self._resolver is None or target.ip_literal is not None:
            return True
        cached = state.dns_cache.get(target.host)
        if cached is None:
            try:
                cached = await check_destination(
                    target, policy, self._resolver, self._settings.analysis.dns_timeout_seconds
                )
            except UrlPolicyError as exc:
                cached = exc
            state.dns_cache[target.host] = cached
        return not isinstance(cached, UrlPolicyError)

    """PAGE EVENTS-----------------------------------------------------------"""

    def _on_popup(self, popup: Page, state: _JobState) -> None:
        state.popup_attempts += 1
        state.spawn(popup.close())

    def _on_download(self, download: Download, state: _JobState) -> None:
        state.download_attempts += 1
        state.download_file_types.append(file_type_of(download.suggested_filename))
        state.spawn(download.cancel())

    def _on_dialog(self, dialog: Any, state: _JobState) -> None:
        state.dialogs += 1
        state.spawn(dialog.dismiss())

    def _on_response(self, page: Page, response: PlaywrightResponse, state: _JobState) -> None:
        """Count requests the egress proxy refused; a refused main document blocks the analysis."""
        proxy_error = response.headers.get(PROXY_ERROR_HEADER, "")
        if not proxy_error.startswith("ERR_ACCESS_DENIED"):
            return
        state.blocked_requests += 1
        if response.request.is_navigation_request() and response.frame == page.main_frame:
            state.main_document_blocked = True

    def _on_frame_navigated(self, page: Page, frame: Any, state: _JobState) -> None:
        if frame == page.main_frame:
            state.main_navigations.append(frame.url)

    """NAVIGATION-----------------------------------------------------------"""

    async def _navigate(
        self, page: Page, url: str, state: _JobState, timeout_seconds: float
    ) -> PlaywrightResponse | None:
        try:
            return await page.goto(url, wait_until="domcontentloaded", timeout=timeout_seconds * 1000)
        except PlaywrightTimeoutError as exc:
            raise NavigationTimeoutError() from exc
        except PlaywrightError as exc:
            message = str(exc)
            if state.main_document_blocked or state.redirect_limit_reached:
                if state.redirect_limit_reached and not state.main_document_blocked:
                    raise NavigationError("The link redirects too many times to be analyzed.") from exc
                raise NavigationBlockedError() from exc
            if "ERR_CERT_" in message or "ERR_SSL_" in message:
                raise _CertificateError() from exc
            if "ERR_NAME_NOT_RESOLVED" in message:
                raise NavigationUnresolvableError() from exc
            if "ERR_TUNNEL_CONNECTION_FAILED" in message:
                raise NavigationBlockedError(
                    "The destination could not be reached through the sandbox network policy."
                ) from exc
            if "ERR_ABORTED" in message and state.download_attempts:
                return None
            raise NavigationError() from exc

    """EVIDENCE-----------------------------------------------------------"""

    async def _collect(
        self, page: Page, response: PlaywrightResponse | None, state: _JobState, ignore_https_errors: bool
    ) -> BrowserEvidence:
        worker = self._settings.worker
        evidence = BrowserEvidence(
            blocked_requests=state.blocked_requests,
            download_attempts=state.download_attempts,
            download_file_types=sorted(set(state.download_file_types)),
            popup_attempts=state.popup_attempts,
            dialogs=state.dialogs,
            response_bytes=state.response_bytes,
            byte_limit_reached=state.byte_limit_reached,
            redirect_limit_reached=state.redirect_limit_reached,
        )

        if response is not None:
            evidence.redirects = await self._redirect_chain(response)
            evidence.final_status = response.status
            if not ignore_https_errors:
                evidence.tls = await self._tls_summary(response)

        final_url = page.url if page.url.startswith(("http://", "https://")) else (response.url if response else None)
        navigated_after_load = [u for u in state.main_navigations if u != (response.url if response else None)]
        client_hops = [u for u in dict.fromkeys(navigated_after_load) if u.startswith(("http://", "https://"))]
        if response is not None and client_hops:
            evidence.client_side_redirects = len(client_hops)
            next_sequence = len(evidence.redirects)
            evidence.redirects += [
                RedirectHop(sequence=next_sequence + index, url=hop, status_code=None)
                for index, hop in enumerate(client_hops)
            ]
        evidence.final_url = final_url

        try:
            signals = await page.evaluate(DOM_SIGNALS_SCRIPT)
            permissions = await page.evaluate("() => (window.__qrSignals ? window.__qrSignals() : [])")
        except PlaywrightError:
            signals, permissions = {}, []
        evidence.title = clean_text(str(signals.get("title", "")), worker.max_title_chars)
        evidence.visible_text = clean_text(str(signals.get("text", "")), worker.max_visible_text_chars)
        evidence.requests_credentials = bool(signals.get("password"))
        evidence.requests_payment_information = bool(signals.get("payment"))
        evidence.requests_one_time_code = bool(signals.get("otp"))
        evidence.hidden_iframes = int(signals.get("hiddenIframes", 0) or 0)
        evidence.requested_permissions = sorted(
            {str(p) for p in permissions if isinstance(p, str) and re.fullmatch(r"[a-z_]{3,30}", p)}
        )

        final_site = site_of((urlsplit(final_url or "").hostname or "").lower())
        for action in signals.get("formActions", []) or []:
            action_host = (urlsplit(str(action)).hostname or "").lower()
            if action_host and final_site and site_of(action_host) != final_site:
                evidence.cross_origin_form_action = True
                break
        return evidence

    @staticmethod
    async def _redirect_chain(response: PlaywrightResponse) -> list[RedirectHop]:
        chain: list[Request] = []
        request: Request | None = response.request
        while request is not None:
            chain.append(request)
            request = request.redirected_from
        chain.reverse()
        hops = []
        for sequence, hop in enumerate(chain):
            status = None
            with contextlib.suppress(PlaywrightError):
                hop_response = await hop.response()
                status = hop_response.status if hop_response else None
            hops.append(RedirectHop(sequence=sequence, url=hop.url, status_code=status))
        return hops

    @staticmethod
    async def _tls_summary(response: PlaywrightResponse) -> TlsSummary | None:
        if not response.url.startswith("https://"):
            return None
        try:
            details = await response.security_details()
        except PlaywrightError:
            details = None
        if not details:
            return TlsSummary(valid=True)
        expires = details.get("validTo")
        return TlsSummary(
            valid=True,
            issuer=clean_text(details.get("issuer"), 200),
            subject=clean_text(details.get("subjectName"), 200),
            expires_at=datetime.fromtimestamp(expires, UTC).replace(microsecond=0) if expires else None,
        )

    async def _capture_screenshot(self, page: Page, evidence: BrowserEvidence) -> None:
        analysis = self._settings.analysis
        quality = self._settings.worker.screenshot_jpeg_quality
        width = min(self._settings.worker.viewport_width, analysis.screenshot_max_width)
        height = min(self._settings.worker.viewport_height, analysis.screenshot_max_height)
        clip: FloatRect = {"x": 0, "y": 0, "width": width, "height": height}
        while quality >= 20:
            try:
                data = await page.screenshot(
                    type="jpeg", quality=quality, clip=clip, timeout=5000, animations="disabled", caret="hide"
                )
            except PlaywrightError:
                return
            if len(data) <= analysis.screenshot_max_bytes:
                evidence.screenshot = data
                evidence.screenshot_content_type = "image/jpeg"
                return
            quality -= 20


class _CertificateError(NavigationError):
    """Internal signal: retry with certificate errors ignored to still capture evidence."""
