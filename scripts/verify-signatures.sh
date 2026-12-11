#!/usr/bin/env bash
# Check upstream GPG signatures for the sources that publish one (<NAME>_SIG_URL in versions.env).
# A signature only passes when it is valid AND made by the pinned key (<NAME>_GPG_FPR, key in keys/<name>.asc).
# Usage: scripts/verify-signatures.sh [versions-file] [sources-dir]   (run after fetch-sources.sh)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
env_file="${1:-$root/versions.env}"
dest="${2:-$root/sources}"
# shellcheck disable=SC1090
. "$env_file"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for name in $SOURCES; do
	sig_var="${name}_SIG_URL"
	sig_url="${!sig_var:-}"
	[ -n "$sig_url" ] || continue
	fpr_var="${name}_GPG_FPR" url_var="${name}_URL" file_var="${name}_FILE"
	want="${!fpr_var:?$name: SIG_URL without GPG_FPR}"
	file="$dest/${!file_var:-$(basename "${!url_var}")}"
	sig="$file.${sig_url##*.}"
	key="$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')"

	[ -f "$sig" ] || curl -fsSL --retry 3 --retry-delay 5 -o "$sig" "$sig_url"
	gpg --batch --homedir "$tmp" --dearmor <"$root/keys/$key.asc" >"$tmp/$key.gpg"
	# VALIDSIG's last field is the primary key fingerprint, whichever subkey signed.
	got="$(gpgv --homedir "$tmp" --status-fd 1 --keyring "$tmp/$key.gpg" "$sig" "$file" 2>/dev/null |
		awk '$2 == "VALIDSIG" { print $NF }' || true)"
	if [ "$got" != "$want" ]; then
		echo "FAIL    $name: no valid signature from $want" >&2
		exit 1
	fi
	echo "ok      $name signed by $want"
done
