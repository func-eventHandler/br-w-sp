"""Generated geometry for the merged roam world.

* A uniform sea of 250 m tiles copied from a City sea tile replaces the five regional seas.
* Terrain between the City's north-east headland and the Snow region. Snow was authored as a
  floating island whose covered tunnel tubes wind through empty space. The new terrain starts at
  the base of the surrounding cliffs, buries the tubes (so they become a long tunnel from the City)
  and slopes into the sea. It is solved as a membrane (Laplace equation) with the tube roofs as
  lower bounds, smoothed and roughened with noise.
* The region lookup grid used at runtime (minimap, music, fog, traffic labels).
"""
import numpy as np
from scipy import ndimage, sparse
from scipy.sparse.linalg import spsolve
import glbio

SEA_TILE = 250.0
GRID_CELL = 64.0
SKIP = ("Sea", "Waves", "InvisibleWall", "Transparent", "Pool")

CELL = 8.0            # terrain resolution (m)
REACH = 420.0         # how far terrain extends from the Snow geometry
# On the south side, facing the City beach and the Jungle, the slope ends much sooner so the
# coast drops steeply and stays clear of both. Blended in over SOUTH_BLEND (z, world metres).
SOUTH_REACH = 130.0
SOUTH_BLEND = (-3050.0, -2850.0)
SEABED = -14.0        # terrain height at the outer edge of the skirt
TUBE_COVER = 9.0      # rock above a buried tube roof
CHUNK = 32            # cells per terrain mesh chunk
TUCK_RINGS = 3        # cells of terrain carried on under neighbouring geometry


def bounds(region_prims):
    lo = np.array([1e9, 1e9, 1e9]); hi = -lo
    for prims in region_prims.values():
        for p in prims:
            P = p.attrs["POSITION"][np.unique(p.indices)]
            lo = np.minimum(lo, P.min(0)); hi = np.maximum(hi, P.max(0))
    return lo, hi


# ---------------------------------------------------------------- sea
def sea(template, lo, hi, margin=1500.0):
    P0 = template.attrs["POSITION"]
    origin = P0.min(0)
    x0 = np.floor((lo[0] - margin) / SEA_TILE) * SEA_TILE
    z0 = np.floor((lo[2] - margin) / SEA_TILE) * SEA_TILE
    x1 = np.ceil((hi[0] + margin) / SEA_TILE) * SEA_TILE
    z1 = np.ceil((hi[2] + margin) / SEA_TILE) * SEA_TILE
    prims = []
    for x in np.arange(x0, x1, SEA_TILE):
        for z in np.arange(z0, z1, SEA_TILE):
            attrs = {k: v.copy() for k, v in template.attrs.items()}
            attrs["POSITION"] = P0 - [origin[0], 0, origin[2]] + [x, 0, z]
            prims.append(glbio.Prim("%d_%d_RoamSea" % (x, z), template.material, attrs, template.indices.copy()))
    return prims


# ---------------------------------------------------------------- rasterising
def raster_minmax(tris, x0, z0, w, h, res):
    """Top and bottom surface heights per cell for a list of (P, idx) meshes."""
    top = np.full((h, w), -np.inf)
    bot = np.full((h, w), np.inf)
    for P, idx in tris:
        T = P[idx]
        # sample each triangle densely enough: centroid + vertices + edge midpoints
        pts = np.concatenate([T, T.mean(1, keepdims=True), (T[:, [0, 1, 2]] + T[:, [1, 2, 0]]) / 2], 1).reshape(-1, 3)
        # large triangles need interior samples too
        big = np.linalg.norm(T.max(1) - T.min(1), axis=1) > res * 1.5
        if big.any():
            B = T[big]
            n = 12
            u, v = np.meshgrid(np.linspace(0, 1, n), np.linspace(0, 1, n))
            m = (u + v) <= 1
            u, v = u[m], v[m]
            S = B[:, 0, None] * (1 - u - v)[None, :, None] + B[:, 1, None] * u[None, :, None] + B[:, 2, None] * v[None, :, None]
            pts = np.concatenate([pts, S.reshape(-1, 3)])
        gx = ((pts[:, 0] - x0) / res).astype(int)
        gz = ((pts[:, 2] - z0) / res).astype(int)
        ok = (gx >= 0) & (gx < w) & (gz >= 0) & (gz < h)
        gx, gz, y = gx[ok], gz[ok], pts[ok, 1]
        np.maximum.at(top, (gz, gx), y)
        np.minimum.at(bot, (gz, gx), y)
    return top, bot


def region_meshes(prims):
    return [(p.attrs["POSITION"], p.indices) for p in prims if not any(s in p.mesh for s in SKIP)]


# ---------------------------------------------------------------- solving
def solve_membrane(fixed, value, lower, unknown, smooth_iter=3):
    """Laplace with Dirichlet cells and lower bounds on some unknowns (active-set)."""
    h, w = unknown.shape
    ids = -np.ones((h, w), np.int64)
    ids[unknown] = np.arange(unknown.sum())
    active = np.zeros_like(unknown)
    result = value.copy()
    for _ in range(12):
        free = unknown & ~active
        n = int(unknown.sum())
        rows, cols, data = [], [], []
        rhs = np.zeros(n)
        zz, xx = np.nonzero(unknown)
        k = ids[zz, xx]
        # pinned unknowns (active lower bound)
        pin = active[zz, xx]
        rows.append(k[pin]); cols.append(k[pin]); data.append(np.ones(pin.sum()))
        rhs[k[pin]] = lower[zz[pin], xx[pin]]
        zf, xf, kf = zz[~pin], xx[~pin], k[~pin]
        diag = np.zeros(len(kf))
        for dz, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            nz, nx = zf + dz, xf + dx
            inside = (nz >= 0) & (nz < h) & (nx >= 0) & (nx < w)
            nzc, nxc = np.clip(nz, 0, h - 1), np.clip(nx, 0, w - 1)
            is_u = inside & unknown[nzc, nxc]
            is_f = inside & ~unknown[nzc, nxc]
            diag += inside
            rows.append(kf[is_u]); cols.append(ids[nzc[is_u], nxc[is_u]]); data.append(-np.ones(is_u.sum()))
            np.add.at(rhs, kf[is_f], value[nzc[is_f], nxc[is_f]])
        rows.append(kf); cols.append(kf); data.append(diag)
        A = sparse.csr_matrix((np.concatenate(data), (np.concatenate(rows), np.concatenate(cols))), shape=(n, n))
        x = spsolve(A, rhs)
        result[unknown] = x[ids[unknown]]
        violate = unknown & ~active & (result < lower - 1e-3)
        if not violate.any():
            break
        active |= violate
    return result


def fbm(shape, seed=7, octaves=5, base=48.0):
    rng = np.random.default_rng(seed)
    out = np.zeros(shape)
    amp, total = 1.0, 0.0
    scale = base
    for _ in range(octaves):
        g = rng.standard_normal((int(shape[0] / scale) + 3, int(shape[1] / scale) + 3))
        z = ndimage.zoom(g, scale, order=3)[:shape[0], :shape[1]]
        out += amp * z
        total += amp
        amp *= 0.5
        scale /= 2
        if scale < 1:
            break
    return out / total


# ---------------------------------------------------------------- terrain
def terrain(region_prims):
    snow = region_meshes(region_prims["Snow"])
    others = {r: region_meshes(p) for r, p in region_prims.items() if r != "Snow"}
    allP = np.concatenate([P[np.unique(i)] for P, i in snow])
    x0, z0 = allP[:, 0].min() - REACH - 4 * CELL, allP[:, 2].min() - REACH - 4 * CELL
    x1, z1 = allP[:, 0].max() + REACH + 4 * CELL, allP[:, 2].max() + REACH + 4 * CELL
    w, h = int((x1 - x0) / CELL) + 1, int((z1 - z0) / CELL) + 1
    s_top, s_bot = raster_minmax(snow, x0, z0, w, h, CELL)
    o_top = np.full((h, w), -np.inf); o_bot = np.full((h, w), np.inf)
    city_mask = np.zeros((h, w), bool)
    for r, meshes in others.items():
        t, b = raster_minmax(meshes, x0, z0, w, h, CELL)
        o_top = np.maximum(o_top, t); o_bot = np.minimum(o_bot, b)
        if r == "City":
            city_mask |= np.isfinite(t)
    snow_mask = ndimage.binary_closing(np.isfinite(s_top), np.ones((3, 3)))
    snow_mask &= np.isfinite(s_top) | ndimage.binary_dilation(np.isfinite(s_top))
    other_mask = np.isfinite(o_top)
    # tubes and galleries: thin strips of Snow geometry
    land = ndimage.binary_opening(snow_mask, np.ones((9, 9)))
    land = ndimage.binary_fill_holes(land) & snow_mask | land
    thin = snow_mask & ~land
    # Snow cells inside holes of the island (chasms) stay untouched
    reach = ndimage.distance_transform_edt(~snow_mask) * CELL
    cz = z0 + (np.arange(h) + 0.5) * CELL
    south = np.clip((cz - SOUTH_BLEND[0]) / (SOUTH_BLEND[1] - SOUTH_BLEND[0]), 0, 1)
    south = south * south * (3 - 2 * south)
    limit = (REACH + (SOUTH_REACH - REACH) * south)[:, None]
    domain = (reach <= limit) & ~(land | other_mask)
    # do not grow terrain into the middle of the island's chasms (they keep their own walls)
    holes = ndimage.binary_fill_holes(land) & ~land
    domain &= ~holes
    unknown = domain.copy()
    fixed = ~unknown
    value = np.full((h, w), SEABED)
    # boundary values: base of neighbouring cliffs
    base = np.where(np.isfinite(s_bot), s_bot, np.inf)
    base = np.minimum(base, np.where(np.isfinite(o_bot), o_bot, np.inf))
    value[np.isfinite(base) & fixed] = np.maximum(base[np.isfinite(base) & fixed], SEABED)
    lower = np.full((h, w), -np.inf)
    tube = thin & np.isfinite(s_top)
    lower[tube] = s_top[tube] + TUBE_COVER
    # a little shoulder around each tube so its walls are fully covered
    near = ndimage.grey_dilation(np.where(tube, s_top + TUBE_COVER - 2, -np.inf), footprint=np.ones((5, 5)))
    cover = np.maximum(lower, near)
    lower = np.maximum(lower, np.where(unknown, near, -np.inf))
    H = solve_membrane(fixed, value, lower, unknown)
    # soften the membrane's creases and add rock detail, then restore constraints
    soft = ndimage.gaussian_filter(H, 2.0)
    H = np.where(unknown, soft, H)
    rise = np.clip(H - SEABED, 0, None)
    ridged = 1.0 - np.abs(fbm((h, w), seed=11, base=40.0)) * 2.2
    noise = (0.6 * fbm((h, w)) + 0.55 * ridged) * np.clip(rise * 0.32, 0, 45)
    edge = np.clip(ndimage.distance_transform_edt(unknown) / 4.0, 0, 1)
    H = np.where(unknown, H + noise * edge, H)
    H = np.where(unknown, np.maximum(H, lower), H)
    # snowiness: 0 near the City, 1 near Snow or up high
    d_city = ndimage.distance_transform_edt(~city_mask) * CELL
    d_snow = ndimage.distance_transform_edt(~snow_mask) * CELL
    snowy = np.clip(d_city / (d_city + d_snow + 1e-6) * 1.4 - 0.2, 0, 1)
    snowy = np.maximum(snowy, np.clip((H - 140) / 80, 0, 1))
    top = np.fmax(np.where(np.isfinite(s_top), s_top, np.nan), np.where(np.isfinite(o_top), o_top, np.nan))
    return mesh_terrain(H, unknown, value, x0, z0, snowy, base, cover, top, tube)


def mesh_terrain(H, unknown, value, x0, z0, snowy, base, cover, top, tube):
    h, w = H.shape
    # vertices exist for unknown cells and TUCK_RINGS rings of their neighbours: the terrain carries
    # on underneath the regions' own edges, so a gap between such an edge and the 8 m grid shows
    # ground instead of open sea (aircraft see every one of them)
    ring = ndimage.binary_dilation(unknown, np.ones((3, 3)), iterations=TUCK_RINGS)
    Y = np.where(unknown, H, value)
    # tuck ring vertices that sit under existing geometry slightly below it
    tuck = ring & ~unknown & np.isfinite(base)
    Y = np.where(tuck, value - 1.5, Y)
    # vertices next to a buried tube must stay above it as well
    Y = np.where(ring & np.isfinite(cover), np.maximum(Y, cover), Y)
    # ...but beyond the first ring, under a region's own surface (not a tube), the terrain never
    # rises above that surface, so it cannot stand up through ridges and slopes
    first = ndimage.binary_dilation(unknown, np.ones((3, 3)))
    cap = ring & ~first & ~unknown & ~tube & np.isfinite(top)
    Y = np.where(cap, np.minimum(Y, top - 1.0), Y)
    gz, gx = np.mgrid[0:h, 0:w]
    X = x0 + (gx + 0.5) * CELL
    Z = z0 + (gz + 0.5) * CELL
    # normals from the height field
    dzy, dxy = np.gradient(np.where(ring, Y, ndimage.grey_dilation(Y, size=3)), CELL)
    N = np.stack([-dxy, np.ones_like(Y), -dzy], -1)
    N /= np.linalg.norm(N, axis=-1, keepdims=True)
    prims = []
    material = {"name": "RoamTerrain~none~solid", "doubleSided": True}
    for cz in range(0, h - 1, CHUNK):
        for cx in range(0, w - 1, CHUNK):
            sz = slice(cz, min(cz + CHUNK + 1, h))
            sx = slice(cx, min(cx + CHUNK + 1, w))
            r = ring[sz, sx]; u = unknown[sz, sx]
            hh, ww = r.shape
            quads = r[:-1, :-1] & r[1:, :-1] & r[:-1, 1:] & r[1:, 1:]
            if not quads.any():
                continue
            vid = np.arange(hh * ww).reshape(hh, ww)
            qz, qx = np.nonzero(quads)
            a = vid[qz, qx]; b = vid[qz, qx + 1]; c = vid[qz + 1, qx]; d = vid[qz + 1, qx + 1]
            idx = np.concatenate([np.stack([a, c, b], 1), np.stack([b, c, d], 1)])
            P = np.stack([X[sz, sx], Y[sz, sx], Z[sz, sx]], -1).reshape(-1, 3)
            attrs = {"POSITION": P,
                     "NORMAL": N[sz, sx].reshape(-1, 3),
                     "TEXCOORD_0": np.stack([X[sz, sx], Z[sz, sx]], -1).reshape(-1, 2) / 24.0,
                     "COLOR_0": np.stack([snowy[sz, sx], np.zeros((hh, ww)), np.zeros((hh, ww)), np.ones((hh, ww))], -1).reshape(-1, 4)}
            prims.append(glbio.Prim("%02d_%02d_RoamTerrain" % (cx // CHUNK, cz // CHUNK), material, attrs, idx))
    return prims


# ---------------------------------------------------------------- roads through the terrain
ROAD_HALF = 9.0       # metres each side of a lane kept clear of terrain
ROAD_LOW = 0.15       # terrain this little above the lane may stay


def clear_roads(prims, lanes, region_prims):
    """Cuts the generated terrain out of road tunnels. Where the terrain passes from covering a
    tunnel's roof to running under its floor it drops straight through the bore; the part of those
    triangles between floor and roof is removed."""
    import road_scan
    from seam_fix import BelowSurface, _split
    L = road_scan.lane_points(lanes)
    T = np.concatenate([p.attrs["POSITION"][p.indices] for r in ("Snow", "City") for p in region_prims[r]
                        if not any(k in p.mesh for k in SKIP)])
    cut = 0
    for prim in prims:
        if "RoamTerrain" not in prim.mesh or not len(prim.indices):
            continue
        P = prim.attrs["POSITION"]
        Q = P[prim.indices]
        lo, hi = Q.reshape(-1, 3).min(0) - ROAD_HALF, Q.reshape(-1, 3).max(0) + ROAD_HALF
        near = L[((L > lo) & (L < hi)).all(1)]
        if not len(near):
            continue
        span = {}
        roofs = None
        for p in near:
            for i in road_scan.crosses(Q, p, ROAD_HALF, ROAD_LOW, 4.5):
                if roofs is None:
                    m = (T.min(1) < hi + 10).all(1) & (T.max(1) > lo - 10).all(1)
                    roofs = BelowSurface(T[m])
                over = [h for h in roofs.heights(p[0], p[2]) if h > p[1] + 3.5]
                # in the open, or under a roof too high to be a tunnel's, only car height is cleared
                roof = min(over) if over and min(over) < p[1] + 20 else p[1] + 7.0
                a, b = span.get(i, (np.inf, -np.inf))
                span[i] = (min(a, p[1] + ROAD_LOW), max(b, roof + 1.0))
        if not span:
            continue
        cut += len(span)
        attrs = {k: list(v) for k, v in prim.attrs.items()}
        new = []
        for i, (floor, roof) in span.items():
            tri = prim.indices[i]
            poly = [(P[k].copy(), {int(k): 1.0}) for k in tri]
            low, rest = _split(poly, 1, floor)
            _, high = _split(rest, 1, roof) if len(rest) >= 3 else (None, [])
            for piece in (low, high):
                if len(piece) < 3:
                    continue
                ids = []
                for pos, w in piece:
                    for k in attrs:
                        attrs[k].append(pos if k == "POSITION" else sum(prim.attrs[k][j] * t for j, t in w.items()))
                    ids.append(len(attrs["POSITION"]) - 1)
                new += [[ids[0], ids[j], ids[j + 1]] for j in range(1, len(ids) - 1)]
        keep = np.ones(len(prim.indices), bool)
        keep[list(span)] = False
        prim.attrs = {k: np.array(v, np.float64) for k, v in attrs.items()}
        prim.indices = np.concatenate([prim.indices[keep], np.array(new, np.int64).reshape(-1, 3)])
    print("terrain triangles cut out of roads", cut)


# ---------------------------------------------------------------- region lookup
def raster_owner(region_prims, lo, hi, cell):
    w = int(np.ceil((hi[0] - lo[0]) / cell)) + 1
    h = int(np.ceil((hi[2] - lo[2]) / cell)) + 1
    owner = np.full((h, w), -1, np.int16)
    names = list(region_prims.keys())
    for i, name in enumerate(names):
        for p in region_prims[name]:
            if any(s in p.mesh for s in SKIP):
                continue
            C = p.attrs["POSITION"][p.indices].mean(1)
            gx = ((C[:, 0] - lo[0]) / cell).astype(int)
            gz = ((C[:, 2] - lo[2]) / cell).astype(int)
            sel = owner[gz, gx] < 0
            owner[gz[sel], gx[sel]] = i
    _, (iz, ix) = ndimage.distance_transform_edt(owner < 0, return_indices=True)
    filled = owner[iz, ix]
    rows = ["".join(names[v][0] for v in row) for row in filled]
    return {"origin": [float(lo[0]), float(lo[2])], "cell": cell, "codes": {n[0]: n for n in names}, "rows": rows}


def build(region_prims, sea_template, place):
    lo, hi = bounds(region_prims)
    extra = sea(sea_template, lo, hi)
    ground = terrain(region_prims)
    print("terrain chunks", len(ground), "tris", sum(len(p.indices) for p in ground))
    grid = raster_owner(region_prims, lo, hi, GRID_CELL)
    return extra + ground, grid
