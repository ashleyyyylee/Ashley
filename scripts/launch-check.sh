#!/bin/bash
# Starts the built app against a demo home folder, checks it stays up, and saves screenshots to dist/screenshots.
# SCREENSHOTS_IN_LOG=1 also prints them (base64 JPEG) so they can be read straight from a CI log.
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
  dist/Dustpan.app/Contents/MacOS/Dustpan -DustpanHome "$demo" "$@" &
  pid=$!
  sleep 8
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "::error::Dustpan quit while launching ($name)"
    exit 1
  fi
  screencapture -x "dist/screenshots/$name.png" || echo "::warning::Could not take the $name screenshot"
  kill "$pid"
  wait "$pid" 2>/dev/null || true
  pid=""
}

shoot welcome
shoot results -DustpanAutoScan YES
shoot large-files -DustpanAutoScan YES -DustpanFocus largeFiles

if [[ "${SCREENSHOTS_IN_LOG:-0}" == "1" ]]; then
  for png in dist/screenshots/*.png; do
    jpg="${png%.png}.jpg"
    sips -Z 1500 -s format jpeg -s formatOptions 60 "$png" --out "$jpg" >/dev/null
    echo "-----BEGIN $(basename "$jpg")-----"
    base64 -b 120 -i "$jpg"
    echo "-----END-----"
    rm "$jpg"
  done
fi

echo "Dustpan launched and stayed running."
