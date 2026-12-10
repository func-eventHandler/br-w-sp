"""Re-split the converted Sunshine City between the open world and the race (developer tool).

    python tools/br1/resplit_sunshine.py

Applies convert_sunshine.RACE_ONLY and sunshine_link.triangles_for_race to the two GLBs already in
worlds/geometry, so the split can be changed without the BR1 export. The geometry itself, the
textures and sunshine_link.json stay as convert_sunshine.py made them.
"""
import json, os, sys
import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "roam_merge"))
import glbio, sunshine_link
from convert_sunshine import PREFIX, LAPS, ROOT, RACE_ONLY

GEO = os.path.join(ROOT, "worlds", "geometry")


def model(mesh):
    name = mesh[len(PREFIX) + 1:]
    for suffix in ("InvisibleWall", "Transparent", "Collision"):
        name = name.removesuffix(suffix)
    return name


def main():
    parts = [glbio.read(os.path.join(GEO, PREFIX + n + ".glb")) for n in ("", "Race")]
    layout = json.load(open(os.path.join(ROOT, "worlds", "layouts", PREFIX + ".json")))["route"]
    lap = np.array(layout[:(len(layout) - 1) // LAPS])
    route = sunshine_link.to_local(lap)[:, [0, 2]]
    route = np.vstack([route, route[:1]])

    items, order, extra = {}, [], []
    for prims in parts:
        for p in prims:
            if not model(p.mesh).startswith(("trk_", "wld_")) or "cliff" in p.mesh.lower():
                extra.append(p)
                continue
            key = (p.mesh, p.material["name"])
            if key not in items:
                items[key] = []
                order.append(key)
            items[key].append(p)
    corners = np.concatenate([p.attrs["POSITION"][p.indices] for k in order for p in items[k]
                              if model(k[0]) == "trk_streettunnel4"])
    stub = sunshine_link.to_local(corners.mean(1))[:, [0, 2]]
    stub = stub[stub[:, 1] < 150]
    stub = stub[np.argsort(stub[:, 1])]

    track, race = [], []
    for key in order:
        group = items[key]
        attrs = {k: np.concatenate([p.attrs[k] for p in group]) for k in group[0].attrs}
        start = np.cumsum([0] + [len(p.attrs["POSITION"]) for p in group])
        tris = np.concatenate([p.indices + s for p, s in zip(group, start)])
        name = model(key[0])
        out = np.ones(len(tris), bool) if name in RACE_ONLY else \
            sunshine_link.triangles_for_race(name, attrs["POSITION"][tris], route, stub)
        if out.any():
            print("race only: %5d of %5d triangles of %s" % (out.sum(), len(tris), name))
        for keep, into in ((~out, track), (out, race)):
            if keep.any():
                used, idx = np.unique(tris[keep], return_inverse=True)
                into.append(glbio.Prim(key[0], group[0].material, {k: v[used] for k, v in attrs.items()},
                                       idx.reshape(-1, 3)))
    glbio.write(os.path.join(GEO, PREFIX + ".glb"), track + extra, "BR1 Sunshine conversion")
    glbio.write(os.path.join(GEO, PREFIX + "Race.glb"), race, "BR1 Sunshine conversion")
    print("track parts", len(track), "race parts", len(race), "kept as they are", [p.mesh for p in extra])


if __name__ == "__main__":
    main()
