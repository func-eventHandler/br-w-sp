"""Road-following routes through the seamless world, for play_test drive surveys.

usage: python route_plan.py OUT.json NAME x,y,z x,y,z [x,y,z ...] [NAME ...]
Each NAME is followed by two or more world points; the route goes through the road
(*Street) triangles of the merged Roam*.glb files from point to point. Output is
{"NAME": [[x,y,z], ...]} resampled every 8 m.
"""
import sys, os, json, heapq
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import glbio

GEO = os.path.join(os.path.dirname(__file__), "..", "..", "worlds", "geometry")
LINK = 3.0      # metres: triangles this close (vertex to vertex) are joined, across seams too
STEP = 8.0


def load():
    tris, other = [], []
    for name in ["RoamCity", "RoamIndustrial", "RoamDesert", "RoamSnow", "RoamJungle"]:
        for p in glbio.read(os.path.join(GEO, name + ".glb")):
            if not len(p.indices) or any(w in p.mesh for w in ("Waves", "Sea", "Pool")):
                continue
            P = p.attrs["POSITION"]
            Q = P[np.asarray(p.indices).reshape(-1, 3)]
            if "Street" not in p.mesh:
                other.append(Q)
                continue
            n = np.cross(Q[:, 1] - Q[:, 0], Q[:, 2] - Q[:, 0])
            up = np.abs(n[:, 1]) > 0.6 * np.linalg.norm(n, axis=1)   # drivable, not kerb faces
            tris.append(Q[up])
    return np.concatenate(tris), np.concatenate(other)


def obstacle_clearance(Q, O, C):
    """Horizontal distance (m) from each road triangle centre to anything solid at car height
    (0.6-3 m above that road) - the street meshes also run on under buildings and props."""
    from scipy import ndimage
    lo = np.minimum(Q.reshape(-1, 3).min(0), O.reshape(-1, 3).min(0))[[0, 2]] - 2
    hi = np.maximum(Q.reshape(-1, 3).max(0), O.reshape(-1, 3).max(0))[[0, 2]] + 2
    shape = tuple((hi - lo).astype(int) + 1)
    road = np.full(shape, np.nan, np.float32)
    # road height per 1 m cell, from samples over the road triangles
    def samples(T, spacing):
        edge = np.linalg.norm(T - np.roll(T, 1, axis=1), axis=2).max(1)
        n = np.clip(np.ceil(edge / spacing), 1, 60).astype(int)
        out = []
        for k in np.unique(n):
            Tk = T[n == k]
            u, v = np.meshgrid(np.arange(k + 1), np.arange(k + 1))
            m = u + v <= k
            a, b = (u[m] / k)[:, None], (v[m] / k)[:, None]
            W = np.stack([1 - a - b, a, b], 1)[..., 0]           # (S, 3)
            out.append(np.einsum("sk,tkd->tsd", W, Tk).reshape(-1, 3))
        return np.concatenate(out)
    R = samples(Q, 1.0)
    ij = ((R[:, [0, 2]] - lo)).astype(int)
    order = np.argsort(R[:, 1])                                   # highest deck wins
    road[ij[order, 0], ij[order, 1]] = R[order, 1]
    S = samples(O, 1.0)
    ij = ((S[:, [0, 2]] - lo)).astype(int)
    base = road[ij[:, 0], ij[:, 1]]
    hit = ~np.isnan(base) & (S[:, 1] > base + 0.6) & (S[:, 1] < base + 3.0)
    blocked = np.zeros(shape, bool)
    blocked[ij[hit, 0], ij[hit, 1]] = True
    dist = ndimage.distance_transform_edt(~blocked)
    c = ((C[:, [0, 2]] - lo)).astype(int)
    return dist[c[:, 0], c[:, 1]]


def clearance(Q, C):
    """Distance from each triangle centre to the nearest open road edge (kerb, wall foot,
    drop-off); edges shared by two road triangles are interior."""
    from scipy.spatial import cKDTree
    V = np.round(Q.reshape(-1, 3) / 0.05).astype(np.int64)
    keys = {}
    for t in range(len(Q)):
        for a, b in ((0, 1), (1, 2), (2, 0)):
            ka, kb = tuple(V[3 * t + a]), tuple(V[3 * t + b])
            k = (ka, kb) if ka < kb else (kb, ka)
            keys[k] = keys.get(k, 0) + 1
    samples = []
    for (ka, kb), n in keys.items():
        if n == 1:
            a, b = np.array(ka) * 0.05, np.array(kb) * 0.05
            m = max(1, int(np.linalg.norm(b - a) / 1.0))
            for f in np.linspace(0, 1, m + 1):
                samples.append(a + (b - a) * f)
    d, _ = cKDTree(np.array(samples)).query(C)
    return d


def graph(Q):
    C = Q.mean(1)
    cell = LINK
    buckets = {}
    for i, tri in enumerate(Q):
        for v in tri:
            buckets.setdefault(tuple(np.floor(v / cell).astype(int)), set()).add(i)
    adj = [set() for _ in range(len(Q))]
    for key, members in buckets.items():
        near = set()
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    near |= buckets.get((key[0] + dx, key[1] + dy, key[2] + dz), set())
        for i in members:
            adj[i] |= near
    for i in range(len(adj)):
        adj[i].discard(i)
    return C, adj


def nearest(C, p):
    d = np.linalg.norm(C - p, axis=1)
    return int(np.argmin(d))


def shortest(C, adj, a, b, clear):
    dist = {a: 0.0}
    prev = {}
    heap = [(0.0, a)]
    while heap:
        d, i = heapq.heappop(heap)
        if i == b:
            break
        if d > dist.get(i, 1e18):
            continue
        for j in adj[i]:
            # keep away from kerbs and walls; small penalty for climbing
            w = (np.linalg.norm(C[j] - C[i]) * (1.0 + 10.0 / (1.0 + clear[j]))
                 + 2.0 * abs(C[j][1] - C[i][1]))
            if d + w < dist.get(j, 1e18):
                dist[j] = d + w
                prev[j] = i
                heapq.heappush(heap, (d + w, j))
    if b not in prev and a != b:
        return None
    out = [b]
    while out[-1] != a:
        out.append(prev[out[-1]])
    return [C[i] for i in reversed(out)]


def resample(points):
    P = np.array(points)
    # smooth lane zig-zags, then even spacing
    for _ in range(6):
        P[1:-1] = 0.25 * P[:-2] + 0.5 * P[1:-1] + 0.25 * P[2:]
    seg = np.linalg.norm(np.diff(P, axis=0), axis=1)
    s = np.concatenate([[0], np.cumsum(seg)])
    out = []
    t = 0.0
    while t <= s[-1]:
        k = min(np.searchsorted(s, t, side="right") - 1, len(P) - 2)
        f = (t - s[k]) / max(seg[k], 1e-6)
        out.append((P[k] + (P[k + 1] - P[k]) * f).round(2).tolist())
        t += STEP
    return out


def main():
    out_path = sys.argv[1]
    jobs = {}
    name = None
    for arg in sys.argv[2:]:
        if "," in arg:
            jobs[name].append(np.array([float(v) for v in arg.split(",")]))
        else:
            name = arg
            jobs[name] = []
    Q, O = load()
    C, adj = graph(Q)
    obs = obstacle_clearance(Q, O, C)
    clear = np.minimum(clearance(Q, C), obs)
    for i in np.nonzero(obs < 1.5)[0]:          # under a building or prop: not drivable
        for j in adj[i]:
            adj[j].discard(i)
        adj[i] = set()
    print("blocked road triangles", int((obs < 1.5).sum()))
    print("road triangles", len(Q))
    routes = {}
    for name, stops in jobs.items():
        pts = []
        for a, b in zip(stops, stops[1:]):
            leg = shortest(C, adj, nearest(C, a), nearest(C, b), clear)
            if leg is None:
                print(name, "NO ROAD PATH between", a.tolist(), b.tolist())
                break
            pts += leg
        if pts:
            routes[name] = resample(pts)
            length = len(routes[name]) * STEP
            print(name, "waypoints", len(routes[name]), "length m", round(length))
    json.dump(routes, open(out_path, "w"))


if __name__ == "__main__":
    main()
