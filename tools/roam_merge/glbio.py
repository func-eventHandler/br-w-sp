"""Read and write the simple GLB files produced by the BR4 world converter.

Every mesh is one node without transform, positions are already in world space.
Primitives carry POSITION, NORMAL, optional TEXCOORD_0/1 and uint indices.
"""
import json, struct
import numpy as np

CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


class Prim:
    __slots__ = ("mesh", "material", "attrs", "indices")

    def __init__(self, mesh, material, attrs, indices):
        self.mesh = mesh          # mesh/node name
        self.material = material  # material dict (copied verbatim)
        self.attrs = attrs        # {"POSITION": (n,3) float64, ...}
        self.indices = indices    # (m,3) int64


def read(path):
    data = open(path, "rb").read()
    jlen = struct.unpack_from("<I", data, 12)[0]
    gj = json.loads(data[20:20 + jlen])
    binary = data[20 + jlen + 8:]

    def acc(i):
        a = gj["accessors"][i]
        bv = gj["bufferViews"][a["bufferView"]]
        dt = np.dtype(CT[a["componentType"]])
        n = NC[a["type"]]
        off = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        stride = bv.get("byteStride", 0)
        if stride and stride != dt.itemsize * n:
            raw = np.frombuffer(binary, np.uint8, count=stride * a["count"], offset=off).reshape(a["count"], stride)
            return raw[:, :dt.itemsize * n].copy().view(dt).reshape(a["count"], n)
        return np.frombuffer(binary, dt, count=a["count"] * n, offset=off).reshape(a["count"], n).copy()

    prims = []
    for node in gj["nodes"]:
        if "mesh" not in node:
            continue
        assert "matrix" not in node and "translation" not in node and "rotation" not in node
        mesh = gj["meshes"][node["mesh"]]
        for p in mesh["primitives"]:
            attrs = {k: acc(v).astype(np.float64) for k, v in p["attributes"].items()}
            idx = acc(p["indices"]).reshape(-1, 3).astype(np.int64) if "indices" in p else \
                np.arange(len(attrs["POSITION"])).reshape(-1, 3)
            mat = gj["materials"][p["material"]] if "material" in p else None
            prims.append(Prim(mesh.get("name", node.get("name", "")), mat, attrs, idx))
    return prims


def write(path, prims, generator="BR4 roam merge"):
    """prims: list of Prim. Meshes keep their name; primitives with the same mesh name are grouped."""
    gj = {"asset": {"version": "2.0", "generator": generator}, "scene": 0, "scenes": [{"nodes": []}],
          "nodes": [], "meshes": [], "materials": [], "accessors": [], "bufferViews": [], "buffers": []}
    blob = bytearray()
    mat_index = {}

    def add_view(arr, target):
        nonlocal blob
        while len(blob) % 4:
            blob += b"\x00"
        off = len(blob)
        b = arr.tobytes()
        blob += b
        gj["bufferViews"].append({"buffer": 0, "byteOffset": off, "byteLength": len(b), "target": target})
        return len(gj["bufferViews"]) - 1

    def add_acc(arr, kind, comp, target, minmax=False):
        view = add_view(arr, target)
        a = {"bufferView": view, "componentType": comp, "count": int(arr.shape[0]), "type": kind}
        if minmax:
            a["min"] = arr.min(0).astype(float).tolist()
            a["max"] = arr.max(0).astype(float).tolist()
        gj["accessors"].append(a)
        return len(gj["accessors"]) - 1

    meshes = {}
    for p in prims:
        if len(p.indices) == 0:
            continue
        # drop unreferenced vertices
        used = np.unique(p.indices)
        remap = np.full(len(p.attrs["POSITION"]), -1, np.int64)
        remap[used] = np.arange(len(used))
        idx = remap[p.indices].astype(np.uint32).reshape(-1)
        attrs = {}
        for k, v in p.attrs.items():
            arr = np.ascontiguousarray(v[used].astype(np.float32))
            kind = {2: "VEC2", 3: "VEC3", 4: "VEC4"}[arr.shape[1]]
            attrs[k] = add_acc(arr, kind, 5126, 34962, minmax=(k == "POSITION"))
        ind = add_acc(idx.reshape(-1, 1), "SCALAR", 5125, 34963)
        prim = {"attributes": attrs, "indices": ind}
        if p.material is not None:
            key = p.material["name"]
            if key not in mat_index:
                mat_index[key] = len(gj["materials"])
                gj["materials"].append(dict(p.material))
            prim["material"] = mat_index[key]
        meshes.setdefault(p.mesh, []).append(prim)
    for name, plist in meshes.items():
        gj["meshes"].append({"name": name, "primitives": plist})
        gj["nodes"].append({"name": name, "mesh": len(gj["meshes"]) - 1})
        gj["scenes"][0]["nodes"].append(len(gj["nodes"]) - 1)
    while len(blob) % 4:
        blob += b"\x00"
    gj["buffers"].append({"byteLength": len(blob)})
    js = json.dumps(gj, separators=(",", ":")).encode()
    while len(js) % 4:
        js += b" "
    out = struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob))
    out += struct.pack("<II", len(js), 0x4E4F534A) + js
    out += struct.pack("<II", len(blob), 0x004E4942) + bytes(blob)
    open(path, "wb").write(out)
