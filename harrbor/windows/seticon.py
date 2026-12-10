#!/usr/bin/env python3
"""Harrbor for Windows (kit 2.18.13): puts Harrbor's icon into the engine's firefox.exe.

Windows takes the taskbar and Alt+Tab icon of Harrbor's windows from firefox.exe itself; the engine no longer reads
an icon file for its windows. This swaps every icon picture inside firefox.exe for Harrbor's (PNG pictures of the
same sizes, written in place, so nothing else in the file moves) and drops Mozilla's signature, which no longer
matches the changed file.

    seticon.py <firefox.exe> <icon.svg>        (needs rsvg-convert; run by harrbor/build.sh)
"""
import os
import struct
import subprocess
import sys
import tempfile

RT_ICON, RT_GROUP_ICON = 3, 14


def main(exe, svg):
    with open(exe, "rb") as f:
        b = bytearray(f.read())
    pe = struct.unpack_from("<I", b, 0x3C)[0]
    if b[pe:pe + 4] != b"PE\0\0":
        sys.exit("not a Windows program: " + exe)
    nsec, optsize = struct.unpack_from("<H", b, pe + 6)[0], struct.unpack_from("<H", b, pe + 20)[0]
    opt = pe + 24
    magic = struct.unpack_from("<H", b, opt)[0]
    dd = opt + (112 if magic == 0x20B else 96)            # data directories (PE32+ or PE32)
    res_rva, res_size = struct.unpack_from("<II", b, dd + 2 * 8)
    secs = []
    for i in range(nsec):
        s = opt + optsize + i * 40
        vsize, va, rsize, raw = struct.unpack_from("<IIII", b, s + 8)
        secs.append((va, max(vsize, rsize), raw))

    def off(rva):
        for va, size, raw in secs:
            if va <= rva < va + size:
                return rva - va + raw
        raise ValueError("address outside the file: %x" % rva)

    base = off(res_rva)

    def entries(dir_off):
        named, ids = struct.unpack_from("<HH", b, dir_off + 12)
        for i in range(named + ids):
            name, target = struct.unpack_from("<II", b, dir_off + 16 + i * 8)
            yield name, target

    def leaves(type_id):
        out = {}
        for name, target in entries(base):
            if name != type_id or not target & 0x80000000:
                continue
            for rid, t2 in entries(base + (target & 0x7FFFFFFF)):
                if not t2 & 0x80000000:
                    continue
                for _lang, t3 in entries(base + (t2 & 0x7FFFFFFF)):
                    if t3 & 0x80000000:
                        continue
                    de = base + t3                            # IMAGE_RESOURCE_DATA_ENTRY
                    rva, size = struct.unpack_from("<II", b, de)
                    out.setdefault(rid, []).append((de, off(rva), size))
        return out

    icons, groups = leaves(RT_ICON), leaves(RT_GROUP_ICON)
    if not icons or not groups:
        sys.exit("no icons found in " + exe)
    tmp = tempfile.mkdtemp()
    pngs = {}

    def png(px):
        if px not in pngs:
            p = os.path.join(tmp, "%d.png" % px)
            subprocess.check_call(["rsvg-convert", "-w", str(px), "-h", str(px), svg, "-o", p])
            with open(p, "rb") as f:
                pngs[px] = f.read()
        return pngs[px]

    done = skipped = 0
    for _gid, places in groups.items():
        for _de, goff, _gsize in places:
            count = struct.unpack_from("<H", b, goff + 4)[0]
            for i in range(count):
                e = goff + 6 + i * 14
                w, h = b[e], b[e + 1]
                iid = struct.unpack_from("<H", b, e + 12)[0]
                px = w or 256
                data = png(px) if w == h else None
                for de, ioff, isize in icons.get(iid, []):
                    if data is None or len(data) > isize:
                        skipped += 1
                        continue
                    b[ioff:ioff + isize] = data + b"\0" * (isize - len(data))
                    struct.pack_into("<I", b, de + 4, len(data))
                    struct.pack_into("<BBBBHHI", b, e, w, h, 0, 0, 1, 32, len(data))
                    done += 1
    # the signature covered the old pictures: take it off (an unsigned file runs the same)
    struct.pack_into("<II", b, dd + 4 * 8, 0, 0)
    with open(exe, "wb") as f:
        f.write(b)
    print("seticon: %d icon pictures replaced, %d kept" % (done, skipped))
    if not done:
        sys.exit(1)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
