#!/bin/bash
# Prints dist/screenshots as base64 JPEGs so they can be read straight from a CI log.
set -euo pipefail
cd "$(dirname "$0")/.."

for png in dist/screenshots/*.png; do
  jpg="${png%.png}.jpg"
  sips -Z 1500 -s format jpeg -s formatOptions 60 "$png" --out "$jpg" >/dev/null
  echo "-----BEGIN $(basename "$jpg")-----"
  base64 -b 120 -i "$jpg"
  echo "-----END-----"
  rm "$jpg"
done
