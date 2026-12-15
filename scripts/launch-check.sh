#!/bin/bash
# Starts the built app against a demo home folder, checks it stays up, and saves screenshots to dist/screenshots.
set -euo pipefail
cd "$(dirname "$0")/.."

demo="$(mktemp -d)/home"
./scripts/make-demo-home.sh "$demo"
mkdir -p dist/screenshots

pid=""
trap '[[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true' EXIT

shoot() {  # shoot <name> [app arguments...]
  local name="$1"
  shift
  dist/Swift.app/Contents/MacOS/Swift -CleanerHome "$demo" "$@" &
  pid=$!
  sleep 8
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "::error::Swift quit while launching ($name)"
    exit 1
  fi
  screencapture -x "dist/screenshots/$name.png" || echo "::warning::Could not take the $name screenshot"
  kill "$pid"
  wait "$pid" 2>/dev/null || true
  pid=""
}

shoot welcome
shoot results -CleanerAutoScan YES
shoot large-files -CleanerAutoScan YES -CleanerFocus largeFiles
shoot media -CleanerAutoScan YES -CleanerFocus media
shoot media-chase -CleanerAutoScan YES -CleanerFocus media -CleanerFilter project -CleanerShowMove YES
shoot preview -CleanerAutoScan YES -CleanerFocus media -CleanerFilter photos -CleanerPreviewFirst YES

echo "Swift launched and stayed running."
