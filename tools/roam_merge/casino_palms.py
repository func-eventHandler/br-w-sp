"""Lift palm trees out of the Jungle and City maps for the casino island (developer tool).

    python tools/roam_merge/casino_palms.py      then import with Godot

The game has no palm model of its own: the trees are part of each region's foliage meshes. This
finds every palm there (a connected trunk with its seven fronds), picks a few of different
heights and writes them as Palm1, Palm2, ... with their foot at the origin to
worlds/geometry/CasinoPalms.glb. roam/casino/casino.gd plants them.
"""
import os
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
import glbio

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
GEO = os.path.join(ROOT, "worlds", "geometry")
# WorldTransparent_Texture: the ringed palm trunk strip and the two frond pictures (u0, u1, v0, v1)
TRUNK = (0.088, 0.13, 0.72, 1.01)
FROND = (0.37, 0.50, 0.49, 0.64)
# heights (m) to take from each map; the nearest palm to each is used
WANT = {"RoamJungle": (10.0, 12.0, 14.0, 17.0), "RoamCity": (11.0, 14.0)}


def pieces(p):
    """Triangle index lists of a primitive's connected pieces."""
    _, v = np.unique(p.attrs["POSITION"].round(2), axis=0, return_inverse=True)
    v = v.ravel()[p.indices]
    links = coo_matrix((np.ones(2 * len(v)), (np.r_[v[:, 0], v[:, 1]], np.r_[v[:, 1], v[:, 2]])),
                       shape=(v.max() + 1,) * 2)
    label = connected_components(links, directed=False)[1][v[:, 0]]
    order = np.argsort(label, kind="stable")
    return np.split(order, np.flatnonzero(np.diff(label[order])) + 1)


def palms(region):
    trunks, fronds = [], []
    for p in glbio.read(os.path.join(GEO, region + ".glb")):
        if not p.material["name"].startswith("WorldTransparent_Texture"):
            continue
        solid = p.material["name"].endswith("solid")
        u0, u1, v0, v1 = TRUNK if solid else FROND
        for t in pieces(p):
            uv = p.attrs["TEXCOORD_0"][p.indices[t]].reshape(-1, 2)
            if uv[:, 0].min() > u0 and uv[:, 0].max() < u1 and uv[:, 1].min() > v0 and uv[:, 1].max() < v1:
                q = p.attrs["POSITION"][p.indices[t]].reshape(-1, 3)
                (trunks if solid else fronds).append((p, t, q.min(0), q.max(0), q))
    for p, t, lo, hi, q in trunks:
        if len(t) != 36:
            continue
        head = q[q[:, 1] > hi[1] - 0.5].mean(0)
        crown = [f for f in fronds if (f[2] - 0.6 < head).all() and (f[3] + 0.6 > head).all()]
        if len(crown) == 7 and all(len(f[1]) == 24 for f in crown):
            foot = q[q[:, 1] < lo[1] + 0.5].mean(0)
            yield float(hi[1] - lo[1]), np.array([foot[0], lo[1], foot[2]]), (p, t), [(f[0], f[1]) for f in crown]


def merged(name, parts, foot):
    attrs = {k: np.concatenate([p.attrs[k][p.indices[t]].reshape(-1, p.attrs[k].shape[1]) for p, t in parts])
             for k in ("POSITION", "NORMAL", "TEXCOORD_0")}
    attrs["POSITION"] = attrs["POSITION"] - foot
    return glbio.Prim(name, parts[0][0].material, attrs, np.arange(len(attrs["POSITION"])).reshape(-1, 3))


def main():
    out, number = [], 0
    for region, heights in WANT.items():
        found = sorted(palms(region), key=lambda t: t[0])
        for want in heights:
            tall, foot, trunk, crown = found.pop(int(np.argmin([abs(f[0] - want) for f in found])))
            number += 1
            name = "Palm%d" % number
            out += [merged(name, [trunk], foot), merged(name, crown, foot)]
            size = np.abs(out[-1].attrs["POSITION"]).max(0)
            print(name, region, "trunk %.1f m, crown to %.1f x %.1f m, foot" % (tall, size[0], size[2]), foot.round(1))
    glbio.write(os.path.join(GEO, "CasinoPalms.glb"), out, "BR4 casino palms")


if __name__ == "__main__":
    main()
