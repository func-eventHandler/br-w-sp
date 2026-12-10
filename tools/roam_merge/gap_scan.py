"""Finds every open edge on the City / Industrial hill, at any angle (developer tool).

    python tools/roam_merge/gap_scan.py

Takes each triangle edge that only one triangle uses, samples points along it and measures the 3D
distance to the nearest other surface. Points with nothing within TOUCH are gaps you can see into;
hole_scan.py only finds those visible from straight above.
"""
import os
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
ZONE = (60.0, 330.0, -2350.0, -470.0)
MIN_Y = 3.0
TOUCH = 0.05
KEEP = ("Street", "RoamTerrain")
CELL = 4.0


def distance(p, T):
    """Distance from a point to each triangle."""
    a, b, c = T[:, 0], T[:, 1], T[:, 2]
    n = np.cross(b - a, c - a)
    nn = np.maximum((n * n).sum(1), 1e-12)
    inside = np.ones(len(T), bool)
    best = np.full(len(T), np.inf)
    for u, v in ((a, b), (b, c), (c, a)):
        e = v - u
        w = p - u
        inside &= (np.cross(e, w) * n).sum(1) >= 0
        t = np.clip((w * e).sum(1) / np.maximum((e * e).sum(1), 1e-12), 0, 1)
        best = np.minimum(best, np.linalg.norm(w - e * t[:, None], axis=1))
    plane = np.abs(((p - a) * n).sum(1)) / np.sqrt(nn)
    return np.where(inside, plane, best)


def scan():
    tris, names = [], []
    x0, x1, z0, z1 = ZONE
    for tile in ("City", "Industrial", "Filler"):
        for p in glbio.read(os.path.join(ROOT, "worlds", "geometry", "Roam%s.glb" % tile)):
            if not any(k in p.mesh for k in KEEP):
                continue
            T = p.attrs["POSITION"][p.indices]
            lo, hi = T.min(1), T.max(1)
            T = T[(hi[:, 0] > x0) & (lo[:, 0] < x1) & (hi[:, 2] > z0) & (lo[:, 2] < z1)]
            tris.append(T)
            names += ["%s %s" % (tile, p.mesh)] * len(T)
    T = np.concatenate(tris)
    ok = np.linalg.norm(np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]), axis=1) > 1e-6
    T, names = T[ok], np.array(names)[ok]
    _, vid = np.unique(np.round(T.reshape(-1, 3) / 0.01).astype(np.int64), axis=0, return_inverse=True)
    vid = vid.reshape(-1, 3)
    E = np.concatenate([vid[:, [0, 1]], vid[:, [1, 2]], vid[:, [2, 0]]])
    owner, corner = np.tile(np.arange(len(T)), 3), np.repeat([0, 1, 2], len(T))
    _, inv, n = np.unique(np.sort(E, 1), axis=0, return_inverse=True, return_counts=True)
    free = (n[inv.ravel()] == 1) & (E[:, 0] != E[:, 1])
    cells = {}
    lo, hi = np.floor(T.min(1) / CELL).astype(int), np.floor(T.max(1) / CELL).astype(int)
    for i in range(len(T)):
        for gx in range(lo[i, 0], hi[i, 0] + 1):
            for gz in range(lo[i, 2], hi[i, 2] + 1):
                cells.setdefault((gx, gz), []).append(i)
    gaps = []
    for t, k in zip(owner[free], corner[free]):
        a, b = T[t, k], T[t, (k + 1) % 3]
        steps = max(1, int(np.ceil(np.linalg.norm(b - a) / 0.5)))
        for f in (np.arange(steps) + 0.5) / steps:
            p = a + (b - a) * f
            if p[1] < MIN_Y or not (x0 < p[0] < x1 and z0 < p[2] < z1):
                continue
            g = np.floor(p / CELL).astype(int)
            near = np.unique([i for dx in (-1, 0, 1) for dz in (-1, 0, 1) for i in cells.get((g[0] + dx, g[2] + dz), [])])
            near = near[near != t].astype(int)
            d = distance(p, T[near]).min() if len(near) else np.inf
            if d > TOUCH:
                gaps.append((*p, d, names[t]))
    return gaps


if __name__ == "__main__":
    gaps = scan()
    groups = {}
    for x, y, z, d, name in gaps:
        groups.setdefault((int(x // 20), int(z // 20), name), []).append((x, y, z, d))
    for (_, _, name), g in sorted(groups.items(), key=lambda kv: -len(kv[1])):
        g = np.array(g)
        print("%4d pts  x %.1f..%.1f  y %.0f..%.0f  z %.1f..%.1f  gap %.2f..%.1f  %s" % (
            len(g), *np.ravel([[g[:, i].min(), g[:, i].max()] for i in range(4)]), name))
    print(len(gaps), "open points")
