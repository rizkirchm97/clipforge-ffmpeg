build_dep() {
	unpack ZLIB
	./configure --prefix="$PREFIX" --static
	make -j "$JOBS" install
}
