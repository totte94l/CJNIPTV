#!/usr/bin/env bash
set -euo pipefail
# A deterministic, synthetic picture + audible tone. No provider content.
output="${1:-/tmp/cjn-test.mp4}"
ffmpeg -hide_banner -loglevel error -y \
  -f lavfi -i 'testsrc2=size=1280x720:rate=30' \
  -f lavfi -i 'sine=frequency=440:sample_rate=48000' \
  -t 120 -c:v libx264 -preset ultrafast -crf 22 -pix_fmt yuv420p \
  -g 60 -keyint_min 60 -sc_threshold 0 \
  -c:a aac -b:a 128k -movflags +faststart "$output"
echo "Created synthetic native-verification media: $output"
