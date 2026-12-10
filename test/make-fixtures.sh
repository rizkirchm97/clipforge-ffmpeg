#!/usr/bin/env bash
# Build test fixtures with the distro ffmpeg of the CI runner. That ffmpeg is a test tool only:
# it is never shipped or linked, and the fixture content is synthetic (testsrc).
# Usage: test/make-fixtures.sh <out-dir>
set -euo pipefail

out="${1:?usage: make-fixtures.sh <out-dir>}"
mkdir -p "$out"

# 2 s of 1080x1920 30 fps H.264 as a raw Annex B stream: the shape the Rust OpenH264 encoder emits.
ffmpeg -hide_banner -loglevel error -y \
	-f lavfi -i testsrc2=size=1080x1920:rate=30:duration=2 \
	-c:v libx264 -pix_fmt yuv420p -bsf:v h264_mp4toannexb -f h264 "$out/sample.h264"

# Annex B starts with a start code.
head -c 4 "$out/sample.h264" | od -An -tx1 | grep -q '00 00 00 01' || {
	echo "FAIL: sample.h264 is not an Annex B stream" >&2
	exit 1
}
echo "ok      $out/sample.h264 ($(wc -c < "$out/sample.h264") bytes)"
