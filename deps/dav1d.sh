build_dep() {
	unpack DAV1D
	meson_static -Denable_tools=false -Denable_tests=false -Denable_docs=false
}
