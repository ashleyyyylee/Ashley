#!/bin/bash
# Starts the built app with made-up demo data, checks it stays up on each screen,
# and saves screenshots to dist/screenshots. Your real data is never touched (-HQDemo).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist/screenshots

pid=""
trap '[[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true' EXIT

shoot() {  # shoot <name> [app arguments...]
  local name="$1"
  shift
  dist/HQ.app/Contents/MacOS/HQ -HQDemo YES "$@" &
  pid=$!
  sleep 7
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "::error::HQ quit while launching ($name)"
    exit 1
  fi
  screencapture -x "dist/screenshots/$name.png" || echo "::warning::Could not take the $name screenshot"
  kill "$pid"
  wait "$pid" 2>/dev/null || true
  pid=""
}

shoot home-dark -appearance dark
shoot home-light -appearance light
shoot jarvis-dark -appearance dark -HQRoute jarvis
shoot jarvis-light -appearance light -HQRoute jarvis
shoot today -appearance dark -HQRoute today
shoot today-by-world -appearance dark -HQRoute today -todayGrouping worlds
shoot upcoming -appearance dark -HQRoute upcoming
shoot board -appearance dark -HQRoute board
shoot project-list -appearance light -HQRoute project
shoot world -appearance dark -HQRoute world
shoot inbox -appearance dark -HQRoute inbox
shoot completed -appearance dark -HQRoute completed
shoot detail -appearance dark -HQRoute detail
shoot import -appearance dark -HQRoute import
shoot quick-add -appearance dark -HQRoute quickadd

echo "HQ launched and stayed running on every screen."
