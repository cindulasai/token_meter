"""Opt-in end-to-end live parity. Uses existing sign-ins; never prints credential or usage values."""
import argparse
import json
from pathlib import Path
import selectors
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
parser.add_argument("--provider", choices=["codex", "claude"], required=True)
parser.add_argument("--samples", type=int, default=3)
args = parser.parse_args()
binary = root / ".build/usage-tests"
if not binary.exists():
    sys.exit("Run bash test.sh first to build the native parity oracle")
p = subprocess.Popen([sys.executable, str(root / "integrations/quota_monitor.py"), "--provider", args.provider], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
selector = selectors.DefaultSelector(); selector.register(p.stdout, selectors.EVENT_READ)
try:
    for index in range(args.samples):
        if not selector.select(timeout=25):
            raise RuntimeError("Live quota response timed out")
        line = p.stdout.readline(); event = json.loads(line)
        if event.get("kind") != "success":
            raise RuntimeError(event.get("message", "Provider check failed"))
        result = subprocess.run([str(binary), "--verify-live-event"], input=line, text=True, capture_output=True, timeout=15)
        if result.returncode != 0:
            raise RuntimeError("Native source-parity oracle failed")
        print("PASS: {} live sample {} — authenticated identity, both supplied windows, exact native-state parity; values omitted".format(args.provider, index + 1), flush=True)
finally:
    selector.close(); p.terminate()
    try: p.wait(timeout=4)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
