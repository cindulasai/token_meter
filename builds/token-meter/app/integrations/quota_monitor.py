#!/usr/bin/env python3
"""Authenticated quota reads only. Never infers quotas from session history."""
import argparse
import datetime
import email.utils
import hashlib
import json
import math
import os
from pathlib import Path
import selectors
import shutil
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request


class QuotaError(Exception):
    def __init__(self, kind, message, retry_after=None):
        super().__init__(message)
        self.kind, self.retry_after = kind, retry_after


def numeric(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value >= 0


def fingerprint(value):
    return hashlib.sha256(value.encode()).hexdigest()[:24]


def mask_account(value):
    value = "".join(c for c in str(value) if c.isprintable())[:200]
    if "@" in value:
        name, domain = value.rsplit("@", 1)
        return name[:1] + "…@" + domain
    return value[:1] + "…" if value else "Signed-in account"


def reset_time(value):
    if value is None:
        return None
    if numeric(value):
        return float(value)
    if isinstance(value, str):
        try:
            parsed = datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
            if parsed.tzinfo is not None:
                return parsed.timestamp()
        except (ValueError, OverflowError):
            pass
    raise QuotaError("invalid_response", "Provider returned an invalid reset time")


def window(minutes, used, reset, precise=None):
    if not numeric(used):
        raise QuotaError("invalid_response", "Provider returned an invalid usage percentage")
    result = {"minutes": minutes, "used_percent": used, "resets_at": reset_time(reset)}
    if numeric(precise):
        result["precise_percent"] = precise
    return result


def codex_windows(data):
    by_id = data.get("rateLimitsByLimitId") or {}
    rates = by_id.get("codex") or data.get("rateLimits")
    if not isinstance(rates, dict) or rates.get("limitId") not in (None, "codex"):
        raise QuotaError("unsupported", "No Codex subscription quota was supplied for this account")
    result = []
    for name in ["primary", "secondary"]:
        q = rates.get(name)
        if q is None:
            continue
        if not isinstance(q, dict):
            raise QuotaError("invalid_response", "Invalid Codex quota window")
        minutes = q.get("windowDurationMins")
        if minutes in (300, 10080) and not isinstance(minutes, bool):
            result.append(window(minutes, q.get("usedPercent"), q.get("resetsAt")))
    return sorted(result, key=lambda x: x["minutes"])


def claude_windows(data):
    if not isinstance(data, dict):
        raise QuotaError("invalid_response", "Invalid Claude usage response")
    result = []
    for name, minutes in [("five_hour", 300), ("seven_day", 10080)]:
        q = data.get(name)
        if q is None:
            continue
        if not isinstance(q, dict):
            raise QuotaError("invalid_response", "Invalid Claude quota window")
        result.append(window(minutes, q.get("utilization"), q.get("resets_at"), q.get("utilization_precise")))
    return result


def retry_delay(failures, retry_after, now=None):
    now = time.time() if now is None else now
    delay = min(300, 5 * 2 ** min(failures, 6))
    if retry_after:
        try:
            delay = max(delay, float(retry_after))
        except (ValueError, TypeError):
            try:
                delay = max(delay, email.utils.parsedate_to_datetime(retry_after).timestamp() - now)
            except (ValueError, TypeError, OverflowError):
                pass
    return max(5, delay)


def poll_interval(provider, requested=None):
    minimum = 15 if provider == "claude" else 5
    return max(minimum, requested or minimum)


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def raise_rpc_error(error):
    data = error.get("data") if isinstance(error.get("data"), dict) else {}
    message = str(error.get("message", "")).lower()
    status = data.get("httpStatusCode") or data.get("status") or error.get("code")
    explicit_retry = next((data[k] for k in ["retry_after_seconds", "retryAfterSeconds", "retryAfter", "retry_after"] if data.get(k) is not None), None)
    if status == 429 or explicit_retry is not None or any(term in message for term in ["429", "rate limit", "ratelimit", "too many requests", "toomanyrequests"]):
        retry = explicit_retry if explicit_retry is not None else 60
        raise QuotaError("rate_limited", "Codex is rate-limiting account checks; respecting its retry time", retry)
    raise QuotaError("provider", "Codex account quota request failed; check your CLI sign-in")


class CodexRPC:
    def __init__(self, executable=None):
        candidates = [executable, shutil.which("codex"), "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex", "/Applications/Codex.app/Contents/Resources/codex", "/opt/homebrew/bin/codex", str(Path.home() / ".local/bin/codex")]
        candidates += [str(p) for p in sorted((Path.home() / ".nvm/versions/node").glob("*/bin/codex"), reverse=True)]
        self.executable = next((p for p in candidates if p and os.access(p, os.X_OK)), None)
        self.process = None
        self.selector = None
        self.buffer = b""
        self.serial = 0

    def close(self):
        if self.selector:
            self.selector.close()
        if self.process:
            self.process.terminate()
            try:
                self.process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.process.kill(); self.process.wait()
        self.process = self.selector = None

    def start(self):
        if self.process and self.process.poll() is None:
            return
        self.close()
        if not self.executable:
            raise QuotaError("setup", "Codex CLI not found. Install Codex or choose its executable.")
        self.process = subprocess.Popen([self.executable, "app-server"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, cwd=str(Path.home()))
        self.selector = selectors.DefaultSelector()
        self.selector.register(self.process.stdout, selectors.EVENT_READ)
        self.buffer = b""
        self.call("initialize", {"clientInfo": {"name": "token_meter", "version": "2.0.0"}, "capabilities": {"experimentalApi": True}})
        self.send({"method": "initialized", "params": {}})

    def send(self, value):
        self.process.stdin.write(json.dumps(value).encode() + b"\n")
        self.process.stdin.flush()

    def call(self, method, params):
        self.serial += 1
        serial = self.serial
        self.send({"id": serial, "method": method, "params": params})
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            while b"\n" in self.buffer:
                line, self.buffer = self.buffer.split(b"\n", 1)
                try:
                    data = json.loads(line)
                except (ValueError, TypeError):
                    continue
                if data.get("id") == serial:
                    if "error" in data:
                        # Never forward an upstream error body containing local auth/session data.
                        raise_rpc_error(data["error"])
                    return data.get("result") or {}
            if not self.selector.select(timeout=0.5):
                continue
            block = os.read(self.process.stdout.fileno(), 65536)
            if not block:
                raise QuotaError("connection", "Codex account service disconnected")
            self.buffer += block
            if len(self.buffer) > 2 * 1024 * 1024:
                raise QuotaError("invalid_response", "Codex response exceeded its safety bound")
        raise QuotaError("timeout", "Codex account service did not respond in time")

    def local_account_id(self):
        try:
            home = Path(os.environ.get("CODEX_HOME", str(Path.home() / ".codex")))
            path = home / "auth.json"
            if path.stat().st_size > 1024 * 1024:
                return None
            value = (json.loads(path.read_text()).get("tokens") or {}).get("account_id")
            return value if isinstance(value, str) and value else None
        except (OSError, ValueError, TypeError):
            return None

    def fetch(self):
        try:
            self.start()
            selected_before = self.local_account_id()
            before_result = self.call("account/read", {"refreshToken": False})
            before = before_result.get("account") or {}
            if before.get("type") != "chatgpt":
                raise QuotaError("authentication", "Sign in to Codex with ChatGPT to read subscription limits")
            payload = self.call("account/rateLimits/read", {})
            after_result = self.call("account/read", {"refreshToken": False})
            after = after_result.get("account") or {}
            selected_after = self.local_account_id()
            if any(before.get(k) != after.get(k) for k in ["email", "type", "workspaceName"]) or before_result.get("userId") != after_result.get("userId"):
                raise QuotaError("account_changed", "Codex account changed during the request; retrying")
            identity = payload.get("accountId")
            if not isinstance(identity, str) or not identity:
                raise QuotaError("identity", "Codex did not identify the account for this quota response")
            if selected_before is not None or selected_after is not None:
                if not (selected_before == selected_after == identity):
                    raise QuotaError("account_changed", "Codex quota account differs from the selected login; retrying")
            else:
                # Keychain/managed-auth setups may not expose the selected ID in auth.json.
                # Bracket the read with a second identified quota response instead of trusting email alone.
                confirmed = self.call("account/rateLimits/read", {})
                if confirmed.get("accountId") != identity:
                    raise QuotaError("account_changed", "Codex workspace changed during quota verification; retrying")
                payload = confirmed
            return {"account_key": fingerprint(identity), "account_label": mask_account(after.get("email", "")), "source": "codex_rpc", "quotas": codex_windows(payload)}
        except (OSError, BrokenPipeError):
            self.close()
            raise QuotaError("connection", "Cannot connect to the local Codex account service")
        except QuotaError:
            self.close()
            raise


class ClaudeAPI:
    def __init__(self):
        self.opener = urllib.request.build_opener(NoRedirect())
        self.profile = None
        self.credential_key = None
        self.profile_time = 0

    def credential(self):
        # The existing CLI owns token refresh. Never write or refresh its shared credential.
        custom = os.environ.get("CLAUDE_CONFIG_DIR")
        if custom and Path(custom).expanduser().resolve() != (Path.home() / ".claude").resolve():
            raise QuotaError("setup", "A custom Claude profile is selected; refusing to read the default account's quota")
        try:
            p = subprocess.run(["/usr/bin/security", "find-generic-password", "-s", "Claude Code-credentials", "-w"], capture_output=True, timeout=4)
            if p.returncode != 0:
                raise ValueError()
            oauth = json.loads(p.stdout).get("claudeAiOauth") or {}
            token = oauth.get("accessToken")
            expiry = oauth.get("expiresAt")
            if not isinstance(token, str) or not token or (numeric(expiry) and expiry / 1000 <= time.time()):
                raise ValueError()
            return token
        except (subprocess.TimeoutExpired, OSError, ValueError, TypeError):
            raise QuotaError("authentication", "Claude Code credential unavailable or expired. Sign in to Claude Code again.")

    def request(self, path, token):
        # Fixed first-party origin; redirects are refused so bearer credentials never follow another host.
        request = urllib.request.Request("https://api.anthropic.com" + path, headers={"Authorization": "Bearer " + token, "anthropic-beta": "oauth-2025-04-20", "Accept": "application/json", "Cache-Control": "no-cache", "User-Agent": "TokenMeter/2.0 (local usage monitor)"})
        try:
            with self.opener.open(request, timeout=10) as response:
                data = response.read(1024 * 1024 + 1)
                if len(data) > 1024 * 1024:
                    raise QuotaError("invalid_response", "Claude usage response exceeded its safety bound")
                return json.loads(data)
        except urllib.error.HTTPError as error:
            if error.code in (401, 403):
                raise QuotaError("authentication", "Claude account usage access was rejected. Check Claude Code sign-in and account permissions.")
            if error.code == 429:
                raise QuotaError("rate_limited", "Claude is rate-limiting account checks; respecting its retry time", error.headers.get("Retry-After"))
            raise QuotaError("provider", "Claude usage service returned HTTP " + str(error.code))
        except (urllib.error.URLError, TimeoutError, OSError):
            raise QuotaError("network", "Claude account usage cannot be reached; check network connectivity")
        except (ValueError, TypeError):
            raise QuotaError("invalid_response", "Claude usage service returned an invalid response")

    def fetch(self):
        token = self.credential()
        key = fingerprint(token)
        if key != self.credential_key or time.monotonic() - self.profile_time > 300:
            profile = self.request("/api/oauth/profile", token)
            account = profile.get("account") or {}
            identity = account.get("uuid")
            if not isinstance(identity, str) or not identity:
                raise QuotaError("identity", "Claude did not identify the account for this usage credential")
            organization = (profile.get("organization") or {}).get("uuid") or ""
            self.profile = {"account_key": fingerprint(identity + ":" + str(organization)), "account_label": mask_account(account.get("email_address") or account.get("email") or "")}
            self.credential_key = key
            self.profile_time = time.monotonic()
        payload = self.request("/api/oauth/usage", token)
        if fingerprint(self.credential()) != key:
            raise QuotaError("account_changed", "Claude credential changed during the request; retrying")
        return dict(self.profile, source="claude_api", quotas=claude_windows(payload))

    def close(self):
        pass


def emit(value):
    print(json.dumps(value, allow_nan=False), flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--provider", choices=["codex", "claude"], required=True)
    parser.add_argument("--once", action="store_true")
    parser.add_argument("--interval", type=float)
    parser.add_argument("--codex-path")
    parser.add_argument("--parent-pid", type=int)
    args = parser.parse_args()
    client = CodexRPC(args.codex_path) if args.provider == "codex" else ClaudeAPI()
    failures = 0
    effective_interval = poll_interval(args.provider, args.interval)
    healthy_reads = 0
    try:
        while True:
            if args.parent_pid and os.getppid() != args.parent_pid:
                return 0
            began = time.monotonic()
            try:
                result = client.fetch()
                fetched = time.time()
                delay = max(1, effective_interval - (time.monotonic() - began))
                for quota in result["quotas"]:
                    reset = quota.get("resets_at")
                    if reset and reset > fetched:
                        delay = min(delay, max(1, reset - fetched + 0.1))
                emit(dict(result, kind="success", provider=args.provider, fetched_at=fetched, next_poll_at=fetched + delay))
                failures = 0
                healthy_reads += 1
                if healthy_reads >= 10:
                    effective_interval = max(poll_interval(args.provider, args.interval), effective_interval * 0.75)
                    healthy_reads = 0
                status = 0
            except QuotaError as error:
                failures += 1
                healthy_reads = 0
                if error.kind == "rate_limited": effective_interval = min(300, effective_interval * 2)
                delay = max(effective_interval, retry_delay(failures, error.retry_after))
                emit({"kind": "error", "provider": args.provider, "error_kind": error.kind, "message": str(error), "checked_at": time.time(), "next_poll_at": time.time() + delay})
                status = 1
            except Exception:
                failures += 1
                delay = retry_delay(failures, None)
                emit({"kind": "error", "provider": args.provider, "error_kind": "internal", "message": "Account quota check failed; retrying safely", "checked_at": time.time(), "next_poll_at": time.time() + delay})
                status = 1
            if args.once:
                return status
            # Real network requests are bounded; UI refresh is independently one second.
            deadline = time.monotonic() + delay
            while time.monotonic() < deadline:
                if args.parent_pid and os.getppid() != args.parent_pid:
                    return 0
                time.sleep(min(1, max(0, deadline - time.monotonic())))
    finally:
        client.close()


if __name__ == "__main__":
    def stop(signum, frame):
        raise SystemExit(0)
    signal.signal(signal.SIGTERM, stop)
    sys.exit(main())
