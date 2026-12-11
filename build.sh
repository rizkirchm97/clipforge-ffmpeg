#!/usr/bin/env bash
# Build LGPL-only ffmpeg + ffprobe for one target from the pinned sources.
# Usage: ./build.sh <target>    target: linux-x64 (windows-x64, macos-arm64, macos-x64 follow)
# Output: dist/<target>/{ffmpeg,ffprobe}-<triple>[.exe] and buildconf-<target>.txt
set -euo pipefail

target="${1:?usage: build.sh <target>}"
root="$(cd "$(dirname "$0")" && pwd)"
. "$root/versions.env"

case "$target" in
	linux-x64)
		triple=x86_64-unknown-linux-gnu
		libs="ZLIB EXPAT FREETYPE FRIBIDI HARFBUZZ FONTCONFIG LIBASS DAV1D NVCODEC LIBVPL"
		os_flags="--enable-ffnvcodec --enable-nvenc --enable-nvdec --enable-vaapi --enable-libvpl --enable-libfontconfig"
		# C++ (HarfBuzz, libvpl) is linked statically so the binary only needs glibc, libva and libdrm.
		extra_ldflags="-static-libstdc++ -static-libgcc"
		extra_libs="-lstdc++ -lm -lpthread -ldl"
		# The only system libraries ffmpeg may see (linked dynamically, provided by the user's OS).
		os_pc_modules="libva libva-drm libdrm"
		;;
	*)
		echo "unknown target: $target" >&2
		exit 2
		;;
esac

work="$root/build/$target"
export PREFIX="$work/prefix"
export JOBS="${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}"
# pkg-config sees our prefix plus a folder holding only the allowed OS modules, never the
# build machine's other libraries.
os_pc="$work/os-pkgconfig"
rm -rf "$os_pc" && mkdir -p "$os_pc"
for mod in ${os_pc_modules:-}; do
	cp "$(pkg-config --variable=pcfiledir "$mod")/$mod.pc" "$os_pc/" || {
		echo "missing OS package for $mod (Linux: libva-dev, libdrm-dev)" >&2
		exit 1
	}
done
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig:$os_pc"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
# Static, position-independent objects for every dependency.
export CFLAGS="-O2 -fPIC -I$PREFIX/include"
export CXXFLAGS="$CFLAGS"
export LDFLAGS="-L$PREFIX/lib"
mkdir -p "$work/src" "$PREFIX"

"$root/scripts/fetch-sources.sh"

# Pinned Meson, run from its verified wheel, first on PATH.
rm -rf "$work/tools" && mkdir -p "$work/tools/bin" "$work/tools/meson"
(cd "$work/tools/meson" && python3 -m zipfile -e "$root/sources/$(basename "$MESON_URL")" .)
# A real script file: Meson re-runs itself through sys.argv[0].
printf '#!/usr/bin/env python3\nimport sys\nsys.path.insert(0, "%s")\nfrom mesonbuild.mesonmain import main\nsys.exit(main())\n' \
	"$work/tools/meson" > "$work/tools/bin/meson"
chmod +x "$work/tools/bin/meson"
export PATH="$work/tools/bin:$PATH"
echo "meson $(meson --version)"

# unpack <NAME>: extract the pinned tarball into $work/src/<name> and cd into it.
unpack() {
	local name="$1" url_var="${1}_URL" file_var="${1}_FILE"
	local file="$root/sources/${!file_var:-$(basename "${!url_var}")}"
	local dir="$work/src/${name,,}"
	rm -rf "$dir" && mkdir -p "$dir"
	tar -xf "$file" -C "$dir" --strip-components=1
	cd "$dir"
}

# meson_static: configure + install a meson project into $PREFIX as a static library.
meson_static() {
	meson setup _build --prefix="$PREFIX" --libdir=lib --buildtype=release \
		--default-library=static -Db_staticpic=true --wrap-mode=nodownload "$@"
	ninja -C _build -j "$JOBS" install
}

for lib in $libs; do
	# Rebuilds only what is missing; remove build/<target> for a clean build (CI always starts clean).
	if [ -f "$work/${lib,,}.done" ]; then echo "=== $lib (done)"; continue; fi
	echo "=== $lib"
	. "$root/deps/${lib,,}.sh"
	(build_dep) > "$work/${lib,,}.log" 2>&1 || {
		tail -n 60 "$work/${lib,,}.log" >&2
		echo "FAIL $lib (full log: $work/${lib,,}.log)" >&2
		exit 1
	}
	touch "$work/${lib,,}.done"
done

echo "=== FFMPEG"
unpack FFMPEG
./configure \
	--prefix="$PREFIX" \
	--pkg-config-flags=--static \
	--extra-cflags="-I$PREFIX/include" \
	--extra-ldflags="-L$PREFIX/lib $extra_ldflags" \
	--extra-libs="$extra_libs" \
	--disable-autodetect --disable-gpl --disable-nonfree --disable-network \
	--disable-doc --disable-ffplay --disable-debug --disable-devices --enable-indev=lavfi \
	--enable-static --disable-shared \
	--enable-libass --enable-libfreetype --enable-libharfbuzz --enable-libfribidi \
	--enable-libdav1d --enable-zlib \
	$os_flags > "$work/ffmpeg-configure.log" 2>&1 || {
	tail -n 40 ffbuild/config.log >&2
	exit 1
}
make -j "$JOBS" > "$work/ffmpeg-make.log" 2>&1 || {
	tail -n 60 "$work/ffmpeg-make.log" >&2
	exit 1
}

dist="$root/dist/$target"
rm -rf "$dist" && mkdir -p "$dist"
for prog in ffmpeg ffprobe; do
	strip -o "$dist/$prog-$triple" "$prog"
done
"$dist/ffmpeg-$triple" -hide_banner -buildconf > "$dist/buildconf-$target.txt"
ls -l "$dist"
