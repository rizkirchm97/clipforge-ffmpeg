build_dep() {
	unpack ZLIB
	if [ "$TARGET_OS" = windows ]; then
		make -f win32/Makefile.gcc PREFIX="${CC%gcc-posix}" CC="$CC" AR="$AR" RC="$WINDRES" \
			LOC="$CFLAGS" BINARY_PATH="$PREFIX/bin" INCLUDE_PATH="$PREFIX/include" \
			LIBRARY_PATH="$PREFIX/lib" -j "$JOBS" install
		# win32/Makefile.gcc installs no zlib.pc.
		mkdir -p "$PREFIX/lib/pkgconfig"
		printf 'prefix=%s\nlibdir=${prefix}/lib\nincludedir=${prefix}/include\n\nName: zlib\nDescription: zlib\nVersion: %s\nLibs: -L${libdir} -lz\nCflags: -I${includedir}\n' \
			"$PREFIX" "$ZLIB_VERSION" > "$PREFIX/lib/pkgconfig/zlib.pc"
	else
		./configure --prefix="$PREFIX" --static
		make -j "$JOBS" install
	fi
}
