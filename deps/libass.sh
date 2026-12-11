build_dep() {
	unpack LIBASS
	./configure --prefix="$PREFIX" --disable-shared --enable-static --disable-libunibreak \
		--disable-require-system-font-provider
	make -j "$JOBS" install
}
