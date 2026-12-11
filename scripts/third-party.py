#!/usr/bin/env python3
"""Write THIRD_PARTY.json: every source compiled into the binaries, with its licence text.

Usage: third-party.py <versions.env> <sources-dir> <out.json>
Build tools (TOOLS in versions.env) are not listed: they never end up in the binaries.
"""
import itertools
import json
import re
import sys
import tarfile
from pathlib import Path

NAMES = {
    "FFMPEG": "FFmpeg", "LIBASS": "libass", "FREETYPE": "FreeType", "HARFBUZZ": "HarfBuzz",
    "FRIBIDI": "GNU FriBidi", "FONTCONFIG": "Fontconfig", "EXPAT": "Expat", "DAV1D": "dav1d",
    "ZLIB": "zlib", "NVCODEC": "nv-codec-headers", "AMF": "AMD AMF headers", "LIBVPL": "Intel VPL",
}


def load_env(path):
    env = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = re.match(r"^([A-Z0-9_]+)=(.*)$", line)
        if m:
            env[m[1]] = m[2].strip().strip('"')
    return env


def license_text(tarball, member):
    with tarfile.open(tarball) as tar:
        for info in tar.getmembers():
            # Members sit under one top-level directory whose name varies (e.g. amf-headers-v1.5.3/).
            if info.isfile() and info.name.split("/", 1)[-1] == member:
                text = tar.extractfile(info).read().decode("utf-8")
                break
        else:
            sys.exit(f"{tarball.name}: no {member}")
    if member.endswith(".h"):  # header-only SDK: the licence is the file's opening comment
        if text.startswith("/*"):
            text = text[: text.index("*/") + 2]
        else:
            text = "\n".join(itertools.takewhile(lambda l: l.startswith("//"), text.splitlines()))
    text = text.strip()
    if not re.search(r"licen[cs]e|copyright|permission", text, re.I):
        sys.exit(f"{tarball.name}: {member} does not look like a licence")
    return text + "\n"


def main(env_path, sources_dir, out_path):
    env = load_env(env_path)
    packages = []
    for name in env["SOURCES"].split():
        tarball = Path(sources_dir) / env.get(f"{name}_FILE", env[f"{name}_URL"].rsplit("/", 1)[-1])
        fpr = env.get(f"{name}_GPG_FPR")
        packages.append({
            "name": NAMES[name],
            "version": env[f"{name}_VERSION"],
            "license": env[f"{name}_LICENSE"],
            "url": env[f"{name}_URL"],
            "sha256": env[f"{name}_SHA256"],
            "verification": "gpg" if fpr else "sha256",
            **({"signer": fpr} if fpr else {}),
            "license_text": license_text(tarball, env[f"{name}_LICENSE_FILE"]),
        })
    Path(out_path).write_text(json.dumps({"packages": packages}, indent=2, ensure_ascii=False) + "\n",
                              encoding="utf-8")
    print(f"ok      THIRD_PARTY.json: {len(packages)} packages")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
