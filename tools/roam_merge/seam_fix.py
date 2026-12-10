"""Closes the City / Industrial seam inside the mountain the two regions share (developer tool,
used by merge_roam.py).

Both regions carry a copy of the mountain. They are cut on one plane, x = 169 (the City's copy
starts at x = 168.74), so each side keeps its own textured ground up to the same line.

South of z = -625 the two copies stop matching and end up to 60 m apart in height. There the City's
ground is bent to meet the Industrial's: full correction on the cut, none from x = 250 on, where
the City's streets begin. Trees on that slope move with it.

Edges still open afterwards (the City mountain's bare west edge further south) get a rough rock
cliff down to the surface below them.
"""
import os
import numpy as np
import glbio

NORTH = (-625.0, -470.0)      # z range where both copies match exactly
CUT = 169.0
# Around the docks road the cut moves west to x = 160.2, an edge the Industrial road already has:
# its short slab from there to x = 168 has its lane markings out of line with both neighbours.
ROAD = (-560.0, NORTH[1])
ROAD_CUT = 160.2
BAND = (-1580.0, NORTH[0])    # z range where the City's ground is bent to meet the Industrial's
BEND_END = 250.0              # the bend has faded out by this x
BEND_STEP = 9.0               # the bent ground is cut into cells of about this size first
DROP_FROM, DROP_MAX = -1515.0, 30.0   # past here the Industrial's hill falls into the sea: let it
SKIP = ("Sea", "Waves", "InvisibleWall", "Transparent", "Pool")
FAR = 1.0e4

# Areas removed from each region (xmin, xmax, zmin, zmax). Triangles crossing an edge are split on it.
REMOVE = {
    "Industrial": [(CUT, FAR, BAND[0], ROAD[0]), (ROAD_CUT, FAR, ROAD[0], ROAD[1])],
    "City": [(-FAR, CUT, BAND[0], ROAD[0]), (-FAR, ROAD_CUT, ROAD[0], ROAD[1])],
}


# Near the cut, triangles smaller than this are kept or dropped whole by their centre where the two
# copies are identical (NORTH): the cut then runs along the mesh's own edges, which both copies
# share vertex for vertex, so the road closes without a hairline. Big terrain triangles still split.
SMALL = 12.0
# The Industrial copy's guardrails and signs along the docks road sit off its own road by this much
# (the City's sit right on it); they are moved onto the City's, fading out where the road leaves the
# City's copy (the hairpin south of z = -612) so the rail stays continuous.
RAIL_SHIFT = np.array([0.25, -0.38, 0.37])
RAIL_AREA = (60.0, 360.0, -700.0, -480.0)
RAIL_FADE = (-657.0, -612.0)


def shift_rails(region, prim):
    if region != "Industrial" or "Misc" not in prim.mesh:
        return prim
    P = prim.attrs["POSITION"]
    x0, x1, z0, z1 = RAIL_AREA
    w = np.clip((P[:, 2] - RAIL_FADE[0]) / (RAIL_FADE[1] - RAIL_FADE[0]), 0.0, 1.0)
    w *= (P[:, 0] > x0) & (P[:, 0] < x1) & (P[:, 2] > z0) & (P[:, 2] < z1)
    prim.attrs["POSITION"] = P + w[:, None] * RAIL_SHIFT
    return prim


# Both copies' baked lightmaps end in a chart edge exactly at the road cut; bilinear filtering
# there picks up the empty texels round the chart and draws a light hairline across the road.
# Lightmap UVs of vertices on the cut are pulled this far into their charts (2048 px lightmaps).
LIGHTMAP_INSET = 1.5 / 2048.0


def inset_lightmap(prim):
    if "TEXCOORD_1" not in prim.attrs or "Street" not in prim.mesh:
        return prim
    P = prim.attrs["POSITION"]
    on_cut = (np.abs(P[:, 0] - ROAD_CUT) < 0.2) & (P[:, 2] > ROAD[0]) & (P[:, 2] < ROAD[1])
    if not on_cut.any():
        return prim
    uv = prim.attrs["TEXCOORD_1"]
    pull = np.zeros_like(uv)
    for tri in prim.indices:
        if not on_cut[tri].any():
            continue
        c = uv[tri].mean(0)
        for i in tri:
            if on_cut[i]:
                pull[i] += c - uv[i]
    n = np.linalg.norm(pull, axis=1, keepdims=True)
    move = (n[:, 0] > 1e-9) & on_cut
    uv = uv.copy()
    uv[move] += pull[move] / n[move] * LIGHTMAP_INSET
    prim.attrs["TEXCOORD_1"] = uv
    return prim


def handles(z):
    """True where this module decides the seam instead of merge_roam's centroid rules."""
    return (z > BAND[0]) & (z < NORTH[1])


# ---------------------------------------------------------------- exact clipping
def _split(poly, axis, value):
    """Splits a convex polygon (list of (pos, attr-dict-row index weights)) on a plane."""
    below, above = [], []
    n = len(poly)
    for i in range(n):
        a, b = poly[i], poly[(i + 1) % n]
        da = a[0][axis] - value
        db = b[0][axis] - value
        if abs(da) < 1e-6:
            da = 0.0
        if abs(db) < 1e-6:
            db = 0.0
        # a vertex on the plane belongs to both sides
        if da <= 0:
            below.append(a)
        if da >= 0:
            above.append(a)
        if (da < 0 < db) or (db < 0 < da):
            t = da / (da - db)
            v = (a[0] + (b[0] - a[0]) * t, {k: a[1].get(k, 0) * (1 - t) for k in a[1]})
            for k, w in b[1].items():
                v[1][k] = v[1].get(k, 0) + w * t
            below.append(v)
            above.append(v)
    return below, above


def _pieces(I, n, C):
    """For each triangle, the centre of the connected piece it belongs to."""
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import connected_components
    e = np.concatenate([I[:, [0, 1]], I[:, [1, 2]]])
    _, lab = connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(n, n)), directed=False)
    lab = lab[I[:, 0]]
    count = np.maximum(np.bincount(lab), 1)
    return np.stack([np.bincount(lab, C[:, k]) / count for k in range(3)], 1)[lab]


def clip(region, prim):
    """Removes the parts of a placed primitive that fall in REMOVE[region], splitting triangles on
    the area edges. Tree billboards (Transparent) go whole by their centre instead."""
    prim = shift_rails(region, prim)
    boxes = REMOVE.get(region, [])
    if not boxes or "Sea" in prim.mesh:
        return prim
    P = prim.attrs["POSITION"]
    T = P[prim.indices]
    lo, hi = T.min(1), T.max(1)
    C = T.mean(1)
    touched = np.zeros(len(T), bool)
    inside = np.zeros(len(T), bool)
    for x0, x1, z0, z1 in boxes:
        touched |= (hi[:, 0] > x0) & (lo[:, 0] < x1) & (hi[:, 2] > z0) & (lo[:, 2] < z1)
        inside |= (lo[:, 0] >= x0) & (hi[:, 0] <= x1) & (lo[:, 2] >= z0) & (hi[:, 2] <= z1)
    if not touched.any():
        return prim
    if "Transparent" in prim.mesh or "InvisibleWall" in prim.mesh:
        drop = np.zeros(len(T), bool)
        # whole panels, not single triangles: half a panel leaves a slanted slab of leaves
        M = _pieces(prim.indices, len(P), C)
        for x0, x1, z0, z1 in boxes:
            drop |= (M[:, 0] > x0) & (M[:, 0] < x1) & (M[:, 2] > z0) & (M[:, 2] < z1)
        prim.indices = prim.indices[~drop]
        return prim
    centre_in = np.zeros(len(T), bool)
    for x0, x1, z0, z1 in boxes:
        centre_in |= (C[:, 0] > x0) & (C[:, 0] < x1) & (C[:, 2] > z0) & (C[:, 2] < z1)
    size = np.maximum(hi[:, 0] - lo[:, 0], hi[:, 2] - lo[:, 2])
    # around the road (ROAD) the copies are identical everywhere, so any triangle can go whole:
    # each copy decides the same triangle the same way and the halves meet on shared vertices
    whole = touched & ~inside & (((size < SMALL) & (C[:, 2] > NORTH[0]) & (C[:, 2] < NORTH[1]))
                                 | ((C[:, 2] > ROAD[0]) & (C[:, 2] < ROAD[1])))
    keep = np.concatenate([prim.indices[~touched], prim.indices[whole & ~centre_in]])
    attrs = {k: list(v) for k, v in prim.attrs.items()}
    new_tris = []
    for t in np.nonzero(touched & ~inside & ~whole)[0]:
        tri = prim.indices[t]
        pieces = [[(P[i].copy(), {int(i): 1.0}) for i in tri]]
        for x0, x1, z0, z1 in boxes:
            for axis, value in ((0, x0), (0, x1), (2, z0), (2, z1)):
                out = []
                for poly in pieces:
                    b, a = _split(poly, axis, value)
                    out += [q for q in (b, a) if len(q) >= 3]
                pieces = out
        for poly in pieces:
            c = np.mean([v[0] for v in poly], 0)
            if any(x0 < c[0] < x1 and z0 < c[2] < z1 for x0, x1, z0, z1 in boxes):
                continue
            _emit(prim, attrs, poly, new_tris)
    prim.attrs = {k: np.array(v, np.float64) for k, v in attrs.items()}
    if "NORMAL" in prim.attrs:
        n = np.linalg.norm(prim.attrs["NORMAL"], axis=1, keepdims=True)
        prim.attrs["NORMAL"] = prim.attrs["NORMAL"] / np.maximum(n, 1e-9)
    prim.indices = np.concatenate([keep, np.array(new_tris, np.int64).reshape(-1, 3)])
    return inset_lightmap(prim)


# ---------------------------------------------------------------- bending the City to the Industrial
_bend = None


def bend_table(root, place):
    """(z planes, height correction of the City's ground on the cut at each plane)."""
    global _bend
    if _bend is None:
        tris = {r: placed_triangles(root, r, place) for r in ("Industrial", "City")}
        # every z where either copy's cut edge has a corner: between those both edges are straight,
        # so the corrected City edge lies exactly on the Industrial's
        zs = []
        for T in tris.values():
            for a, b in ((0, 1), (1, 2), (2, 0)):
                A, B = T[:, a], T[:, b]
                m = (A[:, 0] - CUT) * (B[:, 0] - CUT) < 0
                t = (CUT - A[m, 0]) / (B[m, 0] - A[m, 0])
                zs.append(A[m, 2] + (B[m, 2] - A[m, 2]) * t)
        zs = np.concatenate(zs + [np.arange(BAND[0], BAND[1] + 1, BEND_STEP), np.array(BAND)])
        zs = np.unique(np.round(zs[(zs >= BAND[0]) & (zs <= BAND[1])], 3))
        ind, city = Surface(tris["Industrial"]), Surface(tris["City"])
        d = np.array([ind.top(CUT, z) - city.top(CUT, z) for z in zs])
        ok = np.isfinite(d)
        d = np.interp(zs, zs[ok], d[ok])
        south = np.clip((zs - BAND[0]) / (DROP_FROM - BAND[0]), 0.0, 1.0)
        past = zs < DROP_FROM
        d[past] = np.maximum(d[past], -DROP_MAX) * (south * south * (3 - 2 * south))[past]
        d[[0, -1]] = 0.0
        _bend = zs, d
    return _bend


def bend_at(x, z):
    zs, d = _bend
    s = np.clip((x - CUT) / (BEND_END - CUT), 0.0, 1.0)
    return np.interp(z, zs, d, left=0.0, right=0.0) * (1 - s * s * (3 - 2 * s))


def bend(root, place, region, prim):
    """Raises or lowers the City's ground beside the cut onto the Industrial's surface."""
    if region != "City" or "Sea" in prim.mesh or "Waves" in prim.mesh or not len(prim.indices):
        return prim
    P = prim.attrs["POSITION"]
    T = P[prim.indices]
    lo, hi = T.min(1), T.max(1)
    near = (lo[:, 0] < BEND_END) & (hi[:, 0] > CUT - 1) & (lo[:, 2] < BAND[1]) & (hi[:, 2] > BAND[0])
    if not near.any():
        return prim
    zs, _ = bend_table(root, place)
    if "InvisibleWall" in prim.mesh:
        return prim
    if "Street" not in prim.mesh:
        # trees and props follow the ground under each of their corners
        P = P.copy()
        P[:, 1] += bend_at(P[:, 0], P[:, 2])
        prim.attrs["POSITION"] = P
        return prim
    xs = np.linspace(CUT, BEND_END, int(round((BEND_END - CUT) / BEND_STEP)) + 1)
    attrs = {k: list(v) for k, v in prim.attrs.items()}
    new_tris = []
    for t in np.nonzero(near)[0]:
        tri = prim.indices[t]
        pieces = [[(P[i].copy(), {int(i): 1.0}) for i in tri]]
        for axis, planes in ((0, xs), (2, zs)):
            for value in planes[(planes > lo[t, axis] + 1e-6) & (planes < hi[t, axis] - 1e-6)]:
                out = []
                for poly in pieces:
                    b, a = _split(poly, axis, value)
                    out += [q for q in (b, a) if len(q) >= 3 and np.ptp([v[0][axis] for v in q]) > 1e-6]
                pieces = out
        for poly in pieces:
            _emit(prim, attrs, poly, new_tris)
    prim.attrs = {k: np.array(v, np.float64) for k, v in attrs.items()}
    Q = prim.attrs["POSITION"]
    Q[:, 1] += bend_at(Q[:, 0], Q[:, 2])
    prim.indices = np.concatenate([prim.indices[~near], np.array(new_tris, np.int64).reshape(-1, 3)])
    return prim


def _emit(prim, attrs, poly, new_tris):
    """Adds a split polygon's vertices and triangles."""
    ids = []
    for pos, w in poly:
        for k in attrs:
            if k == "POSITION":
                attrs[k].append(pos)
            else:
                attrs[k].append(sum(prim.attrs[k][i] * wt for i, wt in w.items()))
        ids.append(len(attrs["POSITION"]) - 1)
    for j in range(1, len(ids) - 1):
        new_tris.append([ids[0], ids[j], ids[j + 1]])


# ---------------------------------------------------------------- surface sampling
class Surface:
    """Top height of a set of triangles at any (x, z), from a bucket grid."""

    def __init__(self, T, bucket=8.0):
        self.T = T
        self.bucket = bucket
        self.cells = {}
        a = np.floor(T.min(1)[:, [0, 2]] / bucket).astype(int)
        b = np.floor(T.max(1)[:, [0, 2]] / bucket).astype(int)
        for i in range(len(T)):
            for gx in range(a[i, 0], b[i, 0] + 1):
                for gz in range(a[i, 1], b[i, 1] + 1):
                    self.cells.setdefault((gx, gz), []).append(i)

    def top(self, x, z):
        best = np.nan
        for i in self.cells.get((int(np.floor(x / self.bucket)), int(np.floor(z / self.bucket))), []):
            a, b, c = self.T[i]
            d = (b[2] - c[2]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[2] - c[2])
            if abs(d) < 1e-9:
                continue
            u = ((b[2] - c[2]) * (x - c[0]) + (c[0] - b[0]) * (z - c[2])) / d
            v = ((c[2] - a[2]) * (x - c[0]) + (a[0] - c[0]) * (z - c[2])) / d
            w = 1 - u - v
            if u >= -1e-6 and v >= -1e-6 and w >= -1e-6:
                y = u * a[1] + v * b[1] + w * c[1]
                if not y <= best:
                    best = y
        return best


def placed_triangles(root, region, place):
    """The region's ground (no props, walls or sea) placed in the world, before any cutting."""
    yaw, off = place[region]
    r = np.radians(yaw)
    rot = np.array([[np.cos(r), 0, np.sin(r)], [0, 1, 0], [-np.sin(r), 0, np.cos(r)]])
    out = []
    for p in glbio.read(os.path.join(root, "worlds", "geometry", "World%s.glb" % region)):
        if any(s in p.mesh for s in SKIP):
            continue
        T = (p.attrs["POSITION"] @ rot.T + off)[p.indices]
        C = T.mean(1)
        m = (C[:, 0] > CUT - 60) & (C[:, 0] < BEND_END + 60) & (C[:, 2] > BAND[0] - 60) & (C[:, 2] < BAND[1] + 60)
        out.append(T[m])
    return np.concatenate(out)


CLIFF_ROWS = 7
CLIFF_STEP = 7.0
CLIFF_SLOPE = 0.3     # metres outwards per metre down
CLIFF_ROUGH = 6.0
MATERIAL = {"name": "RoamTerrain~none~solid", "doubleSided": True}


# ---------------------------------------------------------------- rock faces under open edges
def _rough(p, cell=8.0):
    """Repeatable smooth noise in -1..1: points close together move together."""
    g = np.floor(p / cell)
    f = p / cell - g
    f = f * f * (3 - 2 * f)
    total = 0.0
    for c in np.ndindex(2, 2, 2):
        w = np.prod(np.where(c, f, 1 - f))
        v = np.sin(np.dot(g + c, (12.9898, 37.719, 78.233))) * 43758.5453
        total += w * (v - np.floor(v))
    return 2.0 * total - 1.0


def _chains(edges, key):
    """The edges in walking order along each open rim, so the rock texture runs on without jumps."""
    start = {}
    for i, (a, _) in enumerate(edges):
        start.setdefault(key(a), []).append(i)
    ends = {key(b) for _, b in edges}
    order, used = [], set()
    for i in sorted(range(len(edges)), key=lambda i: key(edges[i][0]) in ends):
        while i is not None and i not in used:
            used.add(i)
            order.append(edges[i])
            i = next((j for j in start.get(key(edges[i][1]), []) if j not in used), None)
    return order


def cliff_prims(name, edges, floor):
    """Rough rock slopes hanging from each edge (a, b, outward) down to floor(point)."""
    key = lambda p: tuple(np.round(p / 0.05).astype(int))
    facing = {}
    for a, b, out in edges:
        for p in (a, b):
            facing[key(p)] = facing.get(key(p), 0) + out
    P, UV, idx = [], [], []
    vid = {}

    def column(p, out, run):
        """Vertices down the cliff from rim point p, shared by the faces on both sides of it."""
        k = key(p)
        if k in vid:
            return vid[k]
        out = out / max(np.linalg.norm(out), 1e-6)
        reach = [p + out * r for r in (1.0, 6.0, 12.0, 20.0, 30.0)]
        foot = min(floor(q) for q in reach)
        depth = p[1] - foot
        ids = []
        for r in range(CLIFF_ROWS + 1):
            t = r / CLIFF_ROWS
            q = p + out * (depth * CLIFF_SLOPE * t)
            q[1] = p[1] - depth * t
            if r:
                size = min(CLIFF_ROUGH, depth * 0.12)
                q = q + out * _rough(q) * size
                if r < CLIFF_ROWS:
                    q[1] += _rough(q + 7.0) * size * 0.6
            ids.append(len(P))
            P.append(q)
            UV.append([run / 24.0, q[1] / 24.0])
        vid[k] = ids
        return ids

    run = 0.0
    for a, b in _chains([(a, b) for a, b, _ in edges], key):
        fa, fb = facing[key(a)], facing[key(b)]
        length = np.hypot(b[0] - a[0], b[2] - a[2])
        n = max(1, int(round(length / CLIFF_STEP)))
        cols = [column(a + (b - a) * (i / n), fa + (fb - fa) * (i / n), run + length * i / n) for i in range(n + 1)]
        run += length
        for L, R in zip(cols, cols[1:]):
            for r in range(CLIFF_ROWS):
                idx += [[L[r], R[r], R[r + 1]], [L[r], R[r + 1], L[r + 1]]]
    if not idx:
        return []
    P, idx = np.array(P, np.float64), np.array(idx, np.int64)
    out_of = np.cross(P[idx[:, 1]] - P[idx[:, 0]], P[idx[:, 2]] - P[idx[:, 0]])
    out_of *= np.where(out_of[:, 1] < 0, -1.0, 1.0)[:, None]      # the slope always faces up a little
    N = np.zeros_like(P)
    for k in range(3):
        np.add.at(N, idx[:, k], out_of)
    N[:, 1] *= 0.25       # the ground shader picks grass on flat normals: keep the cliff rock
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9)
    attrs = {"POSITION": P, "NORMAL": N, "TEXCOORD_0": np.array(UV, np.float64),
             "COLOR_0": np.tile([0.0, 0.0, 0.0, 1.0], (len(P), 1))}
    return [glbio.Prim(name + "_RoamTerrain", MATERIAL, attrs, idx)]


# (xmin, xmax, zmin, zmax): ground edges here with open sea beside them get a cliff
CLIFF_ZONES = [(90.0, 260.0, -2238.5, -440.0),               # the City mountain's bare west edge
               # the City's north coast, then the headland between the two rail bridges; the ground
               # behind the bridges stays open, loose slabs of cliff look worse there
               (200.0, 1225.0, -2900.0, -2238.5),
               (1340.0, 1560.0, -2900.0, -2590.0)]


def open_faces(prims, min_y=40.0):
    """Rock cliffs under every open ground edge in CLIFF_ZONES."""
    out = []
    for zone in CLIFF_ZONES:
        out += _open_edges(prims, zone, min_y)
    tris = [p.attrs["POSITION"][p.indices] for p in prims if not any(s in p.mesh for s in SKIP)]
    T = np.concatenate(tris)
    C = T.mean(1)
    below = BelowSurface(T[(C[:, 0] < 1800) & (C[:, 2] < -400)])
    cliffs = cliff_prims("StitchFace", out, lambda p: below.floor(p) - 1.0)
    return _chunks(cliffs + step_walls(prims))


def step_walls(prims):
    """Vertical rock between the two cut edges wherever they end at different heights."""
    sides = []
    for west in (True, False):
        tris = []
        for p in prims:
            if any(s in p.mesh for s in SKIP) or "Street" not in p.mesh:
                continue
            T = p.attrs["POSITION"][p.indices]
            x = T[:, :, 0]
            near = (np.abs(x - CUT) < 1e-3).sum(1) >= 2
            near &= (x.mean(1) < CUT) if west else (x.mean(1) > CUT)
            m = near & (T[:, :, 2].max(1) > BAND[0] - 1) & (T[:, :, 2].min(1) < ROAD[0] + 1)
            tris.append(T[m])
        # the edge itself: for each triangle its two corners on the cut
        segs = []
        for t in np.concatenate(tris):
            on = t[np.abs(t[:, 0] - CUT) < 1e-3]
            a, b = on[np.argmin(on[:, 2])], on[np.argmax(on[:, 2])]
            if b[2] - a[2] > 1e-6:
                segs.append((a[2], a[1], b[2], b[1]))
        sides.append(np.array(segs))
    zs = np.unique(np.round(np.concatenate([s[:, [0, 2]].ravel() for s in sides]), 4))

    def height(segs, z):
        m = (segs[:, 0] <= z) & (segs[:, 2] >= z)
        if not m.any():
            return np.nan
        q = segs[m]
        return (q[:, 1] + (q[:, 3] - q[:, 1]) * (z - q[:, 0]) / (q[:, 2] - q[:, 0])).max()

    P, UV, idx = [], [], []
    for a, b in zip(zs, zs[1:]):
        if b - a < 2e-4:
            continue
        e = 1e-4
        h = np.array([[height(s, a + e), height(s, b - e)] for s in sides])
        h = np.where(np.isfinite(h), h, -2.0)
        if np.abs(h[0] - h[1]).max() < 0.004:
            continue
        base = len(P)
        for z, (y0, y1) in ((a, h[:, 0]), (b, h[:, 1])):
            for y in (y0, y1):
                P.append([CUT, y, z])
                UV.append([z / 24.0, y / 24.0])
        idx += [[base, base + 1, base + 3], [base, base + 3, base + 2]]
    print("step walls", len(idx) // 2, "highest", max([abs(P[i][1] - P[i + 1][1]) for i in range(0, len(P), 2)], default=0))
    if not idx:
        return []
    n = len(P)
    attrs = {"POSITION": np.array(P, np.float64), "NORMAL": np.tile([-1.0, 0.0, 0.0], (n, 1)),
             "TEXCOORD_0": np.array(UV, np.float64), "COLOR_0": np.tile([0.0, 0.0, 0.0, 1.0], (n, 1))}
    return [glbio.Prim("StitchStep_RoamTerrain", MATERIAL, attrs, np.array(idx, np.int64))]


def _chunks(prims, size=250.0):
    """Cuts meshes into map squares: the game hides each mesh by the distance to its middle."""
    out = []
    for p in prims:
        C = p.attrs["POSITION"][p.indices].mean(1)
        cell = np.floor(C[:, [0, 2]] / size).astype(int)
        for c in np.unique(cell, axis=0):
            tri = p.indices[(cell == c).all(1)]
            used, inv = np.unique(tri, return_inverse=True)
            base, _, material = p.mesh.rpartition("_")
            out.append(glbio.Prim("%s_%d_%d_%s" % (base, c[0], c[1], material), p.material,
                                  {k: v[used] for k, v in p.attrs.items()}, inv.reshape(-1, 3)))
    return out


def _open_edges(prims, zone, min_y):
    """Every ground edge in the zone with nothing beside it, as (a, b, outward)."""
    x0, x1, z0, z1 = zone
    tris = []
    for p in prims:
        if any(s in p.mesh for s in SKIP):
            continue
        T = p.attrs["POSITION"][p.indices]
        C = T.mean(1)
        m = (C[:, 0] > x0 - 40) & (C[:, 0] < x1 + 40) & (C[:, 2] > z0 - 40) & (C[:, 2] < z1 + 40)
        if m.any():
            tris.append(T[m])
    T = np.concatenate(tris)
    V = np.round(T.reshape(-1, 3) / 0.05).astype(np.int64)
    _, vid = np.unique(V, axis=0, return_inverse=True)
    vid = vid.reshape(-1, 3)
    E = np.concatenate([vid[:, [0, 1]], vid[:, [1, 2]], vid[:, [2, 0]]])
    owner = np.tile(np.arange(len(T)), 3)
    corner = np.repeat([0, 1, 2], len(T))
    _, inv, counts = np.unique(np.sort(E, 1), axis=0, return_inverse=True, return_counts=True)
    once = counts[inv.ravel()] == 1
    ground = Surface(T, bucket=4.0)
    below = BelowSurface(T)
    edges = []
    for t, k in zip(owner[once], corner[once]):
        a, b = T[t, k], T[t, (k + 1) % 3]
        mid = (a + b) / 2
        if mid[1] < min_y or not (x0 < mid[0] < x1 and z0 < mid[2] < z1):
            continue
        along = b - a
        length = np.hypot(along[0], along[2])
        if length < 0.01:
            continue
        out = np.array([along[2], 0.0, -along[0]]) / length
        if np.dot(out, T[t].mean(0) - mid) > 0:
            out = -out
        probe = mid + out * 1.0
        if abs(np.nan_to_num(ground.top(probe[0], probe[2]), nan=-1e9) - mid[1]) < 3.0:
            continue
        if below.any_near(probe, mid[1]):
            continue
        if any(h > 1.0 for h in below.heights(probe[0], probe[2])):
            continue
        edges.append((a, b, out))
    return edges


class BelowSurface(Surface):
    """Heights of every surface under a point (not just the top)."""

    def heights(self, x, z):
        out = []
        for i in self.cells.get((int(np.floor(x / self.bucket)), int(np.floor(z / self.bucket))), []):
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

    def any_near(self, p, y):
        return any(y - 3.0 <= h <= y + 3.0 for h in self.heights(p[0], p[2]))

    def floor(self, p):
        """Highest surface well below p, or the sea floor."""
        under = [h for h in self.heights(p[0], p[2]) if h < p[1] - 0.5]
        return max(under) if under else -12.0
