# clipforge-ffmpeg

Reproducible **LGPL-only** builds of [FFmpeg](https://ffmpeg.org) used as a sidecar by the ClipForge desktop app, plus everything needed to rebuild them.

## What is built

- FFmpeg 9.0.3 (`ffmpeg` and `ffprobe`) for Windows x64, macOS arm64, macOS x86_64 and Linux x64.
- Configured **without** `--enable-gpl`, `--enable-version3` or `--enable-nonfree`, with network protocols disabled.
- No GPL encoders (`libx264`, `libx265`) and no OpenH264.
- Statically linked, permissively licensed dependencies: libass, FreeType (FTL), HarfBuzz, FriBidi, dav1d, zlib, libvpl, plus Fontconfig and Expat on Linux.
- Hardware encoders are loaded at run time from the user's drivers (NVENC, AMF, Quick Sync, Media Foundation, VideoToolbox, VA-API).

Exact versions, official download URLs and SHA256 checksums are in [`versions.env`](versions.env).

## Licenses

- The build scripts in this repository: BSD-2-Clause, see [`LICENSE`](LICENSE).
- The resulting FFmpeg binaries: **GNU LGPL v2.1 or later**. Each release lists every component and its license in `THIRD_PARTY.json`.
- `test/fonts/PlusJakartaSans-ExtraBold.ttf`: SIL Open Font License 1.1, see [`test/OFL-PlusJakartaSans.txt`](test/OFL-PlusJakartaSans.txt).

## Source code offer (LGPL)

Every GitHub Release of this repository includes `sources.tar.xz`: the exact upstream source tarballs, these scripts and the configuration used for that release. You can rebuild the binaries with it and replace the FFmpeg binaries shipped with ClipForge with your own build.

## Rebuild

```sh
scripts/fetch-sources.sh        # downloads every source and verifies its SHA256
scripts/verify-signatures.sh    # checks upstream GPG signatures (FFmpeg, libass, FreeType, Expat, zlib)
./build.sh <target>             # linux-x64 | windows-x64 | macos-arm64 | macos-x64 -> dist/<target>/
./verify.sh dist/<target> <fixtures-dir>
```

Signer keys are in [`keys/`](keys); each is pinned by its fingerprint in `versions.env`. Sources whose authors publish no signature are pinned by SHA256 only (`THIRD_PARTY.json` records which).

## Checking a release

```sh
sha256sum -c SHA256SUMS
gh attestation verify ffmpeg-x86_64-unknown-linux-gnu -R rizkirchm97/clipforge-ffmpeg
```

The attestation proves the file was built by this repository's workflow from a specific commit.
