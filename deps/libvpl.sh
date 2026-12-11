# Static dispatcher: the Intel runtime is loaded at run time.
build_dep() {
	unpack LIBVPL
	cmake -B _build $CMAKE_CROSS -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
		-DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
		-DBUILD_SHARED_LIBS=OFF -DBUILD_TESTS=OFF -DBUILD_EXAMPLES=OFF -DINSTALL_EXAMPLES=OFF \
		-DBUILD_TOOLS=OFF -DENABLE_WARNING_AS_ERRORS=OFF
	cmake --build _build -j "$JOBS"
	cmake --install _build
}
