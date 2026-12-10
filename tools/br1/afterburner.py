"""Unpack an Afterburner-compressed Director file (.dcr/.cct, FGDC) into its chunks (developer tool).

    python tools/br1/afterburner.py FILE OUTDIR

Writes every resource as OUTDIR/<id>_<fourcc>.bin and prints the list.
"""
import os, struct, sys, zlib


class R:
    def __init__(self, data, pos=0, le=True):
        self.d, self.p, self.le = data, pos, le

    def u32(self):
        v = struct.unpack_from("<I" if self.le else ">I", self.d, self.p)[0]; self.p += 4; return v

    def tag(self):
        t = self.d[self.p:self.p + 4]; self.p += 4
        return (t[::-1] if self.le else t).decode("latin1")

    def var(self):
        v = 0
        while True:
            b = self.d[self.p]; self.p += 1
            v = (v << 7) | (b & 0x7F)
            if not b & 0x80:
                return v

    def raw(self, n):
        b = self.d[self.p:self.p + n]; self.p += n; return b

    def pstr(self):
        n = self.d[self.p]; self.p += 1
        return self.raw(n).decode("latin1")


def unpack(path):
    d = open(path, "rb").read()
    le = d[:4] == b"XFIR"
    r = R(d, 0, le)
    r.tag(); r.u32(); codec = r.tag()
    assert codec in ("FGDC", "FGDM"), codec
    # Fver
    assert r.tag() == "Fver"; n = r.var(); end = r.p + n
    r.p = end
    # Fcdr (compression types)
    assert r.tag() == "Fcdr"; n = r.var(); r.raw(n)
    # ABMP (resource map, zlib)
    assert r.tag() == "ABMP"; n = r.var(); start = r.p
    r.var()  # compression type
    r.var()  # uncompressed length
    m = R(zlib.decompress(r.d[r.p:start + n]), 0, le)
    r.p = start + n
    m.var(); m.var()
    count = m.var()
    res = []
    for _ in range(count):
        rid = m.var(); off = m.var(); clen = m.var(); ulen = m.var(); comp = m.var()
        tag = m.tag()
        res.append((rid, off, clen, ulen, comp, tag))
    # FGEI: initial load segment
    assert r.tag() == "FGEI"; r.var()
    base = r.p
    ils = {}
    for rid, off, clen, ulen, comp, tag in res:
        if rid == 2:
            body = zlib.decompress(d[base + off:base + off + clen])
            q = R(body, 0, le)
            while q.p < len(body):
                i = q.var(); size = res_by(res, i)[3]
                ils[i] = q.raw(size)
    out = {}
    for rid, off, clen, ulen, comp, tag in res:
        if rid == 2:
            continue
        if rid in ils:
            out[rid] = (tag, ils[rid]); continue
        blob = d[base + off:base + off + clen]
        if clen != ulen:
            try:
                blob = zlib.decompress(blob)
            except zlib.error:
                pass
        out[rid] = (tag, blob)
    return out, le


def res_by(res, rid):
    return next(x for x in res if x[0] == rid)


if __name__ == "__main__":
    out, le = unpack(sys.argv[1])
    os.makedirs(sys.argv[2], exist_ok=True)
    from collections import Counter
    for rid, (tag, blob) in out.items():
        open(os.path.join(sys.argv[2], "%05d_%s.bin" % (rid, tag.strip().replace("*", "_"))), "wb").write(blob)
    print(len(out), "chunks", Counter(t for t, _ in out.values()).most_common())
