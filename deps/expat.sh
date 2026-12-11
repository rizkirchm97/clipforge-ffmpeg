build_dep() {
	unpack EXPAT
	./configure --prefix="$PREFIX" --disable-shared --enable-static \
		--without-docbook --without-examples --without-tests --without-xmlwf
	make -j "$JOBS" install
}
