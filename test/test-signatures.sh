#!/usr/bin/env bash
# Self-test for scripts/verify-signatures.sh: a tampered tarball and a signature from an
# unpinned key must both fail. Run after fetch-sources.sh and verify-signatures.sh.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
. "$root/versions.env"

file="$(basename "$ZLIB_URL")"
sig="$file.${ZLIB_SIG_URL##*.}"

write_env() { # $1 = pinned fingerprint
	cat >"$tmp/versions.env" <<EOF
SOURCES="ZLIB"
ZLIB_URL=$ZLIB_URL
ZLIB_SIG_URL=$ZLIB_SIG_URL
ZLIB_GPG_FPR=$1
EOF
}

# 1. Tampered tarball, correct key.
mkdir "$tmp/tampered"
cp "$root/sources/$file" "$root/sources/$sig" "$tmp/tampered/"
printf 'x' >>"$tmp/tampered/$file"
write_env "$ZLIB_GPG_FPR"
if "$root/scripts/verify-signatures.sh" "$tmp/versions.env" "$tmp/tampered" 2>/dev/null; then
	echo "FAIL: a tampered tarball passed the signature check" >&2
	exit 1
fi
echo "ok      tampered tarball is rejected"

# 2. Genuine tarball and signature, but a different key is pinned.
mkdir "$tmp/genuine"
cp "$root/sources/$file" "$root/sources/$sig" "$tmp/genuine/"
write_env "$FFMPEG_GPG_FPR"
if "$root/scripts/verify-signatures.sh" "$tmp/versions.env" "$tmp/genuine" 2>/dev/null; then
	echo "FAIL: a signature from an unpinned key passed" >&2
	exit 1
fi
echo "ok      signature from an unpinned key is rejected"
