import json
import os
from pathlib import Path
import shlex
import stat
import subprocess
import sys
import tempfile

script = Path(__file__).resolve().parent.parent / "integrations/claude_bridge.py"
checks = 0


def check(value, title):
    global checks
    assert value, title
    checks += 1


with tempfile.TemporaryDirectory() as temporary:
    root = Path(temporary)
    env = dict(os.environ, CLAUDE_CONFIG_DIR=temporary)
    settings = root / "settings.json"
    old = {"type": "command", "command": shlex.quote(sys.executable) + " -c " + shlex.quote("import sys; data=sys.stdin.read(); print('previous-status' if 'private-prompt' in data else 'bad-input')"), "padding": 2}
    initial = {"unrelated": {"keep": True}, "statusLine": old}
    settings.write_text(json.dumps(initial))

    def run(*args, data=None):
        return subprocess.run([sys.executable, str(script), *args], input=data, text=True, capture_output=True, env=env)

    installed = run("--install")
    check(installed.returncode == 0, "install bridge")
    config = json.loads(settings.read_text())
    check(config["unrelated"] == initial["unrelated"], "other settings preserved")
    check(config["statusLine"]["padding"] == 2 and config["statusLine"]["refreshInterval"] == 1, "format options preserved and one-second refresh")
    check(json.loads((root / "token-meter/original-statusline.json").read_text()) == old, "original status line saved")
    check(stat.S_IMODE(settings.stat().st_mode) == 0o600, "private settings permissions")
    check(run("--install").returncode == 0, "idempotent reinstallation")
    check(json.loads((root / "token-meter/original-statusline.json").read_text()) == old, "reinstall cannot wrap itself")
    payload = {"session_id": "fixture-session", "prompt": "private-prompt", "cwd": "/private/project", "context_window": {"context_window_size": 200000, "used_percentage": 23, "current_usage": {"input_tokens": 100, "cache_read_input_tokens": 200, "cache_creation_input_tokens": 300, "output_tokens": 40}}, "rate_limits": {"five_hour": {"used_percentage": 25, "resets_at": 2000000000}, "seven_day": {"used_percentage": True, "resets_at": 2000000000}}}
    fed = run(data=json.dumps(payload))
    check(fed.returncode == 0 and fed.stdout.strip() == "previous-status", "original command receives original stdin and keeps output")
    files = list((root / "token-meter/status").glob("*.json"))
    check(len(files) == 1, "one per-session usage file")
    content = files[0].read_text()
    data = json.loads(content)
    check("private-prompt" not in content and "/private/project" not in content, "prompt and paths not stored")
    check(data["context_window"]["used_percentage"] == 23, "reported context preserved")
    check(data["rate_limits"]["five_hour"]["used_percentage"] == 25 and "seven_day" not in data["rate_limits"], "numeric quota validation rejects booleans")
    check(stat.S_IMODE(files[0].stat().st_mode) == 0o600, "private usage permissions")
    first_observed = data["recorded_at"]
    fed_again = run(data=json.dumps(payload))
    replay = json.loads(files[0].read_text())
    check(replay["recorded_at"] == first_observed, "cached status-line replay cannot renew source observation time")
    check(replay.get("quota_authority") == "unverified_session_cache", "session cache never claims live account authority")
    broken = run(data="private-prompt is not JSON")
    check(broken.returncode != 0 and "private-prompt" not in broken.stderr, "malformed input never leaked")
    check(run("--uninstall").returncode == 0 and json.loads(settings.read_text()) == initial, "uninstall restores original status line and unrelated settings")
    settings.write_text("not-json")
    check(run("--install").returncode != 0 and settings.read_text() == "not-json", "malformed settings left untouched")

print("PASS: {} Claude bridge privacy, preservation and installation checks".format(checks))
