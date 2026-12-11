# FreeType is dual FTL/GPLv2; distributed here under the FTL. Optional codecs off so nothing
# from the build machine (libpng, bzip2, brotli, Apple libhvf: absent before macOS 14) is linked.
build_dep() {
	unpack FREETYPE
	meson_static -Dzlib=enabled -Dpng=disabled -Dbzip2=disabled -Dbrotli=disabled -Dhvf=disabled \
		-Dharfbuzz=disabled -Dtests=disabled
}
