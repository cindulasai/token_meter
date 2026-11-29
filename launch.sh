#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/builds/token-meter/app"
bash build.sh
open "dist/Token Meter.app"
