"""Joins the City's wide pier to the narrower Desert bridge (developer tool, used by merge_roam.py).

The City deck is 40 m wide and ended square against the 22 m Desert deck, so its outer lanes ran off
over open water. A tapered piece on each side now leads them into the bridge: the City's own lane
texture squeezed to the taper, with a concrete parapet along the outside.
"""
import numpy as np
import glbio
from seam_fix import Surface

Z0, Z1 = -176.8, -159.0                # the City deck's end; where the taper meets the Desert parapet
SIDES = [(1402.4, 1411.2), (1442.4, 1433.5)]   # (City deck edge, Desert deck edge)
ROWS, COLS = 12, 4
# parapet cross-section: (metres outwards, height above the deck)
PROFILE = [(-0.03, -0.3), (-0.03, 0.64), (0.45, 0.64), (0.45, -3.0), (-9.0, -3.0)]
PARAPET_FROM = -186.0                  # the City's own parapet is broken off from here on


def _affine(prim, tri, axes):
    """Linear map from two position axes to each texture coordinate set, from one triangle."""
    P = prim.attrs["POSITION"][prim.indices[tri]][:, axes]
    M = np.linalg.inv(np.column_stack([P, np.ones(3)]))
    return {k: M @ prim.attrs[k][prim.indices[tri]] for k in ("TEXCOORD_0", "TEXCOORD_1")}


def _pick(prims, kind, test):
    """The triangle passing `test` with the largest extent along z."""
    best = None
    for p in prims:
        if not p.mesh.endswith(kind):
            continue
        T = p.attrs["POSITION"][p.indices]
        lo, hi = T.min(1), T.max(1)
        ok = np.nonzero(test(lo, hi))[0]
        for i in ok:
            size = hi[i, 2] - lo[i, 2]
            if best is None or size > best[0]:
                best = (size, p, i, lo[i], hi[i])
    return best[1:]


def taper(city, desert):
    # the last stub of the City's broken cables, welded into the parapet below it
    for p in city:
        if p.mesh.endswith("CityBuildings"):
            Q = p.attrs["POSITION"][p.indices]
            stub = (Q[:, :, 0].min(1) > 1395) & (Q[:, :, 0].max(1) < 1450) & (Q[:, :, 2].min(1) > -188.5)                 & (Q[:, :, 2].max(1) < -175) & (Q[:, :, 1].max(1) > 57)
            p.indices = p.indices[~stub]
    # the Desert's first cables and hangers come down where the taper now is: nothing above the
    # parapets stays between the deck's end and the first tower
    for p in desert:
        if p.mesh.endswith("DesertBuildings"):
            Q = p.attrs["POSITION"][p.indices]
            C = Q.mean(1)
            wire = (np.abs(C[:, 0] - 1422) < 25) & (C[:, 2] > -190) & (C[:, 2] < -153.95)                 & ((Q[:, :, 1].max(1) > 59.5) | ((C[:, 2] < -161) & (Q[:, :, 1].min(1) > 56.9)))
            p.indices = p.indices[~wire]
    T = np.concatenate([p.attrs["POSITION"][p.indices] for p in desert if p.mesh.endswith("DesertStreet")])
    C = T.mean(1)
    deck = Surface(T[(np.abs(C[:, 0] - 1422) < 30) & (C[:, 2] > -200) & (C[:, 2] < -100)])
    T = np.concatenate([p.attrs["POSITION"][p.indices] for p in city if p.mesh.endswith("CityStreet")])
    C = T.mean(1)
    road = Surface(T[(np.abs(C[:, 0] - 1422) < 30) & (C[:, 2] > -260) & (C[:, 2] < -150)])
    zs = np.linspace(Z0, Z1, ROWS + 1)
    ys = np.array([deck.top(1422.0, z + 0.05) for z in zs])
    out = []
    for n, (wide, narrow) in enumerate(SIDES):
        sign = np.sign(wide - narrow)          # outwards
        edge = wide + (narrow - wide) * (zs - Z0) / (Z1 - Z0)
        # road: the City's outer lanes mirrored past its end and squeezed into the taper
        prim, tri, lo, hi = _pick(city, "CityStreet", lambda lo, hi: (np.abs(np.where(sign < 0, lo[:, 0], hi[:, 0]) - wide) < 0.2)
                                  & (hi[:, 2] > Z0 - 0.5) & (lo[:, 1] > 50) & (hi[:, 0] - lo[:, 0] > 5))
        uv = _affine(prim, tri, [0, 2])
        P, S = [], []
        for e, z, y in zip(edge, zs, ys):
            for t in np.linspace(0, 1, COLS + 1):
                P.append([e + (narrow - e) * t, y, z])
                S.append([wide + (narrow - wide) * t, 2 * Z0 - z, 1.0])
        out.append(_grid("06_01_StitchTaper%d_WorldCityStreet" % n, prim, P, S, uv, ROWS + 1, COLS + 1, [0.0, 1.0, 0.0]))
        # (the parapet starts a little before the taper, along the City deck)
        pz = np.concatenate([[PARAPET_FROM, (PARAPET_FROM + Z0) / 2], zs])
        py = np.array([road.top((wide * 3 + narrow) / 4, min(z, Z0 - 0.05)) for z in pz[:2]] + list(ys))
        pe = np.concatenate([[wide, wide], edge])
        # parapet and side beam: the concrete of the City's own parapet
        prim, tri, lo, hi = _pick(city, "CityBuildings", lambda lo, hi: (np.abs((lo[:, 0] + hi[:, 0]) / 2 - wide) < 0.6)
                                  & (hi[:, 0] - lo[:, 0] < 0.3) & (lo[:, 1] > 50) & (hi[:, 1] - lo[:, 1] > 3)
                                  & (lo[:, 2] > -206) & (hi[:, 2] < Z0))
        uv = _affine(prim, tri, [2, 1])
        # positions inside that face: along its length, and down from its sloping top edge
        Q = prim.attrs["POSITION"][prim.indices[tri]]
        slope = 0.08
        top = (Q[:, 1] - slope * Q[:, 2]).max()
        run = np.concatenate([[0.0], np.cumsum([np.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(PROFILE, PROFILE[1:])])])
        for k, (a, b) in enumerate(zip(PROFILE, PROFILE[1:])):
            P, S = [], []
            for e, z, y in zip(pe, pz, py):
                at = lo[2] + (hi[2] - lo[2]) * (z - pz[0]) / (Z1 - pz[0])
                for (o, h), r in ((a, 0.0), (b, min(run[k + 1] - run[k], 3.0))):
                    x = e + sign * o
                    if o < -1:                  # underside reaches in to the Desert deck
                        x = narrow
                    P.append([x, y + h, z])
                    S.append([at, top + slope * at - 0.2 - r, 1.0])
            normal = [[-sign, 0, 0], [0, 1, 0], [sign, 0, 0], [0, -1, 0]][k]
            out.append(_grid("06_01_StitchTaper%d%d_WorldCityBuildings" % (n, k), prim, P, S, uv, len(pz), 2, normal))
    return out


def _grid(name, like, P, S, uv, rows, cols, normal):
    P, S = np.array(P, float), np.array(S, float)
    i = np.arange(rows * cols).reshape(rows, cols)
    a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, :-1].ravel(), i[1:, 1:].ravel()
    idx = np.concatenate([np.stack([a, c, b], 1), np.stack([b, c, d], 1)])
    n = np.cross(P[idx[0, 1]] - P[idx[0, 0]], P[idx[0, 2]] - P[idx[0, 0]])
    if np.dot(n, normal) < 0:
        idx = idx[:, ::-1]
    attrs = {"POSITION": P, "NORMAL": np.tile(np.array(normal, float), (len(P), 1)),
             "TEXCOORD_0": S @ uv["TEXCOORD_0"], "TEXCOORD_1": S @ uv["TEXCOORD_1"]}
    return glbio.Prim(name, like.material, attrs, idx)
