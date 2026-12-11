#!/usr/bin/env bash
# Check a built target: license, dynamic dependencies, required/forbidden encoders, and two
# functional tests (caption burn-in to a raw pipe, Annex B H.264 + AAC mux). Exits non-zero on
# the first failure.
# Usage: ./verify.sh <dist-dir> [fixtures-dir]   (fixtures-dir must hold sample.h264)
set -euo pipefail

dist="$(cd "${1:?usage: verify.sh <dist-dir> [fixtures-dir]}" && pwd)"
root="$(cd "$(dirname "$0")" && pwd)"
fixtures="${2:-$root/fixtures}"

ffmpeg="$(ls "$dist"/ffmpeg-* | grep -v '\.txt$' | head -n 1)"
ffprobe="$(ls "$dist"/ffprobe-* | head -n 1)"
case "$ffmpeg" in
	*-linux-gnu) os=linux ;;
	*-windows-msvc.exe) os=windows ;;
	*-apple-darwin) os=macos ;;
	*) echo "FAIL: no ffmpeg-<triple> in $dist" >&2; exit 1 ;;
esac

# Windows may only have "python" (and a non-working "python3" store stub).
py=python3
"$py" -c '' 2>/dev/null || py=python

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok      $*"; }

# 1. License: built as LGPL, never GPL/version3/nonfree.
conf="$("$ffmpeg" -hide_banner -buildconf)"
for flag in --enable-gpl --enable-version3 --enable-nonfree; do
	grep -q -- "$flag" <<<"$conf" && fail "buildconf contains $flag"
done
# The text is line-wrapped: compare it as one line.
license="$("$ffmpeg" -hide_banner -L | tr -s ' \r\n' ' ')"
grep -q "GNU Lesser General Public License" <<<"$license" || fail "ffmpeg -L is not LGPL"
grep -q "version 2.1 of the License, or (at your option) any later version" <<<"$license" ||
	fail "ffmpeg -L is not LGPL 2.1 or later"
pass "license: LGPL v2.1 or later, no gpl/version3/nonfree"

# 2. Dynamic dependencies: only what the OS provides.
for bin in "$ffmpeg" "$ffprobe"; do
	case "$os" in
		linux)
			needed="$(readelf -d "$bin" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p')"
			# glibc (incl. its dynamic loader) plus libva/libdrm for VA-API.
			allowed='^(libc\.so\.6|libm\.so\.6|libpthread\.so\.0|libdl\.so\.2|ld-linux-x86-64\.so\.2|libva(-drm)?\.so\.[0-9]+|libdrm\.so\.[0-9]+)$'
			;;
		windows)
			needed="$("$py" "$root/scripts/pe-imports.py" "$bin" | tr -d '\r')"
			# Windows system DLLs only; no mingw runtime (libgcc, libstdc++, libwinpthread) or any lib*.dll.
			allowed='^(kernel32|user32|gdi32|advapi32|bcrypt|ole32|oleaut32|shell32|shlwapi|ws2_32|msvcrt|ucrtbase|api-ms-win-[a-z0-9-]+|mfplat|mf|mfreadwrite|mfuuid|dwrite|d3d11|dxgi|psapi|crypt32|secur32|ntdll|version|winmm|propsys)\.dll$'
			needed_lc="$(tr '[:upper:]' '[:lower:]' <<<"$needed")"
			bad="$(grep -vE "$allowed" <<<"$needed_lc" || true)"
			[ -z "$bad" ] || fail "$(basename "$bin") imports unexpected DLLs: $bad"
			continue
			;;
		macos)
			# otool lists the binary's own install name first only for dylibs; executables list deps only.
			needed="$(otool -L "$bin" | tail -n +2 | awk '{print $1}')"
			# Apple system frameworks and libSystem/libc++/libiconv/libz from /usr/lib only (never Homebrew).
			allowed='^(/System/Library/Frameworks/[A-Za-z0-9]+\.framework/.*|/usr/lib/lib(System\.B|c\+\+\.1|objc\.A|iconv\.2|z\.1|bz2\.1\.0)\.dylib)$'
			minos="$(otool -l "$bin" | awk '/LC_BUILD_VERSION/{f=1} f&&$1=="minos"{print $2; exit}')"
			[ "$minos" = "12.0" ] || fail "$(basename "$bin") minimum macOS is '$minos', expected 12.0"
			;;
		*) fail "dependency check for $os is not implemented yet" ;;
	esac
	bad="$(grep -vE "$allowed" <<<"$needed" || true)"
	if [ -n "$bad" ] && [ "$os" = macos ]; then
		# Name the symbols that pulled each library in, to find the culprit.
		for lib in $bad; do nm -m "$bin" | grep "from $(basename "$lib" .dylib | sed 's/^lib//')" | head -n 5 >&2 || true; done
	fi
	[ -z "$bad" ] || fail "$(basename "$bin") links unexpected libraries: $bad"
done
pass "dynamic dependencies: $(tr '\n' ' ' <<<"$needed")"

# 3. Components.
encoders="$("$ffmpeg" -hide_banner -encoders)"
has_encoder() { grep -qE "^ [A-Z.]{6} $1 " <<<"$encoders"; }
case "$os" in
	linux) required="aac h264_nvenc h264_vaapi h264_qsv" ;;
	windows) required="aac h264_nvenc h264_amf h264_qsv h264_mf" ;;
	macos) required="aac h264_videotoolbox" ;;
esac
for enc in $required; do has_encoder "$enc" || fail "missing encoder $enc"; done
if [ "$os" = macos ]; then
	"$ffmpeg" -hide_banner -loglevel error -f lavfi -i testsrc2=size=1080x1920:rate=30:duration=1 \
		-c:v h264_videotoolbox "$tmp/vt.mp4" || fail "h264_videotoolbox encode failed"
	[ -s "$tmp/vt.mp4" ] || fail "h264_videotoolbox wrote nothing"
fi
for enc in libopenh264 libx264 libx265 libx264rgb; do has_encoder "$enc" && fail "forbidden encoder $enc"; done
filters="$("$ffmpeg" -hide_banner -filters)"
for f in subtitles ass; do grep -qE "^ [A-Z.]{2,3} $f " <<<"$filters" || fail "missing filter $f"; done
decoders="$("$ffmpeg" -hide_banner -decoders)"
for d in libdav1d h264 hevc aac; do grep -qE "^ [A-Z.]{6} $d " <<<"$decoders" || fail "missing decoder $d"; done
pass "encoders: $required; no libopenh264/libx264/libx265; subtitles+ass; libdav1d/h264/hevc/aac"

# 4. CPU encoder path (a): crop/scale/burn-in to raw yuv420p on a pipe, exact frame size.
frame=$((1080 * 1920 * 3 / 2))
raw() {
	"$ffmpeg" -hide_banner -loglevel error -f lavfi -i "testsrc2=size=1080x1920:rate=30:duration=1" \
		-frames:v 3 "$@" -pix_fmt yuv420p -f rawvideo -
}
# Relative paths: the subtitles filter's option syntax does not survive Windows drive letters.
(cd "$root/test" && raw -vf "subtitles=caption.ass:fontsdir=fonts") > "$tmp/caption.yuv"
raw > "$tmp/plain.yuv"
size="$(wc -c < "$tmp/caption.yuv" | tr -d ' ')"
[ "$size" -eq $((3 * frame)) ] || fail "raw pipe gave $size bytes, expected $((3 * frame))"
cmp -s "$tmp/caption.yuv" "$tmp/plain.yuv" && fail "caption was not burned in (frames identical)"
pass "raw pipe: 3 frames x $frame bytes, caption burned in"

# 4. CPU encoder path (b): mux an Annex B H.264 stream with AAC audio, video copied.
[ -f "$fixtures/sample.h264" ] || fail "missing $fixtures/sample.h264 (run test/make-fixtures.sh)"
cp "$fixtures/sample.h264" "$tmp/in.h264"
(cd "$tmp" && "$ffmpeg" -hide_banner -loglevel error -framerate 30 -i in.h264 \
	-f lavfi -i "sine=frequency=440:duration=2" -map 0:v -map 1:a -c:v copy -c:a aac out.mp4)
# No -shortest: raw Annex B has no timestamps, and -shortest then drops the audio entirely.
streams="$("$ffprobe" -v error -show_entries stream=codec_name -of csv=p=0 "$tmp/out.mp4" | tr -d '\r' | tr '\n' ' ')"
[ "$streams" = "h264 aac " ] || fail "mux produced streams: $streams"
pass "mux: Annex B H.264 + AAC -> MP4 (-c:v copy)"

# 5. Size budget (ffmpeg + ffprobe).
total=$(( $(wc -c < "$ffmpeg") + $(wc -c < "$ffprobe") ))
[ "$total" -le $((80 * 1024 * 1024)) ] || fail "ffmpeg+ffprobe = $total bytes, over 80 MiB"
pass "size: $((total / 1024 / 1024)) MiB (ffmpeg+ffprobe)"
