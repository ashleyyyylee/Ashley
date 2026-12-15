#!/bin/bash
# Runs the real app's Move on a demo home folder (never real files): the Chase photos and videos are
# moved to a stand-in "drive" folder, then the result is checked on disk.
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
demo="$work/home"
drive="$work/Chase Drive"
./scripts/make-demo-home.sh "$demo"
mkdir -p "$drive" dist/screenshots

dist/Swift.app/Contents/MacOS/Swift -CleanerHome "$demo" -CleanerAutoScan YES \
  -CleanerFocus media -CleanerFilter project -CleanerDemoMoveTo "$drive" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 12
screencapture -x dist/screenshots/moved.png || true

fail=0
gone() { if [[ -e "$demo/$1" ]]; then echo "::error::Should have left the Mac: $1"; fail=1; fi; }
kept() { if [[ ! -e "$demo/$1" ]]; then echo "::error::Should have been kept: $1"; fail=1; fi; }
arrived() {  # arrived <path on the drive> [expected size in bytes]
  if [[ ! -f "$drive/$1" ]]; then echo "::error::Did not arrive on the drive: $1"; fail=1; return; fi
  if [[ -n "${2:-}" && "$(wc -c < "$drive/$1" | tr -d ' ')" != "$2" ]]; then
    echo "::error::Arrived with the wrong size: $1"; fail=1
  fi
}

arrived "Movies/Chase/Class teaser v2.mp4" $((64 * 1048576))
arrived "Movies/Chase/Instructor intro.mov" $((40 * 1048576))
gone "Movies/Chase/Class teaser v2.mp4"
gone "Movies/Chase/Instructor intro.mov"
if [[ "$(find "$drive/Pictures/Chase Fit/Launch shoot" -type f | wc -l | tr -d ' ')" != "2" ]]; then
  echo "::error::The two Chase photos did not arrive on the drive"; fail=1
fi
if [[ -n "$(find "$demo/Pictures/Chase Fit" -type f)" ]]; then
  echo "::error::Chase photos are still on the Mac"; fail=1
fi
kept "Pictures/Holiday"
kept "Downloads/Installer.dmg"
kept "Movies/Exports/Final cut v3.mov"
kept "Desktop/Screen Recording.mov"
kept "Documents/Notes.txt"
kept "Library/Caches/com.spotify.client"
if [[ "$(find "$demo/Pictures/Holiday" "$demo/Downloads" -type f \( -name 'Beach.*' -o -name 'IMG_2041.*' \) | wc -l | tr -d ' ')" != "2" ]]; then
  echo "::error::Photos that are not Chase were touched"; fail=1
fi

if ! kill -0 "$pid" 2>/dev/null; then echo "::error::Swift quit during the move"; fail=1; fi
[[ "$fail" == "0" ]] && echo "Move flow copied the Chase files to the drive and nothing else."
exit "$fail"
