#!/usr/bin/env bash
# Collect the Release assets from the workflow's artifacts and check that nothing is missing.
# Usage: scripts/assemble-release.sh <artifacts-dir> <out-dir>
#   artifacts-dir: actions/download-artifact output (dist-*, sources)
#   out-dir:       8 binaries, buildconf-*.txt, sources.tar.xz, THIRD_PARTY.json, sizes.txt, SHA256SUMS
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
in="$1" out="$2"
max_bytes=$((80 * 1024 * 1024)) # ffmpeg + ffprobe per target
targets=4

mkdir -p "$out"
find "$in"/dist-* -type f \( -name 'ffmpeg-*' -o -name 'ffprobe-*' -o -name 'buildconf-*.txt' \) -exec cp {} "$out/" \;
cp "$in/sources/sources.tar.xz" "$out/"

n_bin="$(find "$out" -name 'ff*-*' ! -name '*.txt' | wc -l)"
n_conf="$(find "$out" -name 'buildconf-*.txt' | wc -l)"
if [ "$n_bin" -ne $((targets * 2)) ] || [ "$n_conf" -ne "$targets" ]; then
	echo "FAIL: expected $((targets * 2)) binaries and $targets buildconf files, got $n_bin and $n_conf" >&2
	exit 1
fi

# Licences come from the exact sources shipped in this Release.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
tar -xJf "$out/sources.tar.xz" -C "$tmp"
python3 -I "$root/scripts/third-party.py" "$tmp/versions.env" "$tmp/sources" "$out/THIRD_PARTY.json"

size() { wc -c <"$1" | tr -d ' '; }
{
	printf '%-28s %12s %12s %10s\n' target ffmpeg ffprobe total_MiB
	for f in "$out"/ffmpeg-*; do
		triple="${f##*/ffmpeg-}" && triple="${triple%.exe}"
		probe="$(find "$out" -name "ffprobe-$triple*")"
		a="$(size "$f")" b="$(size "$probe")"
		if [ $((a + b)) -gt "$max_bytes" ]; then
			echo "FAIL: $triple is $(((a + b) / 1048576)) MiB, over the 80 MiB limit" >&2
			exit 1
		fi
		printf '%-28s %12s %12s %10s\n' "$triple" "$a" "$b" "$(((a + b) / 1048576))"
	done
} >"$out/sizes.txt"
cat "$out/sizes.txt"

(cd "$out" && sha256sum -- * >SHA256SUMS)
echo "ok      $(wc -l <"$out/SHA256SUMS") assets in $out"
