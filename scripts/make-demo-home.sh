#!/bin/bash
# Creates a pretend home folder full of harmless clutter, for trying Swift without touching real files:
#   ./scripts/make-demo-home.sh /tmp/demo-home
#   open dist/Swift.app --args -CleanerHome /tmp/demo-home
set -euo pipefail

home="${1:?usage: make-demo-home.sh <folder>}"

fill() {  # fill <relative path> <megabytes>
  mkdir -p "$home/$(dirname "$1")"
  dd if=/dev/zero of="$home/$1" bs=1048576 count="$2" 2>/dev/null
}

# Real pictures (so previews show something) where this Mac has some to copy; plain filler otherwise.
samples=()
while IFS= read -r sample; do samples+=("$sample"); done < <(
  find "/System/Library/Desktop Pictures" "/Library/Desktop Pictures" -maxdepth 2 -type f \
    \( -iname '*.heic' -o -iname '*.jpg' \) -size +1024k -size -61440k 2>/dev/null | sort | head -4)
used=0

picture() {  # picture <relative path without extension>
  if (( ${#samples[@]} > 0 )); then
    local sample="${samples[$(( used % ${#samples[@]} ))]}"
    used=$(( used + 1 ))
    mkdir -p "$home/$(dirname "$1")"
    cp "$sample" "$home/$1.${sample##*.}"
  else
    fill "$1.heic" 3
  fi
}

fill "Library/Caches/com.spotify.client/Data/cache.bin" 48
fill "Library/Caches/com.google.Chrome/Default/Cache/data_1" 31
fill "Library/Caches/us.zoom.xos/update.pkg" 12
fill "Library/Caches/com.apple.Safari/system-managed.bin" 5
fill "Library/Logs/DiagnosticReports/Example.crash" 2
fill "Library/Logs/Example App/app.log" 1
fill "Library/Developer/Xcode/DerivedData/Example-abc123/Build/objects.o" 22
fill ".npm/_cacache/content/blob" 9
fill ".Trash/Old export.mov" 14
fill "Downloads/Installer.dmg" 6
fill "Movies/Exports/Final cut v3.mov" 180
fill "Documents/Backups/Archive 2023.zip" 120
fill "Desktop/Screen Recording.mov" 105
fill "Documents/Notes.txt" 1

# Photos and footage, some of it for the Chase project.
fill "Movies/Chase/Class teaser v2.mp4" 64
fill "Movies/Chase/Instructor intro.mov" 40
picture "Pictures/Chase Fit/Launch shoot/Studio wide"
picture "Pictures/Chase Fit/Launch shoot/Bikes close up"
picture "Pictures/Holiday/Beach"
picture "Downloads/IMG_2041"

echo "Demo home created at $home"
