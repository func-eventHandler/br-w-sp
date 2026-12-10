"""Finds generated ground standing in the driving space of any road (developer tool).

    python tools/roam_merge/road_scan.py

Follows every traffic lane of the merged world and reports RoamTerrain triangles that cross the box
a car needs (WIDTH each side of the lane, LOW..HIGH metres above it).
"""
import json
import os
import sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
WIDTH, LOW, HIGH = 4.0, 0.6, 4.5


def lane_points(lanes, step=2.0):
    out = []
    for lane in lanes:
        P = np.array(lane["points"], float).reshape(-1, 3)
        for a, b in zip(P, P[1:]):
            n = max(1, int(np.ceil(np.linalg.norm(b - a) / step)))
            if np.linalg.norm(b - a) < 60:
                out.append(a + (b - a) * (np.arange(n) / n)[:, None])
    return np.concatenate(out)


def crosses(T, p, width=WIDTH, low=LOW, high=HIGH):
    """Which triangles really enter the car's box at lane point p (clipped, not just boxes)."""
    lo, hi = p + [-width, low, -width], p + [width, high, width]
    near = np.nonzero((T.min(1) < hi).all(1) & (T.max(1) > lo).all(1))[0]
    hit = []
    for i in near:
        poly = list(T[i])
        for axis in range(3):
            for value, sign in ((lo[axis], 1), (hi[axis], -1)):
                new = []
                for k in range(len(poly)):
                    a, b = poly[k], poly[(k + 1) % len(poly)]
                    da, db = sign * (a[axis] - value), sign * (b[axis] - value)
                    if da >= 0:
                        new.append(a)
                    if (da > 0) != (db > 0) and da != db:
                        new.append(a + (b - a) * (da / (da - db)))
                poly = new
                if not poly:
                    break
            if not poly:
                break
        if poly:
            hit.append(i)
    return hit


if __name__ == "__main__":
    L = lane_points(json.load(open(os.path.join(ROOT, "campaign", "data", "WorldRoam_traffic.json"))))
    total = 0
    for prim in glbio.read(os.path.join(ROOT, "worlds", "geometry", "RoamFiller.glb")):
        if "RoamTerrain" not in prim.mesh:
            continue
        T = prim.attrs["POSITION"][prim.indices]
        lo, hi = T.reshape(-1, 3).min(0) - 8, T.reshape(-1, 3).max(0) + 8
        spots = {}
        for p in L[((L > lo) & (L < hi)).all(1)]:
            hit = crosses(T, p)
            if hit:
                spots.setdefault(tuple((p // 25).astype(int)), []).append((p, len(hit)))
        for s in spots.values():
            total += 1
            c = np.mean([q[0] for q in s], 0).round(1)
            print("%-28s near %s, %d lane points" % (prim.mesh, c.tolist(), len(s)))
    print(total, "blocked spots")
