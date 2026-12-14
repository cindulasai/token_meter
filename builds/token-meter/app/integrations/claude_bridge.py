#!/usr/bin/env python3
"""Local Claude Code status-line bridge. Stores numeric usage only; no API calls."""
import datetime
import hashlib
import json
import math
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile


def home():
    return Path(os.environ.get("CLAUDE_CONFIG_DIR", str(Path.home() / ".claude")))


def atomic_json(path, value):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(prefix=".token-meter-", dir=str(path.parent))
    try:
        with os.fdopen(fd, "w") as stream:
            json.dump(value, stream, indent=2)
            stream.write("\n")
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def numeric(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value) and value >= 0


def numbers(obj, keys):
    return {key: obj[key] for key in keys if numeric(obj.get(key))}


def sanitize(data):
    context = data.get("context_window") or {}
    result = {
        "schema_version": 2,
        "quota_authority": "unverified_session_cache",
        "recorded_at": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "session_id": str(data.get("session_id") or "unknown"),
        "context_window": numbers(context, ["context_window_size", "used_percentage", "remaining_percentage", "total_input_tokens", "total_output_tokens"]),
        "rate_limits": {},
    }
    if isinstance(context.get("current_usage"), dict):
        result["context_window"]["current_usage"] = numbers(context["current_usage"], ["input_tokens", "output_tokens", "cache_creation_input_tokens", "cache_read_input_tokens"])
    rates = data.get("rate_limits") or {}
    for key in ["five_hour", "seven_day"]:
        q = rates.get(key)
        if isinstance(q, dict) and numeric(q.get("used_percentage")) and numeric(q.get("resets_at")):
            result["rate_limits"][key] = numbers(q, ["used_percentage", "resets_at"])
    return result


def install():
    root = home()
    settings = root / "settings.json"
    config = json.loads(settings.read_text()) if settings.exists() else {}
    if not isinstance(config, dict):
        raise ValueError("Claude settings must be a JSON object; no changes made")
    folder = root / "token-meter"
    target = folder / "bridge.py"
    command = shlex.quote(sys.executable) + " " + shlex.quote(str(target))
    old = config.get("statusLine")
    ours = isinstance(old, dict) and str(target) in str(old.get("command", ""))
    if not ours:
        if old is not None and not isinstance(old, dict):
            raise ValueError("Unrecognized existing status line; no changes made")
        if isinstance(old, dict) and old.get("type") != "command":
            raise ValueError("Unrecognized existing status line; no changes made")
        atomic_json(folder / "original-statusline.json", old)
        if settings.exists():
            backup = folder / "settings-before-token-meter.json"
            if not backup.exists():
                backup.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                shutil.copy2(settings, backup)
                os.chmod(backup, 0o600)
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    if Path(__file__).resolve() != target.resolve():
        shutil.copy2(__file__, target)
    os.chmod(target, 0o700)
    status = dict(old) if ours else {"type": "command"}
    # Preserve existing formatting options and pass existing commands the original stdin.
    if isinstance(old, dict):
        status.update({key: value for key, value in old.items() if key != "command"})
    status.update(type="command", command=command, refreshInterval=1)
    config["statusLine"] = status
    atomic_json(settings, config)
    print("Claude Code usage bridge installed. Existing status-line output is preserved.\nClaude Code reloads settings automatically; quota fields appear after its next response on supported accounts.\nNo credentials, prompts, or responses are written to the usage feed.")


def uninstall():
    root = home()
    path = root / "settings.json"
    config = json.loads(path.read_text())
    current = config.get("statusLine") or {}
    target = str(root / "token-meter/bridge.py")
    if target not in str(current.get("command", "")):
        raise ValueError("Status line was changed elsewhere; leaving it unchanged")
    old_path = root / "token-meter/original-statusline.json"
    old = json.loads(old_path.read_text()) if old_path.exists() else None
    if old is None:
        config.pop("statusLine", None)
    else:
        config["statusLine"] = old
    atomic_json(path, config)
    print("Original Claude Code status line restored.")


def run():
    raw = sys.stdin.buffer.read(4 * 1024 * 1024)
    data = json.loads(raw)
    cleaned = sanitize(data)
    name = hashlib.sha256(cleaned["session_id"].encode()).hexdigest()[:32]
    target = home() / "token-meter/status" / (name + ".json")
    # A status-line timer replays cached JSON. File write time is not an upstream measurement.
    cleaned["written_at"] = cleaned["recorded_at"]
    try:
        previous_data = json.loads(target.read_text())
        measured = lambda value: {k: v for k, v in value.items() if k not in ("recorded_at", "written_at")}
        if measured(previous_data) == measured(cleaned):
            cleaned["recorded_at"] = previous_data["recorded_at"]
    except (OSError, ValueError, KeyError):
        pass
    # Fail open: a meter write failure must not break an existing status line.
    try:
        atomic_json(target, cleaned)
    except OSError:
        pass
    previous = home() / "token-meter/original-statusline.json"
    old = json.loads(previous.read_text()) if previous.exists() else None
    if isinstance(old, dict) and old.get("command"):
        result = subprocess.run(old["command"], shell=True, input=raw, timeout=5)
        return result.returncode
    context = cleaned["context_window"].get("used_percentage")
    parts = ["Claude"]
    if context is not None:
        parts.append("context {:.0f}%".format(context))
    for key, label in [("five_hour", "5h"), ("seven_day", "week")]:
        q = cleaned["rate_limits"].get(key)
        if q:
            parts.append("{} {:.0f}%".format(label, q["used_percentage"]))
    print(" · ".join(parts))
    return 0


if __name__ == "__main__":
    try:
        if "--install" in sys.argv:
            install()
        elif "--uninstall" in sys.argv:
            uninstall()
        else:
            sys.exit(run())
    except Exception as error:
        # Never dump incoming JSON (which may contain local paths) on failures.
        print("Token Meter bridge: " + type(error).__name__, file=sys.stderr)
        sys.exit(1)
