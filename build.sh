#!/usr/bin/env bash
# Build LGPL-only ffmpeg + ffprobe for one target from the pinned sources.
# Usage: ./build.sh <target>    target: linux-x64 | windows-x64 (macos-arm64, macos-x64 follow)
# Output: dist/<target>/{ffmpeg,ffprobe}-<triple>[.exe] and buildconf-<target>.txt
set -euo pipefail
# Needs bash >= 4 (macOS: Homebrew bash, not /bin/bash 3.2).

target="${1:?usage: build.sh <target>}"
root="$(cd "$(dirname "$0")" && pwd)"
. "$root/versions.env"

work="$root/build/$target"
export PREFIX="$work/prefix"
export JOBS="${JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu)}"
export TARGET_OS
# Cross-compilation hooks for deps/*.sh (empty for native builds).
export CONFIGURE_HOST="" CMAKE_CROSS="" MESON_CROSS=""
cflags="-O2"

case "$target" in
	linux-x64)
		TARGET_OS=linux
		triple=x86_64-unknown-linux-gnu
		exe=""
		strip=strip
		cflags="$cflags -fPIC"
		libs="ZLIB EXPAT FREETYPE FRIBIDI HARFBUZZ FONTCONFIG LIBASS DAV1D NVCODEC LIBVPL"
		os_flags="--enable-ffnvcodec --enable-nvenc --enable-nvdec --enable-vaapi --enable-libvpl --enable-libfontconfig"
		# C++ (HarfBuzz, libvpl) is linked statically so the binary only needs glibc, libva and libdrm.
		extra_ldflags="-static-libstdc++ -static-libgcc"
		extra_libs="-lstdc++ -lm -lpthread -ldl"
		ffmpeg_cross=""
		# The only system libraries ffmpeg may see (linked dynamically, provided by the user's OS).
		os_pc_modules="libva libva-drm libdrm"
		;;
	windows-x64)
		TARGET_OS=windows
		# Tauri's externalBin looks for the MSVC triple; the binary itself is built with mingw-w64.
		triple=x86_64-pc-windows-msvc
		exe=.exe
		host=x86_64-w64-mingw32
		export CC=$host-gcc-posix CXX=$host-g++-posix AR=$host-ar RANLIB=$host-ranlib \
			NM=$host-nm STRIP=$host-strip WINDRES=$host-windres
		strip=$STRIP
		# Windows 10 is the minimum (PRD NFR-5).
		cflags="$cflags -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00"
		libs="ZLIB FREETYPE FRIBIDI HARFBUZZ LIBASS DAV1D NVCODEC AMF LIBVPL"
		os_flags="--enable-ffnvcodec --enable-nvenc --enable-nvdec --enable-amf --enable-libvpl --enable-mediafoundation --enable-d3d11va --enable-dxva2"
		# Fully static: no libgcc, libstdc++ or winpthread DLLs next to the exe.
		extra_ldflags="-static"
		extra_libs="-lstdc++"
		ffmpeg_cross="--arch=x86_64 --target-os=mingw32 --enable-cross-compile --cross-prefix=$host- --cc=$CC --cxx=$CXX --pkg-config=pkg-config"
		CONFIGURE_HOST="--host=$host"
		CMAKE_CROSS="-DCMAKE_SYSTEM_NAME=Windows -DCMAKE_C_COMPILER=$CC -DCMAKE_CXX_COMPILER=$CXX -DCMAKE_RC_COMPILER=$WINDRES -DCMAKE_FIND_ROOT_PATH=$PREFIX"
		os_pc_modules=""
		;;
	macos-arm64 | macos-x64)
		TARGET_OS=macos
		arch=${target#macos-}
		[ "$arch" = x64 ] && arch=x86_64
		triple=$arch-apple-darwin
		[ "$arch" = arm64 ] && triple=aarch64-apple-darwin
		exe=""
		strip="strip"
		export MACOSX_DEPLOYMENT_TARGET=12.0
		export CC="clang -arch $arch" CXX="clang++ -arch $arch"
		cflags="$cflags -arch $arch -mmacosx-version-min=12.0"
		# libass uses CoreText for system fonts, so no Fontconfig/Expat.
		libs="ZLIB FREETYPE FRIBIDI HARFBUZZ LIBASS DAV1D"
		os_flags="--enable-videotoolbox --enable-audiotoolbox --enable-coreimage --enable-appkit"
		extra_ldflags="-arch $arch -mmacosx-version-min=12.0"
		extra_libs="-lc++"
		ffmpeg_cross="--arch=$arch --cc=clang --cxx=clang++"
		host_arch="$(uname -m)"
		if [ "$host_arch" != "$arch" ]; then
			ffmpeg_cross="$ffmpeg_cross --enable-cross-compile --target-os=darwin"
			CONFIGURE_HOST="--host=$arch-apple-darwin"
			CMAKE_CROSS="-DCMAKE_OSX_ARCHITECTURES=$arch"
		fi
		os_pc_modules=""
		;;
	*)
		echo "unknown target: $target" >&2
		exit 2
		;;
esac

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
export CFLAGS="$cflags -I$PREFIX/include"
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

if [ "$TARGET_OS" = macos ] && [ -n "$CONFIGURE_HOST" ]; then
	MESON_CROSS="$work/meson-cross.ini"
	cat > "$MESON_CROSS" <<-EOF
		[binaries]
		c = ['clang', '-arch', '$arch']
		cpp = ['clang++', '-arch', '$arch']
		ar = 'ar'
		strip = 'strip'
		nasm = 'nasm'
		pkg-config = 'pkg-config'

		[built-in options]
		c_args = [$(printf "'%s', " $CFLAGS)]
		cpp_args = [$(printf "'%s', " $CXXFLAGS)]
		c_link_args = ['-arch', '$arch', '-mmacosx-version-min=12.0']
		cpp_link_args = ['-arch', '$arch', '-mmacosx-version-min=12.0']

		[host_machine]
		system = 'darwin'
		cpu_family = 'x86_64'
		cpu = 'x86_64'
		endian = 'little'
	EOF
fi
if [ "$TARGET_OS" = windows ]; then
	MESON_CROSS="$work/meson-cross.ini"
	cat > "$MESON_CROSS" <<-EOF
		[binaries]
		c = '$CC'
		cpp = '$CXX'
		ar = '$AR'
		strip = '$STRIP'
		windres = '$WINDRES'
		pkg-config = 'pkg-config'

		[built-in options]
		c_args = [$(printf "'%s', " $CFLAGS)]
		cpp_args = [$(printf "'%s', " $CXXFLAGS)]
		c_link_args = ['-static']
		cpp_link_args = ['-static']

		[host_machine]
		system = 'windows'
		cpu_family = 'x86_64'
		cpu = 'x86_64'
		endian = 'little'
	EOF
fi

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
		--default-library=static -Db_staticpic=true --wrap-mode=nodownload \
		${MESON_CROSS:+--cross-file "$MESON_CROSS"} "$@"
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
# shellcheck disable=SC2086
./configure \
	--prefix="$PREFIX" \
	$ffmpeg_cross \
	--pkg-config-flags=--static \
	--extra-cflags="$CFLAGS" \
	--extra-ldflags="-L$PREFIX/lib $extra_ldflags" \
	--extra-libs="$extra_libs" \
	--disable-autodetect --disable-gpl --disable-nonfree --disable-network \
	--disable-doc --disable-ffplay --disable-debug --disable-devices --enable-indev=lavfi \
	--enable-static --disable-shared \
	--enable-libass --enable-libfreetype --enable-libharfbuzz --enable-libfribidi \
	--enable-libdav1d --enable-zlib \
	$os_flags > "$work/ffmpeg-configure.log" 2>&1 || {
	tail -n 40 ffbuild/config.log >&2 2>/dev/null || true
	tail -n 20 "$work/ffmpeg-configure.log" >&2
	exit 1
}
make -j "$JOBS" > "$work/ffmpeg-make.log" 2>&1 || {
	tail -n 60 "$work/ffmpeg-make.log" >&2
	exit 1
}

dist="$root/dist/$target"
rm -rf "$dist" && mkdir -p "$dist"
for prog in ffmpeg ffprobe; do
	"$strip" -o "$dist/$prog-$triple$exe" "$prog$exe"
done
# From config.h, so it also works when the binary cannot run on the build machine.
sed -n 's/^#define FFMPEG_CONFIGURATION "\(.*\)"$/\1/p' config.h | sed 's/\\"/"/g' > "$dist/buildconf-$target.txt"
ls -l "$dist"
