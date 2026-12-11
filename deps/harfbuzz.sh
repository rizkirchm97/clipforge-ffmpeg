build_dep() {
	unpack HARFBUZZ
	meson_static -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled -Dcairo=disabled \
		-Dicu=disabled -Dgraphite2=disabled -Dchafa=disabled -Dtests=disabled \
		-Ddocs=disabled -Dutilities=disabled -Dintrospection=disabled \
		-Dgdi=disabled -Ddirectwrite=disabled -Dcoretext=disabled
}
