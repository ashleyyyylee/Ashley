#!/bin/bash
# Creates a pretend home folder full of harmless clutter, for trying Dustpan without touching real files:
#   ./scripts/make-demo-home.sh /tmp/demo-home
#   open dist/Dustpan.app --args -DustpanHome /tmp/demo-home
set -euo pipefail

home="${1:?usage: make-demo-home.sh <folder>}"

fill() {  # fill <relative path> <megabytes>
  mkdir -p "$home/$(dirname "$1")"
  dd if=/dev/zero of="$home/$1" bs=1048576 count="$2" 2>/dev/null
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

echo "Demo home created at $home"
