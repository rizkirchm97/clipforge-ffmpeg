# Font providers: Fontconfig on Linux, DirectWrite on Windows, CoreText on macOS.
build_dep() {
	unpack LIBASS
	./configure --prefix="$PREFIX" $CONFIGURE_HOST --disable-shared --enable-static \
		--disable-libunibreak --disable-require-system-font-provider
	make -j "$JOBS" install
}
