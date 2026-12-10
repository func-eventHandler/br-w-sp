"""Finds places where the sea shows through the City / Industrial hill from above (developer tool).

    python tools/roam_merge/hole_scan.py

Drops a dense grid of vertical rays over the hill and lists every patch without ground that has
ground close by on both sides. Unlike seam_check.py it looks at the finished surface, so it does not
care how edges are welded; cracks narrower than the grid show up as a dotted line of hits.
"""
import os
import sys
import numpy as np
from scipy import ndimage

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SKIP = ("Waves", "InvisibleWall", "Transparent", "Pool")
X, Z = (60.0, 300.0), (-2350.0, -470.0)
RES = 0.2
MIN_Y = 2.0
REACH = 3.0      # widest hole reported, metres on each side


def height_map(tiles=("City", "Industrial", "Filler")):
    w, h = int((X[1] - X[0]) / RES), int((Z[1] - Z[0]) / RES)
    top = np.full((h, w), -np.inf, np.float32)
    for tile in tiles:
        for p in glbio.read(os.path.join(ROOT, "worlds", "geometry", "Roam%s.glb" % tile)):
            if p.mesh.endswith("Sea") or any(s in p.mesh for s in SKIP):
                continue
            T = p.attrs["POSITION"][p.indices]
            lo, hi = T.min(1), T.max(1)
            T = T[(hi[:, 0] > X[0]) & (lo[:, 0] < X[1]) & (hi[:, 2] > Z[0]) & (lo[:, 2] < Z[1]) & (hi[:, 1] > MIN_Y)]
            for a, b, c in T:
                d = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
                if abs(d) < 1e-9:
                    continue
                xs, zs = [v[0] for v in (a, b, c)], [v[2] for v in (a, b, c)]
                i0 = max(0, int(np.ceil((min(xs) - X[0]) / RES - 0.5)))
                i1 = min(w - 1, int(np.floor((max(xs) - X[0]) / RES - 0.5)))
                j0 = max(0, int(np.ceil((min(zs) - Z[0]) / RES - 0.5)))
                j1 = min(h - 1, int(np.floor((max(zs) - Z[0]) / RES - 0.5)))
                if i1 < i0 or j1 < j0:
                    continue
                gx, gz = np.meshgrid(X[0] + (np.arange(i0, i1 + 1) + 0.5) * RES, Z[0] + (np.arange(j0, j1 + 1) + 0.5) * RES)
                u = ((b[2] - c[2]) * (gx - c[0]) + (c[0] - b[0]) * (gz - c[2])) / d
                v = ((c[2] - a[2]) * (gx - c[0]) + (a[0] - c[0]) * (gz - c[2])) / d
                e = 1e-6
                y = np.where((u >= -e) & (v >= -e) & (u + v <= 1 + e), u * a[1] + v * b[1] + (1 - u - v) * c[1], -np.inf)
                cells = top[j0:j1 + 1, i0:i1 + 1]
                np.maximum(cells, y, out=cells)
    return top


def holes(top):
    ground = top > MIN_Y
    k = int(REACH / RES)
    pad = np.pad(ground, k)
    closed = ndimage.binary_closing(pad, np.ones((3, 3)), iterations=k)[k:-k, k:-k]
    lab, n = ndimage.label(closed & ~ground, np.ones((3, 3)))
    out = []
    for i, (sz, sx) in enumerate(ndimage.find_objects(lab), 1):
        m = lab[sz, sx] == i
        around = ndimage.binary_dilation(np.pad(m, 2), iterations=2)
        z0, x0 = max(0, sz.start - 2), max(0, sx.start - 2)
        t = top[z0:sz.stop + 2, x0:sx.stop + 2]
        g = t[np.isfinite(t) & (t > MIN_Y)]
        out.append((m.sum() * RES * RES, X[0] + sx.start * RES, X[0] + sx.stop * RES,
                    Z[0] + sz.start * RES, Z[0] + sz.stop * RES, float(np.median(g)) if len(g) else 0.0))
    return sorted(out, reverse=True)


if __name__ == "__main__":
    found = holes(height_map())
    for a, x0, x1, z0, z1, y in found[:60]:
        print("%7.2f m2  x %.1f..%.1f  z %.1f..%.1f  y %.0f" % (a, x0, x1, z0, z1, y))
    print(len(found), "holes, %.1f m2" % sum(f[0] for f in found))
