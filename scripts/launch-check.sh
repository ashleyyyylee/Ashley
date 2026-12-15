#!/bin/bash
# Starts the built app against a demo home folder, checks it stays up, and takes a screenshot.
set -euo pipefail
cd "$(dirname "$0")/.."

demo="$(mktemp -d)/home"
./scripts/make-demo-home.sh "$demo"

dist/Dustpan.app/Contents/MacOS/Dustpan -DustpanHome "$demo" -DustpanAutoScan YES &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT

sleep 10
if ! kill -0 "$pid" 2>/dev/null; then
  echo "::error::Dustpan quit while launching"
  exit 1
fi
screencapture -x dist/screenshot.png || echo "::warning::Could not take a screenshot"
echo "Dustpan launched and stayed running."
