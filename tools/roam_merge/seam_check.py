"""Find holes along the seams of the merged roam world (developer tool).

    python tools/roam_merge/seam_check.py [OUT.json]

Loads the Roam*.glb geometry, welds every mesh in each seam zone together and lists open edges of
walkable floor (normal.y > 0.6, above sea level) where nothing continues past the edge: no surface
within a few metres up or down one metre beyond it. Those are gaps you can drive into, cracks
between regions or ledges where generated terrain stops short. Edges are clustered and ranked by
length.
"""
import json, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
SKIP = ("Sea", "Waves", "InvisibleWall", "Transparent", "Pool")
TILES = ["City", "Industrial", "Desert", "Snow", "Jungle", "Filler"]
# (name, xmin, xmax, zmin, zmax)
ZONES = [
    ("City-Industrial seam", 60, 240, -2700, 600),
    ("Desert bridge", 1330, 1520, -760, 640),
    ("City headland / Snow tunnel", 1000, 2700, -3100, -2380),
    ("Snow coast terrain", 1000, 3900, -6500, -2380),
]
PROBE_OUT = 1.0
PROBE_UP = 2.0
PROBE_DOWN = 3.0
BUCKET = 4.0


def load(zone):
    _, x0, x1, z0, z1 = zone
    tris, names = [], []
    for tile in TILES:
        for p in glbio.read(os.path.join(ROOT, "worlds", "geometry", "Roam%s.glb" % tile)):
            if any(s in p.mesh for s in SKIP):
                continue
            T = p.attrs["POSITION"][p.indices]
            C = T.mean(1)
            m = (C[:, 0] > x0 - 30) & (C[:, 0] < x1 + 30) & (C[:, 2] > z0 - 30) & (C[:, 2] < z1 + 30)
            if m.any():
                tris.append(T[m])
                names += [tile + ":" + p.mesh] * int(m.sum())
    return np.concatenate(tris).astype(np.float64), np.array(names)


class Buckets:
    def __init__(self, T):
        self.T = T
        lo = T.min(1)[:, [0, 2]]
        hi = T.max(1)[:, [0, 2]]
        self.cells = {}
        a = np.floor(lo / BUCKET).astype(int)
        b = np.floor(hi / BUCKET).astype(int)
        for i in range(len(T)):
            for gx in range(a[i, 0], b[i, 0] + 1):
                for gz in range(a[i, 1], b[i, 1] + 1):
                    self.cells.setdefault((gx, gz), []).append(i)

    def heights(self, x, z):
        """Heights of every triangle above/below the point (x, z)."""
        idx = self.cells.get((int(np.floor(x / BUCKET)), int(np.floor(z / BUCKET))), [])
        out = []
        for i in idx:
            a, b, c = self.T[i]
            d = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
            if abs(d) < 1e-9:
                continue
            u = ((b[2] - c[2]) * (x - c[0]) + (c[0] - b[0]) * (z - c[2])) / d
            v = ((c[2] - a[2]) * (x - c[0]) + (a[0] - c[0]) * (z - c[2])) / d
            w = 1 - u - v
            if u >= -1e-6 and v >= -1e-6 and w >= -1e-6:
                out.append(u * a[1] + v * b[1] + w * c[1])
        return out


def open_edges(T):
    V = np.round(T.reshape(-1, 3) / 0.05).astype(np.int64)
    _, vid = np.unique(V, axis=0, return_inverse=True)
    vid = vid.reshape(-1, 3)
    E = np.concatenate([vid[:, [0, 1]], vid[:, [1, 2]], vid[:, [2, 0]]])
    owner = np.tile(np.arange(len(T)), 3)
    corner = np.concatenate([np.zeros(len(T), int), np.ones(len(T), int), np.full(len(T), 2)])
    key = np.sort(E, 1)
    _, inv, counts = np.unique(key, axis=0, return_inverse=True, return_counts=True)
    once = counts[inv] == 1
    return owner[once], corner[once]


def check(zone):
    T, names = load(zone)
    _, x0, x1, z0, z1 = zone
    N = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0])
    N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
    N[N[:, 1] < 0] *= -1
    tri, corner = open_edges(T)
    found = []
    grid = Buckets(T)
    for t, k in zip(tri, corner):
        if N[t, 1] < 0.6:
            continue
        a, b = T[t, k], T[t, (k + 1) % 3]
        mid = (a + b) / 2
        if mid[1] < 1.0 or not (x0 < mid[0] < x1 and z0 < mid[2] < z1):
            continue
        length = np.linalg.norm(b - a)
        if length < 0.3:
            continue
        along = b - a
        out = np.array([along[2], 0.0, -along[0]])
        out /= np.linalg.norm(out) + 1e-12
        if np.dot(out, T[t].mean(0) - mid) > 0:
            out = -out
        p = mid + out * PROBE_OUT
        hs = grid.heights(p[0], p[2])
        if any(mid[1] - PROBE_DOWN <= h <= mid[1] + PROBE_UP for h in hs):
            continue
        drop = min([mid[1] - h for h in hs if h < mid[1]], default=None)
        found.append({"x": float(mid[0]), "y": float(mid[1]), "z": float(mid[2]), "len": float(length),
                      "a": [round(float(v), 2) for v in a], "b": [round(float(v), 2) for v in b],
                      "drop": None if drop is None else round(float(drop), 1), "mesh": str(names[t])})
    return found


def cluster(items, radius=12.0):
    groups = []
    for it in sorted(items, key=lambda i: -i["len"]):
        p = np.array([it["x"], it["y"], it["z"]])
        for g in groups:
            if np.linalg.norm(g["c"] - p) < radius + g["r"]:
                g["items"].append(it)
                g["len"] += it["len"]
                P = np.array([[i["x"], i["y"], i["z"]] for i in g["items"]])
                g["c"] = P.mean(0)
                g["r"] = min(60.0, float(np.linalg.norm(P - g["c"], axis=1).max()))
                break
        else:
            groups.append({"c": p, "r": 0.0, "len": it["len"], "items": [it]})
    return groups


def main():
    report = []
    for zone in ZONES:
        groups = cluster(check(zone))
        groups.sort(key=lambda g: -g["len"])
        print("==", zone[0], len(groups), "clusters")
        for g in groups[:25]:
            drops = [i["drop"] for i in g["items"] if i["drop"] is not None]
            meshes = sorted({i["mesh"] for i in g["items"]})
            print("  %6.0f %6.1f %6.0f  len %5.1f  drop %s  %s" % (g["c"][0], g["c"][1], g["c"][2], g["len"],
                  ("%.0f" % max(drops)) if drops else "void", ", ".join(meshes)[:110]))
            report.append({"zone": zone[0], "at": [round(float(v), 1) for v in g["c"]], "len": round(g["len"], 1),
                           "drop": max(drops) if drops else None, "meshes": meshes})
    if len(sys.argv) > 1:
        json.dump(report, open(sys.argv[1], "w"), indent=1)


if __name__ == "__main__":
    main()
