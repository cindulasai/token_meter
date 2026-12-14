#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/builds/token-meter/app"
bash build.sh
"dist/Token Meter.app/Contents/MacOS/TokenMeter" --quit
meter_installed="$HOME/Applications/Token Meter.app"
mkdir -p "$HOME/Applications"
ditto "dist/Token Meter.app" "$meter_installed"
codesign --verify --deep --strict "$meter_installed"
open -g "$meter_installed"
"$meter_installed/Contents/MacOS/TokenMeter" --version
