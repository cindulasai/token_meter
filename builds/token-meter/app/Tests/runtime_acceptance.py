"""Observe opt-in private diagnostics from the actual installed GUI. Does not call providers."""
import argparse
import json
from pathlib import Path
import time

parser = argparse.ArgumentParser()
parser.add_argument("directory", type=Path)
parser.add_argument("--seconds", type=int, default=60)
args = parser.parse_args()
seen = {p: set() for p in ["codex", "claude"]}
errors = {p: set() for p in seen}
ticks = {p: set() for p in seen}
deadline = time.monotonic() + args.seconds
while time.monotonic() < deadline:
    for provider in seen:
        path = args.directory / (provider + ".json")
        if not path.exists(): continue
        data = json.loads(path.read_text())
        assert time.time() - data["rendered_at"] < 5, "GUI presentation stopped updating"
        ticks[provider].add(int(data["rendered_at"]))
        if data["state"].startswith(("VERIFIED", "PARTIAL", "STALE ")):
            assert data["source"] == ("codex_rpc" if provider == "codex" else "claude_api")
            assert data["account_key"], "Live display omitted account identity"
            for row in data["source_quotas"]:
                label = data["five_hour_label"] if row["minutes"] == 300 else data["weekly_label"]
                if label == "RESET · WAIT": continue
                value = row["used_percent"]
                if data.get("value_basis") == "remaining": value = 100 - value
                expected = "{:.0f}%".format(value) if value == round(value) else "{:.2f}%".format(value).replace("0%", "%")
                assert label == expected, "Rendered label differs from the authenticated native report"
            if data["state"].startswith("STALE "):
                errors[provider].add(data.get("error_kind") or "STALE")
            else:
                seen[provider].add(data["fetched_at"])
        else:
            assert not data["five_hour_label"].endswith("%") and not data["weekly_label"].endswith("%"), "Unavailable source presented a live percentage"
            errors[provider].add(data.get("error_kind") or data["state"].split(" · ")[0])
    time.sleep(1)
for provider in seen:
    assert len(seen[provider]) >= 2, provider + " did not complete two verified reads during observation"
    assert len(ticks[provider]) >= args.seconds * 0.7, provider + " presentation did not refresh approximately each second"
    print("PASS: {} installed GUI — {} distinct authenticated reports, {} presentation ticks, exact rendered-label parity; degraded states: {}; values omitted".format(provider, len(seen[provider]), len(ticks[provider]), ",".join(sorted(errors[provider])) or "none"))
