# Headers only: ffmpeg loads the NVIDIA driver at run time.
build_dep() {
	unpack NVCODEC
	make PREFIX="$PREFIX" install
}
