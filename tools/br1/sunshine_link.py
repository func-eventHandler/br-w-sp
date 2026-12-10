"""Sunshine City's link to the casino island in the seamless world (developer tool).

convert_sunshine.py calls this module; it is not run on its own. Everything here is in the casino's
own frame (casino.gd), where the Sunshine tile sits at SUNSHINE_AT turned SUNSHINE_YAW, so a point
(x, y, z) of the track becomes (445 - x, y + 5, -z).

BR1 drilled a second bore beside the race tunnel at both ends of the tube loop and left both blocked.
The one on the city's south avenue is opened here: it turns west inside the ridge, dips under the
race's beach road (which BR1 keeps exactly as it was) and comes up in a walled trench on a strip of
new land (the neck) joining the casino island. A road climbs out of the trench and runs round the
casino's race track to the roundabout. The neck is kept narrow so the rock islet to the north and
the bay inside the tube loop stay open sea.

    triangles_for_race(model, corners)   True for track triangles that only the race keeps
    bake(prims)                          writes roam/casino/sunshine_link.json for casino.gd
"""
import json, os, sys
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "roam_merge"))
import topdown

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(ROOT, "roam", "casino", "sunshine_link.json")

# BR1's street level in the casino frame, and the tunnel floor just above it
STREET = 5.0
FLOOR = 5.05
# The tunnel: corner points (x, z) with a fillet radius at each inner corner. It starts where the
# opened bore's BR1 lining ends and comes out on the neck west of the beach road.
TUNNEL = [(612.0, 72.0), (612.0, 92.0), (528.0, 92.0), (492.0, 56.0), (345.0, 47.0), (318.0, 47.0)]
TUNNEL_RADII = [20.0, 30.0, 40.0, 40.0]
# Half width inside: the BR1 bore's 8 m, narrowing to 6 m over the first bend so the tube fits
# inside the thin ridge west of the avenue
TUNNEL_HALF = (8.0, 6.0, 6.0, 36.0)   # (at the bore, after, taper start, taper end) in metres along
TUNNEL_HEIGHT = 4.0        # the bore is 4 m high
# Floor profile: street level east of DIP_X[0], down to DIP_Y by DIP_X[1] and on to the portal, so
# the roof (0.5 m slab) passes under the beach road at 5 m
DIP_X = (455.0, 365.0)
DIP_Y = 0.3
ROOF_SLAB = 0.5
# The road from the tunnel portal to the casino roundabout's east side, climbing out of the trench
ROAD = [(318.0, 47.0), (215.0, 47.0), (215.0, -112.0), (64.0, -112.0)]
ROAD_RADII = [45.0, 45.0]
ROAD_HALF = 7.0
RAMP = 0.045               # climb out of the trench, rise per metre
# grid cells with their centre this far past the road edge along the trench are left out; the
# trench walls' coping (4.8 m past the road edge) covers the gap
TRENCH_CLEAR = 2.65
# The neck's lawn: a rounded box joining the casino lawn to Sunshine's west beach
NECK = (150.0, 345.0, 18.0, 88.0, 20.0)
# Lawn height: the casino deck, rising to just under Sunshine's street level
DECK = 2.0
RISE = (240.0, 330.0, 4.95)
# Beach rings outside the lawn edge: (offset, height); steeper than the island's so the islet
# north of the neck keeps water round it
BANDS = [(12.0, 1.0), (22.0, 0.1), (32.0, -2.5), (50.0, -7.0), (90.0, -9.0)]
# Grid of the neck's ground
GRID = (140.0, 380.0, -70.0, 180.0, 2.0)
# The Sunshine Cup lay-by on the casino lawn, east of the road's north-south stretch; along = the
# direction of travel toward the roundabout
PAD = (231.0, -30.0)
PAD_ALONG = (0.0, -1.0)
# The far stub bore (east end of the tube loop): sealed with a bulkhead in the open world
FAR_SEAL = (748.5, 272.4, 288.2, 12.9, 18.8)
# The opened bore: its lining and floor past this line belong to the race only
BORE = (603.0, 619.5, 72.0)
# between the two bores: the opened one reaches x 621.6, the race bore\'s wall stands at 623.5
DIVIDER = 622.5


def to_local(p):
    p = np.asarray(p, float)
    return np.stack([445.0 - p[..., 0], p[..., 1] + 5.0, -p[..., 2]], -1)


def fillet(points, radii, step=2.0):
    """Polyline through `points`, corners rounded with `radii`, sampled about every `step` m."""
    P = [np.array(p, float) for p in points]
    out = [P[0]]

    def line(a, b):
        if np.linalg.norm(b - a) < 1e-6:
            return
        n = max(int(np.ceil(np.linalg.norm(b - a) / step)), 1)
        for i in range(1, n + 1):
            out.append(a + (b - a) * i / n)

    cursor = P[0]
    for i in range(1, len(P) - 1):
        a, b, c = P[i - 1], P[i], P[i + 1]
        u = (b - a) / np.linalg.norm(b - a)
        v = (c - b) / np.linalg.norm(c - b)
        turn = np.arccos(np.clip(u @ v, -1, 1))
        t = radii[i - 1] * np.tan(turn / 2)
        start, end = b - u * t, b + v * t
        line(cursor, start)
        side = np.sign(u[0] * v[1] - u[1] * v[0])
        normal = np.array([-u[1], u[0]]) * side
        centre = start + normal * radii[i - 1]
        a0 = np.arctan2(*(start - centre)[::-1])
        a1 = np.arctan2(*(end - centre)[::-1])
        da = (a1 - a0 + np.pi) % (2 * np.pi) - np.pi
        n = max(int(np.ceil(abs(da) * radii[i - 1] / step)), 2)
        for k in range(1, n + 1):
            ang = a0 + da * k / n
            out.append(centre + radii[i - 1] * np.array([np.cos(ang), np.sin(ang)]))
        cursor = end
    line(cursor, P[-1])
    return np.array(out)


def seg_distance(q, path):
    """Distance from points q (n, 2) to the polyline `path` (m, 2), and the nearest segment index."""
    a, b = path[:-1], path[1:]
    ab = b - a
    t = np.clip(np.einsum("nmk,mk->nm", q[:, None, :] - a[None], ab) / (np.einsum("mk,mk->m", ab, ab) + 1e-9), 0, 1)
    near = a[None] + t[..., None] * ab[None]
    d = np.linalg.norm(q[:, None, :] - near, axis=2)
    k = np.argmin(d, axis=1)
    return d[np.arange(len(q)), k], k


def tunnel_path():
    return fillet(TUNNEL, TUNNEL_RADII)


def tunnel_floor(path):
    """Floor height at each point of the tunnel path."""
    x0, x1 = DIP_X
    t = np.clip((x0 - path[:, 0]) / (x0 - x1), 0, 1)
    return FLOOR + (DIP_Y - FLOOR) * t


def tunnel_halves(path):
    """Inside half width at each point of the tunnel path."""
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))])
    wide, narrow, t0, t1 = TUNNEL_HALF
    return wide + (narrow - wide) * np.clip((s - t0) / (t1 - t0), 0, 1)


def road_path():
    return fillet(ROAD, ROAD_RADII, 3.0)


def corners_z(corners):
    """Furthest casino-frame z of each triangle."""
    return to_local(corners)[:, :, 2].max(1)


def pieces(corners):
    """Connected piece of the model each triangle belongs to."""
    _, v = np.unique(corners.reshape(-1, 3).round(2), axis=0, return_inverse=True)
    v = v.reshape(-1, 3)
    links = coo_matrix((np.ones(2 * len(v)), (np.r_[v[:, 0], v[:, 1]], np.r_[v[:, 1], v[:, 2]])),
                       shape=(v.max() + 1,) * 2)
    return connected_components(links, directed=False)[1][v[:, 0]]


# ------------------------------------------------------------------ which triangles the roam drops
def triangles_for_race(model, corners, route, stub):
    """corners: (n, 3, 3) port positions of one model's triangles; route and stub: (m, 2) casino-frame
    XZ points along the race line and along the city end of the unfinished bore. True where the
    triangle must leave the roam tile: the opened bore past its lining, and ground in the new tunnel."""
    c = to_local(corners).mean(1)
    race = np.zeros(len(c), bool)
    x0, x1, z0 = BORE
    if model == "trk_tunnelexit1":
        # the bore's lining past the portal, up to the race bore's own wall
        race |= (c[:, 0] > x0) & (c[:, 0] < DIVIDER) & (c[:, 2] > z0 + 0.4)
    if model == "trk_streettunnel4":
        # the bore's floor past the one row of street that reaches under the new tunnel's floor
        race |= (corners_z(corners) > z0 + 3.5) & (c[:, 2] < 150)
    if model == "trk_tunnel1wall1":
        # the bore's tube out over the bay. The race tube is in the same model but joined to it
        # nowhere, so each connected piece goes whole to the line most of it lies nearer
        dr, _ = seg_distance(c[:, [0, 2]], route)
        ds, _ = seg_distance(c[:, [0, 2]], stub)
        near = (ds < dr) & (c[:, 2] > z0) & (c[:, 2] < 150)
        piece = pieces(corners)
        race |= (np.bincount(piece, near) / np.bincount(piece))[piece] > 0.5
    if model.startswith(("trk_mountain", "trk_dunes", "trk_sidewalk", "wld_")):
        # ground and props the new tunnel passes through
        path = tunnel_path()
        d, k = seg_distance(c[:, [0, 2]], path)
        roof = tunnel_floor(path)[k] + TUNNEL_HEIGHT + ROOF_SLAB + 0.1
        race |= (d < tunnel_halves(path)[k] + 1.5) & (c[:, 1] < roof) & (c[:, 0] < 600)
    return race


# ------------------------------------------------------------------ the neck's ground
def casino_shore(a):
    return 240.0 + 12.0 * np.sin(3.0 * a + 0.7) + 8.0 * np.sin(5.0 * a + 2.1)


def casino_ground(x, z):
    """casino.gd _ground: lawn inside the shore, then the island's beach rings."""
    a = np.arctan2(-z, x)
    past = np.hypot(x, z) - casino_shore(a)
    rings = [(0.0, DECK), (24.0, 1.1), (40.0, 0.15), (55.0, -2.5), (80.0, -7.0), (140.0, -9.0)]
    h = np.full_like(x, -9.0)
    h[past <= 0] = DECK
    for (o0, h0), (o1, h1) in zip(rings[:-1], rings[1:]):
        m = (past > o0) & (past <= o1)
        h[m] = h0 + (h1 - h0) * (past[m] - o0) / (o1 - o0)
    return h


def lawn(x):
    lo, hi, top = RISE
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return DECK + (top - DECK) * t * t * (3 - 2 * t)


def neck_distance(x, z):
    """Signed distance to the joined lawn (casino lawn or the neck's rounded box)."""
    x0, x1, z0, z1, r = NECK
    cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    hx, hz = (x1 - x0) / 2 - r, (z1 - z0) / 2 - r
    qx, qz = np.abs(x - cx) - hx, np.abs(z - cz) - hz
    box = np.hypot(np.maximum(qx, 0), np.maximum(qz, 0)) + np.minimum(np.maximum(qx, qz), 0) - r
    island = np.hypot(x, z) - casino_shore(np.arctan2(-z, x))
    return np.minimum(box, island)


def neck_ground(x, z):
    d = neck_distance(x, z)
    top = lawn(x)
    h = np.where(d <= 0, top, -9.0)
    prev = (0.0, top)
    for off, hh in BANDS:
        m = (d > prev[0]) & (d <= off)
        h0 = prev[1] if np.ndim(prev[1]) == 0 else prev[1][m]
        h[m] = h0 + (hh - h0) * (d[m] - prev[0]) / (off - prev[0])
        prev = (off, hh)
    return h, d


def sunshine_ground(prims, x0, z0, w, h, res):
    """Highest BR1 ground surface (streets, sand, rock, mountain) per cell, NaN where there is none."""
    keep = ("Street", "Sand", "Mountain", "Sidewalk", "Finishline")
    tl = []
    for p in prims:
        if not any(k in p.material["name"] for k in keep) or "Transparent" in p.mesh:
            continue
        P = to_local(p.attrs["POSITION"])
        tl.append((0, (P, p.indices.reshape(-1, 3))))
    H, _ = topdown.raster(tl, x0, z0, w, h, res)
    return H


def bake(prims):
    gx0, gx1, gz0, gz1, step = GRID
    nx, nz = int((gx1 - gx0) / step) + 1, int((gz1 - gz0) / step) + 1
    xs = gx0 + np.arange(nx) * step
    zs = gz0 + np.arange(nz) * step
    X, Z = np.meshgrid(xs, zs)
    # BR1 ground at 1 m, sampled at the grid's vertices (max over the 3x3 m around each)
    res = 1.0
    w, hgt = int(gx1 - gx0) + 3, int(gz1 - gz0) + 3
    Hs = sunshine_ground(prims, gx0 - 1, gz0 - 1, w, hgt, res)
    Hpad = np.where(np.isnan(Hs), -np.inf, Hs)
    ix = ((X - gx0 + 1) / res).astype(int)
    iz = ((Z - gz0 + 1) / res).astype(int)
    S = np.full(X.shape, -np.inf)
    for dz in (-1, 0, 1):
        for dx in (-1, 0, 1):
            S = np.maximum(S, Hpad[np.clip(iz + dz, 0, hgt - 1), np.clip(ix + dx, 0, w - 1)])
    S[np.isinf(S)] = np.nan

    road = road_path()
    run = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(road, axis=0), axis=1))])
    surface = np.array([lawn(np.array([rx + ox for ox in (-ROAD_HALF, 0, ROAD_HALF)])).max() for rx, _ in road]) + 0.06
    # out of the trench at a steady climb, then on the lawn
    road_y = np.minimum(surface, DIP_Y + run * RAMP)
    trench = [[round(float(x), 2), round(float(y), 3), round(float(z), 2), round(float(top + 0.19), 3)]
              for (x, z), y, top in zip(road, road_y, surface) if top - y > 0.15]

    G, D = neck_ground(X.ravel(), Z.ravel())
    G, D = G.reshape(X.shape), D.reshape(X.shape)
    C = casino_ground(X.ravel(), Z.ravel()).reshape(X.shape)
    V = G.copy()
    hidden = np.zeros(X.shape, bool)
    under_casino = G <= C + 0.03
    V[under_casino] = C[under_casino] - 0.06
    hidden |= under_casino
    under_sun = ~np.isnan(S) & (S >= G - 0.03)
    V[under_sun] = np.minimum(V[under_sun], S[under_sun] - 0.15)
    hidden |= under_sun
    # keep the ground under the road
    dr, k = seg_distance(np.stack([X.ravel(), Z.ravel()], 1), road)
    dr, k = dr.reshape(X.shape), k.reshape(X.shape)
    # (not along the trench: its cells are left out below and its walls' coping covers them)
    near = (dr < ROAD_HALF + 1.5) & (k >= len(trench) - 1)
    ry = np.minimum(road_y[k], road_y[np.minimum(k + 1, len(road) - 1)])
    V[near] = np.minimum(V[near], ry[near] - 0.1)
    # and over the tunnel where it runs under the neck and the beach road
    tun = tunnel_path()
    floor = tunnel_floor(tun)
    dt, kt = seg_distance(np.stack([X.ravel(), Z.ravel()], 1), tun)
    dt, kt = dt.reshape(X.shape), kt.reshape(X.shape)
    over = (dt < tunnel_halves(tun)[kt] + 1.5) & (floor[kt] < FLOOR - 1.0) & (X > TUNNEL[-1][0] + 0.5)
    V[over] = np.maximum(V[over], floor[kt][over] + TUNNEL_HEIGHT + ROOF_SLAB + 0.08)

    # the trench runs along the neck's straight; cells over it are not drawn
    assert all(abs(t[2] - trench[0][2]) < 0.01 for t in trench)
    tx0, tx1, tz = trench[-1][0] + 1.0, trench[0][0], trench[0][2]

    def in_trench(x, z):
        return tx0 < x < tx1 and abs(z - tz) < ROAD_HALF + TRENCH_CLEAR

    cells = []
    for j in range(nz - 1):
        row = []
        for i in range(nx - 1):
            q = (slice(j, j + 2), slice(i, i + 2))
            # the island's own ground covers these; BR1's ground is too uneven to rely on, so under
            # Sunshine the neck stays in place just below it
            cx, cz = X[q].mean(), Z[q].mean()
            if in_trench(cx, cz) or under_casino[q].all() or (V[q] <= -8.95).all():
                row.append(".")
            elif D[q].max() > -1.0 or X[q].max() > 322.0 or V[q].min() < DECK - 0.2:
                row.append("s")
            else:
                row.append("g")
        cells.append("".join(row))

    pad_y = float(road_y[np.argmin(np.linalg.norm(road - np.array(PAD), axis=1))])
    data = {
        "grid": {"x0": gx0, "z0": gz0, "step": step, "nx": nx, "nz": nz,
                 "h": [round(float(v), 2) for v in V.ravel()], "cells": cells},
        "road": [[round(float(x), 2), round(float(y), 3), round(float(z), 2)] for (x, z), y in zip(road, road_y)],
        "road_half": ROAD_HALF,
        "trench": trench,
        "tunnel": [[round(float(x), 2), round(float(y), 3), round(float(z), 2), round(float(hw), 3)]
                   for (x, z), y, hw in zip(tun, floor, tunnel_halves(tun))],
        "tunnel_height": TUNNEL_HEIGHT,
        "roof_slab": ROOF_SLAB,
        "pad": [PAD[0], round(pad_y, 3), PAD[1]],
        "pad_along": list(PAD_ALONG),
        "far_seal": list(FAR_SEAL),
    }
    json.dump(data, open(OUT, "w"), separators=(",", ":"))
    drawn = sum(r.count("g") + r.count("s") for r in cells)
    print("link: grid %dx%d, %d cells drawn, road %d points (%.0f m), tunnel %d points (%.0f m)" % (
        nx, nz, drawn, len(road), np.linalg.norm(np.diff(road, axis=0), axis=1).sum(),
        len(tun), np.linalg.norm(np.diff(tun, axis=0), axis=1).sum()))


# ------------------------------------------------------------------ closing BR1's hollow hills
CLIFF_MODELS = ("trk_mountain1", "trk_mountain2", "trk_mountain3")
CLIFF_FOOT = -2.0          # casino frame; the sea is at 0
CLIFF_MIN_TOP = 1.5
# rows of the hill texture (Mountain_Texture) holding bare rock: just under the grass to the foot
ROCK_V = (0.54, 0.99)


def cliffs(track, glbio):
    """BR1's hills are one-sided slopes whose far edge just stops in the air: the race never looked
    at them from behind, but the open world does (from the bay, and they would show the new tunnel).
    Hang a cliff from every open edge that is high up and faces open water, down into the sea."""
    others = []
    for p in track:
        if "Transparent" in p.mesh or "InvisibleWall" in p.mesh:
            continue
        others.append(p)
    x0, z0, res = 200.0, -300.0, 1.0
    w, h = 700, 700
    out = []
    for p in track:
        model = p.mesh[len("Br1Sunshine_"):]
        if model not in CLIFF_MODELS:
            continue
        tl = [(0, (to_local(q.attrs["POSITION"]), q.indices)) for q in others if q is not p]
        H, _ = topdown.raster(tl, x0, z0, w, h, res)
        own, _ = topdown.raster([(0, (to_local(p.attrs["POSITION"]), p.indices))], x0, z0, w, h, res)
        P = to_local(p.attrs["POSITION"])
        key = np.round(P, 3)
        _, weld = np.unique(key, axis=0, return_inverse=True)
        weld = weld.ravel()
        edges = {}
        for t in p.indices:
            for i in range(3):
                a, b, c = t[i], t[(i + 1) % 3], t[(i + 2) % 3]
                k = tuple(sorted((weld[a], weld[b])))
                edges.setdefault(k, []).append((a, b, c))
        pos, nrm, uv, uv2, tris = [], [], [], [], []
        for k, uses in edges.items():
            if len(uses) != 1:
                continue
            a, b, c = uses[0]
            A, B, Cc = P[a], P[b], P[c]
            if min(A[1], B[1]) < CLIFF_MIN_TOP:
                continue
            mid = (A + B) / 2
            along = np.array([B[0] - A[0], B[2] - A[2]])
            if np.linalg.norm(along) < 1e-6:
                continue
            side = np.array([-along[1], along[0]]) / np.linalg.norm(along)
            if side @ np.array([Cc[0] - mid[0], Cc[2] - mid[2]]) > 0:
                side = -side
            blocked = False
            for dist in (3.0, 8.0, 14.0):
                q = np.array([mid[0], mid[2]]) + side * dist
                i, j = int((q[0] - x0) / res), int((q[1] - z0) / res)
                if 0 <= i < w and 0 <= j < h and not np.isnan(H[j, i]) and H[j, i] > 1.0:
                    blocked = True
                    break
            # a thin tip of hill would only get a free-standing wall: leave those as BR1 made them
            q = np.array([mid[0], mid[2]]) - side * 12.0
            i, j = int((q[0] - x0) / res), int((q[1] - z0) / res)
            if blocked or not (0 <= i < w and 0 <= j < h) or np.isnan(own[j, i]):
                continue
            n = len(pos)
            flat = abs(along[0]) >= abs(along[1])
            for v in (a, b):
                top = P[v]
                foot = np.array([top[0] + side[0] * 0.5, CLIFF_FOOT, top[2] + side[1] * 0.5])
                # the rock half of the hill texture, about 25 m across, top just under the grass
                u = (top[0] if flat else top[2]) / 25.0
                for q, tv in ((top, ROCK_V[0]), (foot, ROCK_V[1])):
                    pos.append(q)
                    nrm.append([side[0], 0.0, side[1]])
                    uv.append([u, tv])
                    if "TEXCOORD_1" in p.attrs:
                        uv2.append(p.attrs["TEXCOORD_1"][v])
            # (a top, a foot, b top, b foot)
            tris += [[n, n + 1, n + 3], [n, n + 3, n + 2]]
        if not tris:
            continue
        pos = np.array(pos)
        port = np.stack([445.0 - pos[:, 0], pos[:, 1] - 5.0, -pos[:, 2]], -1)
        nrm = np.array(nrm)
        attrs = {"POSITION": port, "NORMAL": np.stack([-nrm[:, 0], nrm[:, 1], -nrm[:, 2]], -1),
                 "TEXCOORD_0": np.array(uv)}
        if uv2:
            attrs["TEXCOORD_1"] = np.array(uv2)
        out.append(glbio.Prim(p.mesh + "Cliff", p.material, attrs, np.array(tris, np.int64)))
        print("cliff under %s: %d open edges closed" % (model, len(tris) // 2))
    return out
