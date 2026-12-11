# Reads the system font configuration (/etc/fonts) at run time. Installed through a staging
# directory so its config files are not written to the build machine's /etc.
build_dep() {
	unpack FONTCONFIG
	meson setup _build --prefix="$PREFIX" --libdir=lib --buildtype=release \
		--default-library=static -Db_staticpic=true --wrap-mode=nodownload \
		--sysconfdir=/etc --localstatedir=/var -Ddoc=disabled -Dtests=disabled \
		-Dtools=disabled -Dcache-build=disabled -Dnls=disabled -Dxml-backend=expat
	ninja -C _build -j "$JOBS"
	meson install -C _build --no-rebuild --destdir "$PWD/_stage"
	cp -a "$PWD/_stage$PREFIX/." "$PREFIX/"
}
