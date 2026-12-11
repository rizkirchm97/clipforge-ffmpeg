#!/usr/bin/env python3
"""Print the DLLs a Windows PE executable imports (normal and delay-load), one per line.

Standard library only, so verify.sh can run it on any OS without binutils.
Usage: pe-imports.py <file.exe>
"""
import struct
import sys


def imports(path):
    data = open(path, "rb").read()
    if data[:2] != b"MZ":
        raise ValueError("not a PE file")
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe : pe + 4] != b"PE\0\0":
        raise ValueError("missing PE signature")
    sections, opt_size = struct.unpack_from("<H12xH", data, pe + 6)
    opt = pe + 24
    if struct.unpack_from("<H", data, opt)[0] != 0x20B:
        raise ValueError("not a PE32+ (64-bit) image")
    dirs = opt + 112  # data directories in a PE32+ optional header

    table = []
    for i in range(sections):
        s = opt + opt_size + 40 * i
        vsize, va, rsize, raw = struct.unpack_from("<4I", data, s + 8)
        table.append((va, max(vsize, rsize), raw))

    def offset(rva):
        for va, size, raw in table:
            if va <= rva < va + size:
                return raw + rva - va
        raise ValueError(f"RVA {rva:#x} outside all sections")

    def cstr(rva):
        o = offset(rva)
        return data[o : data.index(b"\0", o)].decode("ascii")

    names = []
    # (directory index, descriptor size, offset of the name RVA inside a descriptor)
    for index, size, name_at in ((1, 20, 12), (13, 32, 4)):
        rva = struct.unpack_from("<I", data, dirs + 8 * index)[0]
        if not rva:
            continue
        o = offset(rva)
        while True:
            entry = data[o : o + size]
            if entry == b"\0" * size:
                break
            names.append(cstr(struct.unpack_from("<I", entry, name_at)[0]))
            o += size
    return names


if __name__ == "__main__":
    for name in imports(sys.argv[1]):
        print(name)
