#!/bin/bash
# Drives the real app through Scan -> Clean -> confirm on a demo home folder (never real files),
# then checks on disk that only the ticked junk was removed. Needs Accessibility permission for osascript.
set -euo pipefail
cd "$(dirname "$0")/.."

demo="$(mktemp -d)/home"
./scripts/make-demo-home.sh "$demo"
mkdir -p dist/screenshots

dist/Swift.app/Contents/MacOS/Swift -CleanerHome "$demo" -CleanerAutoScan YES &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
sleep 8

press() {  # press <button name>: clicks that button in the app's confirmation sheet if one is open, else its window
  osascript - "$1" "$pid" <<'OSA'
on run argv
  set wanted to item 1 of argv
  set appPid to (item 2 of argv) as integer
  tell application "System Events"
    tell (first process whose unix id is appPid)
      set frontmost to true
      if (count of sheets of window 1) > 0 then
        set searchArea to sheet 1 of window 1
      else
        set searchArea to window 1
      end if
      set found to missing value
      set seen to ""
      set everything to entire contents of searchArea
      repeat with i from 1 to count of everything
        set candidate to item i of everything
        try
          if class of candidate is button then
            -- SwiftUI may expose a button's label as its name, title or description.
            set labels to {}
            try
              set end of labels to (name of candidate) as text
            end try
            try
              set end of labels to (title of candidate) as text
            end try
            try
              set end of labels to (accessibility description of candidate) as text
            end try
            try
              set end of labels to (value of attribute "AXTitle" of candidate) as text
            end try
            try
              set end of labels to (value of attribute "AXDescription" of candidate) as text
            end try
            if labels contains wanted then set found to candidate
            set AppleScript's text item delimiters to "|"
            set seen to seen & "[" & (labels as text) & "] "
          end if
        on error problem
          set seen to seen & "(" & problem & ") "
        end try
      end repeat
      if found is missing value then
        error "No button named " & wanted & ". Windows: " & (count of windows) & ", elements: " & (count of everything) & ", buttons seen: " & seen
      end if
      click found
    end tell
  end tell
end run
OSA
}

# Clean is the window's default button, so Return presses it; the confirmation sheet is then clicked by name.
osascript - "$pid" <<'OSA'
on run argv
  set appPid to (item 1 of argv) as integer
  tell application "System Events"
    set frontmost of (first process whose unix id is appPid) to true
    delay 1
    key code 36
  end tell
end run
OSA
sleep 2
screencapture -x dist/screenshots/confirm.png || true
press "Clean"
sleep 5
screencapture -x dist/screenshots/finished.png || true

fail=0
gone() { if [[ -e "$demo/$1" ]]; then echo "::error::Should have been removed: $1"; fail=1; fi; }
kept() { if [[ ! -e "$demo/$1" ]]; then echo "::error::Should have been kept: $1"; fail=1; fi; }

gone "Library/Caches/com.spotify.client"
gone "Library/Caches/com.google.Chrome"
gone "Library/Caches/us.zoom.xos"
gone "Library/Logs/DiagnosticReports"
gone "Library/Logs/Example App"
gone "Library/Developer/Xcode/DerivedData/Example-abc123"
gone ".npm/_cacache/content"
kept "Library/Caches"
kept "Library/Caches/com.apple.Safari/system-managed.bin"
kept "Library/Logs"
kept ".Trash/Old export.mov"
kept "Downloads/Installer.dmg"
kept "Movies/Exports/Final cut v3.mov"
kept "Documents/Backups/Archive 2023.zip"
kept "Desktop/Screen Recording.mov"
kept "Documents/Notes.txt"
kept "Movies/Chase/Class teaser v2.mp4"
kept "Movies/Chase/Instructor intro.mov"
kept "Pictures/Chase Fit/Launch shoot"
kept "Pictures/Holiday"

if ! kill -0 "$pid" 2>/dev/null; then echo "::error::Swift quit during cleaning"; fail=1; fi
[[ "$fail" == "0" ]] && echo "Clean flow removed the ticked junk and nothing else."
exit "$fail"
