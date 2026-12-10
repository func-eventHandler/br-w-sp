"""Minimal reader for the ASCII FBX 6.1 files written by Lingo Decompiler (developer tool)."""
import re
import numpy as np


def _numbers(text):
    return np.array([float(v) for v in text.replace("\n", " ").replace("\t", " ").split(",") if v.strip()])


def _array(body, key):
    m = re.search(r"\n\s*%s:\s*([-0-9eE.,\s]+?)(?=\n\s*[A-Za-z]+:|\n\s*\}|\s*$)" % key, body)
    return _numbers(m.group(1)) if m else None


def _block(text, start):
    """Return the text between the brace that opens at/after start and its partner."""
    i = text.index("{", start)
    depth, j = 0, i
    while True:
        c = text[j]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return text[i + 1:j], j + 1
        j += 1


def read(path):
    text = open(path, encoding="latin1").read()
    models, materials, textures = {}, {}, {}
    for m in re.finditer(r'\n\tModel: "Model::([^"]+)", "([^"]+)"', text):
        body, _ = _block(text, m.end())
        name, kind = m.group(1), m.group(2)
        props = {}
        for p in re.finditer(r'Property: "(Lcl [A-Za-z]+)", "[^"]*", "[^"]*",([-0-9eE.,]+)', body):
            props[p.group(1)] = [float(v) for v in p.group(2).split(",")]
        model = {"name": name, "kind": kind, "props": props}
        if kind == "Mesh":
            model["vertices"] = _array(body, "Vertices").reshape(-1, 3)
            model["polys"] = _array(body, "PolygonVertexIndex").astype(np.int64)
            uv = re.search(r"LayerElementUV: 0 \{", body)
            if uv:
                ub, _ = _block(body, uv.start())
                model["uv"] = _array(ub, "UV").reshape(-1, 2)
                model["uv_index"] = _array(ub, "UVIndex").astype(np.int64)
            nb = re.search(r"LayerElementNormal: 0 \{", body)
            if nb:
                nbody, _ = _block(body, nb.start())
                model["normals"] = _array(nbody, "Normals").reshape(-1, 3)
                model["normal_mapping"] = re.search(r'MappingInformationType: "([^"]+)"', nbody).group(1)
        models[name] = model
    for m in re.finditer(r'\n\tMaterial: "Material::([^"]+)"', text):
        body, _ = _block(text, m.end())
        materials[m.group(1)] = body
    for m in re.finditer(r'\n\tTexture: "Texture::([^"]+)"', text):
        body, _ = _block(text, m.end())
        f = re.search(r'RelativeFilename: "([^"]*)"', body) or re.search(r'FileName: "([^"]*)"', body)
        textures[m.group(1)] = f.group(1) if f else ""
    links = re.findall(r'Connect: "OO", "([^"]+)", "([^"]+)"', text)
    return models, materials, textures, links
