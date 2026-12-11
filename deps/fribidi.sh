build_dep() {
	unpack FRIBIDI
	meson_static -Ddocs=false -Dbin=false -Dtests=false
}
