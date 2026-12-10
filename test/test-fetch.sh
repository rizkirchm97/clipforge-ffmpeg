#!/usr/bin/env bash
# Self-test for scripts/fetch-sources.sh: a wrong SHA256 must fail and must not leave a file behind.
# Run after a successful fetch so the real sources are cached.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Smallest source only, with its checksum flipped.
. "$root/versions.env"
cat > "$tmp/versions.env" <<EOF
SOURCES="AMF"
AMF_URL=$AMF_URL
AMF_SHA256=$(printf '%s' "$AMF_SHA256" | tr '0-9a-f' '1-9a-f0')
EOF

if "$root/scripts/fetch-sources.sh" "$tmp/versions.env" "$tmp/out" 2>/dev/null; then
	echo "FAIL: fetch accepted a wrong SHA256" >&2
	exit 1
fi
if [ -n "$(ls -A "$tmp/out")" ]; then
	echo "FAIL: a file was left behind after a mismatch" >&2
	exit 1
fi
echo "ok      wrong SHA256 is rejected and nothing is kept"
