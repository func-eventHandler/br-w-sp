"""Minimal GLB reader: returns world-space triangles per mesh node (no materials)."""
import json, struct, sys
import numpy as np

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load(path):
    data = open(path, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    gj = json.loads(data[20:20 + jlen])
    bin_off = 20 + jlen + 8
    binary = data[bin_off:]

    def acc(i):
        a = gj["accessors"][i]
        bv = gj["bufferViews"][a["bufferView"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        dt = np.dtype(CT[a["componentType"]])
        n = NC[a["type"]]
        stride = bv.get("byteStride", 0)
        if stride and stride != dt.itemsize * n:
            raw = np.frombuffer(binary, np.uint8, count=stride * a["count"], offset=off).reshape(a["count"], stride)
            return raw[:, :dt.itemsize * n].copy().view(dt).reshape(a["count"], n)
        return np.frombuffer(binary, dt, count=a["count"] * n, offset=off).reshape(a["count"], n)

    def mat(node):
        if "matrix" in node:
            return np.array(node["matrix"], float).reshape(4, 4).T
        m = np.eye(4)
        t = node.get("translation", [0, 0, 0]); r = node.get("rotation", [0, 0, 0, 1]); s = node.get("scale", [1, 1, 1])
        x, y, z, w = r
        R = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)],
                      [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                      [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])
        m[:3, :3] = R * np.array(s)
        m[:3, 3] = t
        return m

    out = []

    def walk(i, parent):
        node = gj["nodes"][i]
        m = parent @ mat(node)
        if "mesh" in node:
            mesh = gj["meshes"][node["mesh"]]
            for p in mesh["primitives"]:
                pos = acc(p["attributes"]["POSITION"]).astype(float)
                idx = acc(p["indices"]).reshape(-1) if "indices" in p else np.arange(len(pos))
                pw = pos @ m[:3, :3].T + m[:3, 3]
                mat_name = gj["materials"][p["material"]]["name"] if "material" in p else ""
                out.append((mesh.get("name", node.get("name", "")), mat_name, pw, idx.reshape(-1, 3)))
        for c in node.get("children", []):
            walk(c, m)

    for r in gj["scenes"][gj.get("scene", 0)]["nodes"]:
        walk(r, np.eye(4))
    return out


if __name__ == "__main__":
    for path in sys.argv[1:]:
        parts = load(path)
        allp = np.concatenate([p[2] for p in parts])
        print(path, len(parts), "parts", allp.min(0).round(1), allp.max(0).round(1))
        for name, mname, pw, tri in sorted(parts, key=lambda q: -len(q[3]))[:60]:
            print("  %-40s %-50s tris=%6d min=%s max=%s" % (name, mname, len(tri), pw.min(0).round(0), pw.max(0).round(0)))
