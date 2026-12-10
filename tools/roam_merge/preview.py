"""Top-down preview of the merged roam glbs: python preview.py OUT.png RES [x0 x1 z0 z1]"""
import sys, os, json
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbio, topdown

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
out, res = sys.argv[1], float(sys.argv[2])
names = ["City", "Industrial", "Desert", "Snow", "Jungle", "Filler"]
tl = []
for i, n in enumerate(names):
    path = os.path.join(ROOT, "worlds", "geometry", "Roam%s.glb" % n)
    if not os.path.exists(path):
        continue
    for p in glbio.read(path):
        if any(s in p.mesh for s in ("InvisibleWall", "Transparent", "Waves", "RoamSea")):
            continue
        tl.append((i, (p.attrs["POSITION"], p.indices)))
allp = np.concatenate([t[1][0] for t in tl])
if len(sys.argv) > 3:
    x0, x1, z0, z1 = map(float, sys.argv[3:7])
else:
    x0, z0 = allp[:, 0].min() - 50, allp[:, 2].min() - 50
    x1, z1 = allp[:, 0].max() + 50, allp[:, 2].max() + 50
w, h = int((x1 - x0) / res), int((z1 - z0) / res)
H, S = topdown.raster(tl, x0, z0, w, h, res)
rgb = topdown.colour(H, np.where(S == 5, 0, S).astype(np.int8), -10, 400)
rgb[(S == 5)] = (rgb[(S == 5)] * np.array([0.7, 0.7, 1.0])).astype(np.uint8)
lay = json.load(open(os.path.join(ROOT, "worlds", "layouts", "WorldRoam.json")))
for k, v in lay["markers"].items():
    if not (k.startswith("Gate") or k.startswith("SafeHouse") or "Boat" in k):
        continue
    for e in v:
        cx, cz = int((e[0] - x0) / res), int((e[2] - z0) / res)
        if 0 <= cx < w and 0 <= cz < h:
            rgb[max(cz - 2, 0):cz + 3, max(cx - 2, 0):cx + 3] = [255, 0, 255] if k.startswith("Gate") else [255, 255, 255]
topdown.png(out, rgb)
print(out, w, h, x0, z0)
