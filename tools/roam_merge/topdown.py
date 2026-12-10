"""Top-down height rasteriser for the regional world meshes.

usage: python topdown.py OUT.png RES  WORLD[:dx:dy:dz] ...
Writes a colour heightmap PNG (and OUT.npy with heights) covering all given worlds,
each shifted by its optional offset. Sea/Waves/InvisibleWall/Transparent parts are skipped.
"""
import sys, zlib, struct, json, os
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import glbmesh

ROOT = os.path.join(os.path.dirname(__file__), "..", "..", "worlds")
SKIP = ("Sea", "Waves", "InvisibleWall", "Transparent", "Pool")


def raster(tris_list, x0, z0, w, h, res):
    H = np.full((h, w), np.nan, np.float32)
    S = np.full((h, w), -1, np.int8)  # source index
    for src, (pw, tri) in tris_list:
        P = pw[tri]  # n,3,3
        px = (P[:, :, 0] - x0) / res
        pz = (P[:, :, 2] - z0) / res
        for k in range(len(P)):
            xs, zs, ys = px[k], pz[k], P[k, :, 1]
            ax, bx = int(np.floor(xs.min())), int(np.ceil(xs.max()))
            az, bz = int(np.floor(zs.min())), int(np.ceil(zs.max()))
            ax, az = max(ax, 0), max(az, 0)
            bx, bz = min(bx, w - 1), min(bz, h - 1)
            if bx < ax or bz < az:
                continue
            gx, gz = np.meshgrid(np.arange(ax, bx + 1) + 0.5, np.arange(az, bz + 1) + 0.5)
            x1, x2, x3 = xs; z1, z2, z3 = zs
            d = (z2 - z3) * (x1 - x3) + (x3 - x2) * (z1 - z3)
            if abs(d) < 1e-9:
                continue
            l1 = ((z2 - z3) * (gx - x3) + (x3 - x2) * (gz - z3)) / d
            l2 = ((z3 - z1) * (gx - x3) + (x1 - x3) * (gz - z3)) / d
            l3 = 1 - l1 - l2
            m = (l1 >= -0.01) & (l2 >= -0.01) & (l3 >= -0.01)
            if not m.any():
                continue
            y = l1 * ys[0] + l2 * ys[1] + l3 * ys[2]
            sub = H[az:bz + 1, ax:bx + 1]
            ss = S[az:bz + 1, ax:bx + 1]
            upd = m & (np.isnan(sub) | (y > sub))
            sub[upd] = y[upd]
            ss[upd] = src
    return H, S


def png(path, rgb):
    h, w, _ = rgb.shape
    raw = b"".join(b"\x00" + rgb[r].tobytes() for r in range(h))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) +
                           chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def colour(H, S, lo=None, hi=None):
    lo = np.nanmin(H) if lo is None else lo
    hi = np.nanmax(H) if hi is None else hi
    t = np.clip((H - lo) / max(hi - lo, 1), 0, 1)
    t = np.nan_to_num(t, nan=0)
    # simple ramp: dark blue -> green -> yellow -> white
    stops = np.array([[20, 40, 120], [40, 150, 60], [230, 220, 60], [250, 250, 250]], float)
    f = t * 3
    i = np.clip(f.astype(int), 0, 2)
    r = f - i
    rgb = stops[i] * (1 - r[..., None]) + stops[i + 1] * r[..., None]
    # hillshade
    gz, gx = np.gradient(np.nan_to_num(H, nan=lo))
    shade = np.clip(1 - 0.08 * (gx - gz), 0.5, 1.3)
    rgb = rgb * shade[..., None]
    tint = np.array([[1, 1, 1], [1, .8, .8], [.8, .8, 1], [.8, 1, .8], [1, 1, .7]])
    rgb = rgb * tint[np.clip(S, 0, 4)]
    rgb[np.isnan(H)] = [0, 0, 0]
    return np.clip(rgb, 0, 255).astype(np.uint8)


def main():
    out, res = sys.argv[1], float(sys.argv[2])
    worlds = []
    for spec in sys.argv[3:]:
        name, *off = spec.split(":")
        off = np.array([float(v) for v in off] if off else [0, 0, 0])
        parts = glbmesh.load(os.path.join(ROOT, "geometry", "World%s.glb" % name))
        tris = [(p[2] + off, p[3]) for p in parts if not any(s in p[0] for s in SKIP)]
        worlds.append((name, off, tris))
    allp = np.concatenate([t[0] for w in worlds for t in w[2]])
    x0, z0 = allp[:, 0].min() - 20, allp[:, 2].min() - 20
    x1, z1 = allp[:, 0].max() + 20, allp[:, 2].max() + 20
    w, h = int((x1 - x0) / res) + 1, int((z1 - z0) / res) + 1
    tl = [(i, t) for i, wd in enumerate(worlds) for t in wd[2]]
    H, S = raster(tl, x0, z0, w, h, res)
    rgb = colour(H, S)
    # markers
    for i, (name, off, _) in enumerate(worlds):
        lay = json.load(open(os.path.join(ROOT, "layouts", "World%s.json" % name)))
        for k, v in lay["markers"].items():
            hot = ("To" in k or "From" in k or "Door" in k) and not k.endswith("PickUp")
            col = [255, 0, 255] if hot else ([255, 255, 255] if k.startswith("SafeHouse") else None)
            if col is None:
                continue
            for e in v:
                cx, cz = int((e[0] + off[0] - x0) / res), int((e[2] + off[2] - z0) / res)
                rgb[max(cz - 3, 0):cz + 4, max(cx - 3, 0):cx + 4] = col
        for road in lay.get("traffic", {}).values():
            for p in road:
                cx, cz = int((p[0] + off[0] - x0) / res), int((p[2] + off[2] - z0) / res)
                if 0 <= cx < w and 0 <= cz < h:
                    rgb[cz, cx] = [255, 60, 0]
    png(out, rgb)
    np.save(out.replace(".png", ".npy"), H)
    json.dump({"x0": float(x0), "z0": float(z0), "res": res, "w": w, "h": h}, open(out.replace(".png", ".json"), "w"))
    print(out, w, h, "x0", x0, "z0", z0, "y", np.nanmin(H), np.nanmax(H))


if __name__ == "__main__":
    main()
