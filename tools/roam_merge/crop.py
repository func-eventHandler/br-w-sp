"""Zoomed top-down crop: python crop.py OUT.png WORLD xmin xmax zmin zmax res [lo hi]
Also prints a coarse height table (every 20 m) of the top surface."""
import sys, os, json
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import glbmesh, topdown

out, name = sys.argv[1], sys.argv[2]
xa, xb, za, zb, res = map(float, sys.argv[3:8])
lo = float(sys.argv[8]) if len(sys.argv) > 8 else None
hi = float(sys.argv[9]) if len(sys.argv) > 9 else None
parts = glbmesh.load(os.path.join(topdown.ROOT, "geometry", "World%s.glb" % name))
src = {}
tl = []
for p in parts:
    if any(s in p[0] for s in topdown.SKIP):
        continue
    kind = 1 if "Street" in p[0] else 0
    tl.append((kind, (p[2], p[3])))
w, h = int((xb - xa) / res), int((zb - za) / res)
H, S = topdown.raster(tl, xa, za, w, h, res)
rgb = topdown.colour(H, np.where(S == 1, 1, 0).astype(np.int8), lo, hi)
lay = json.load(open(os.path.join(topdown.ROOT, "layouts", "World%s.json" % name)))
for k, v in lay["markers"].items():
    for e in v:
        cx, cz = int((e[0] - xa) / res), int((e[2] - za) / res)
        if 0 <= cx < w and 0 <= cz < h:
            rgb[max(cz - 2, 0):cz + 3, max(cx - 2, 0):cx + 3] = [255, 0, 255] if ("To" in k or "From" in k or "Door" in k) else [255, 255, 255]
topdown.png(out, rgb)
step = max(1, int(20 / res))
print("x>", " ".join("%6d" % (xa + i * res) for i in range(0, w, step)))
for j in range(0, h, step):
    print("%6d" % (za + j * res), " ".join("%6s" % ("" if np.isnan(H[j, i]) else "%.0f" % H[j, i]) for i in range(0, w, step)))
