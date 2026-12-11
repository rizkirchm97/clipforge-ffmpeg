# Headers only: ffmpeg loads the AMD runtime (amfrt64.dll) at run time.
build_dep() {
	unpack AMF
	mkdir -p "$PREFIX/include"
	rm -rf "$PREFIX/include/AMF" && cp -r AMF "$PREFIX/include/AMF"
}
