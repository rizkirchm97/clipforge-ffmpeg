#!/usr/bin/env bash
# Download every source listed in versions.env into sources/ and verify its SHA256.
# Usage: scripts/fetch-sources.sh [versions-file] [dest-dir]
# Exits non-zero (and deletes the file) on any checksum mismatch.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
env_file="${1:-$root/versions.env}"
dest="${2:-$root/sources}"
# shellcheck disable=SC1090
. "$env_file"

sha256() {
	if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

mkdir -p "$dest"
for name in $SOURCES ${TOOLS:-}; do
	url_var="${name}_URL" sum_var="${name}_SHA256" file_var="${name}_FILE"
	url="${!url_var:?$name: no URL}"
	want="${!sum_var:?$name: no SHA256}"
	file="$dest/${!file_var:-$(basename "$url")}"

	if [ -f "$file" ] && [ "$(sha256 "$file")" = "$want" ]; then
		echo "ok      $name (cached)"
		continue
	fi
	curl -fsSL --retry 3 --retry-delay 5 -o "$file.part" "$url"
	got="$(sha256 "$file.part")"
	if [ "$got" != "$want" ]; then
		rm -f "$file.part"
		echo "FAIL    $name: SHA256 mismatch" >&2
		echo "        expected $want" >&2
		echo "        got      $got" >&2
		exit 1
	fi
	mv "$file.part" "$file"
	echo "ok      $name"
done
