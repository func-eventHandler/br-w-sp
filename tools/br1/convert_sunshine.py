"""Convert Burnin' Rubber 1's Sunshine City track for the port (developer tool).

    python tools/br1/convert_sunshine.py EXPORT_DIR

EXPORT_DIR is a Lingo Decompiler export of BR1's Data/SunshineTrackData.cct (Shockwave 3D as FBX,
Text and Bitmaps, one subfolder per type). The light map coordinates come from the SunshineLightmap
text member and each material's light map from SunshineEvents (BR1's main movie):

    Shockwave3D/Sunshine.fbx, SunshineWayPoints.fbx, Text/SunshineLightmap.txt, Textures/*.png

Writes, from the project folder:

    worlds/geometry/Br1Sunshine.glb        city, streets, tunnels, dunes, props (used in roam and the race)
    worlds/geometry/Br1SunshineRace.glb    BR1's own water, background boats and invisible walls (race only)
    worlds/textures/Br1Sunshine*.png       diffuse textures and light maps
    worlds/layouts/Br1Sunshine.json        race layout: both tiles, three laps of waypoints, grid, finish

BR1 is Z-up in metres; the port is Y-up with -Z forward, so (x, y, z) becomes (x, z, -y). The track
keeps BR1's water at y = -5; worlds place it 5 m up so that water meets their sea.

The open world (Br1Sunshine.glb) keeps the track barriers, drops the race's direction arrows and
chevron boards and opens BR1's blocked second bore on the south avenue; sunshine_link.py describes the new
tunnel, the land joining the casino island and the road, and writes roam/casino/sunshine_link.json.
Everything the open world drops moves to Br1SunshineRace.glb, so the race looks as it did in BR1.
resplit_sunshine.py changes that split without needing the export.
"""
import json, os, shutil, sys
import numpy as np
from scipy.spatial.transform import Rotation

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "roam_merge"))
import fbx_ascii
import glbio
import sunshine_link

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
PREFIX = "Br1Sunshine"
LAPS = 3

# material -> (texture, light map) from the W3D shaders and SunshineEvents' AssignTexture lines
MATERIALS = {
    "Misc_Material": ("Misc_Texture", None),
    "Trees_Material": ("Trees_Texture", None),
    "TreesAlpha_Material": ("Trees_Texture", None),
    "Sideboard_Material": ("Sideboard_Texture", None),
    "Street_Material": ("Street_Texture", "trk_floorLightingMap"),
    "StreetTunnel_Material": ("Street_Texture", "trk_tunnelLightingMap"),
    "TunnelExits_Material": ("Tunnel_Texture", "trk_tunnelexitsLightingMap"),
    "Tunnel_Material": ("Tunnel_Texture", "trk_tunnelLightingMap"),
    "Arrow_Material": ("Arrow0_Texture", None),
    "Phallus_Material": ("Mountain_Texture", "trk_dunesLightingMap"),
    "Sand_Material": ("Sand_Texture", "trk_dunesLightingMap"),
    "Buildings_Material": ("Buildings_Texture", "wld_buildingsLightingMap"),
    "Cruiseship_Material": ("Cruiseship_Texture", None),
    "Mountain_Material": ("Mountain_Texture", "trk_mountainLightingMap"),
    "Sidewalk_Material": ("Sidewalk_Texture", "trk_sidewalkLightingMap"),
    "Finishline_Material": ("Finishline_Texture", "trk_dunesLightingMap"),
    "Sailvessel_Material": ("Sailvessel_Texture", None),
    "Water_Material": ("Water_Texture", None),
    "InvisibleWall_Material": ("Misc_Texture", None),
}
# textures with an alpha channel that BR1 draws cut out
CUTOUT = {"Trees_Texture", "Arrow0_Texture", "Sailvessel_Texture"}
# race-only parts: the roam world has its own sea and no invisible walls. The track barriers (rails,
# poles, boards, cones) stand in both; only what points the way round the lap is left out of the
# open world: the floating arrows and the yellow chevron boards.
RACE_ONLY = {"trk_water", "trk_invisiblewall", "wld_sailvessels",
             "trk_signslongyellow1forward", "trk_signslongyellow2forward", "trk_signscurveforward",
             "trk_arrow1forward", "trk_arrow2forward", "trk_arrow3forward"}
# never converted: BR1's sky dome, far water and the mirror-image reflections under the boats
SKIP = {"trk_sky", "trk_waterbackground", "wld_sailvesselsreflection", "wld_cruiseshipreflection",
        "Particle View 01"}
NO_COLLISION_MATERIALS = {"Trees_Material", "TreesAlpha_Material", "Arrow_Material", "Sailvessel_Material"}


def to_port(v):
    v = np.asarray(v, float)
    return np.stack([v[..., 0], v[..., 2], -v[..., 1]], -1)


def model_matrix(props):
    rot = Rotation.from_euler("xyz", props.get("Lcl Rotation", [0, 0, 0]), degrees=True)
    return rot, np.array(props.get("Lcl Scaling", [1, 1, 1])), np.array(props.get("Lcl Translation", [0, 0, 0]))


def lightmaps(path):
    text = open(path, encoding="latin1").read()
    names, data = json.loads(text[text.index("[["):].replace("\\\n", ""))
    return {n: np.array(d[0], float) for n, d in zip(names, data)}


def convert(export):
    shock = os.path.join(export, "Shockwave3D")
    models, _, _, links = fbx_ascii.read(os.path.join(shock, "Sunshine.fbx"))
    material_of = {b[len("Model::"):]: a[len("Material::"):] for a, b in links if a.startswith("Material::")}
    lm = lightmaps(os.path.join(export, "Text", "SunshineLightmap.txt"))
    items = []
    textures = set()
    for name, m in models.items():
        if m["kind"] != "Mesh" or name in SKIP or name.lower().endswith("reverse"):
            continue
        material = material_of.get(name)
        if material not in MATERIALS:
            print("skip (material %s)" % material, name)
            continue
        diffuse, lightmap = MATERIALS[material]
        rot, scale, move = model_matrix(m["props"])
        polys = m["polys"]
        corners = np.where(polys < 0, -polys - 1, polys)
        ends = np.flatnonzero(polys < 0)
        starts = np.concatenate([[0], ends[:-1] + 1])
        tris = []
        for s, e in zip(starts, ends):
            for k in range(s + 1, e):
                tris.append((s, k, k + 1))
        tris = np.array(tris, np.int64)
        # BR1 winds clockwise seen from the front; the port draws both sides, keep glTF order anyway
        tris = tris[:, [0, 2, 1]]
        pos = rot.apply(m["vertices"] * scale) + move
        P = to_port(pos)[corners]
        normals = m.get("normals")
        if normals is not None:
            if m.get("normal_mapping") == "ByPolygonVertex":
                N = normals
            else:
                N = normals[corners]
            N = to_port(rot.apply(N / scale))
            N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
        else:
            N = np.zeros_like(P); N[:, 1] = 1
        uvi = m["uv_index"]
        UV = m["uv"][uvi].copy()
        UV[:, 1] = 1.0 - UV[:, 1]
        attrs = {"POSITION": P, "NORMAL": N, "TEXCOORD_0": UV}
        bake = "none"
        if lightmap and name in lm:
            table = lm[name]
            UV2 = table[np.minimum(uvi, len(table) - 1)].copy()
            UV2[:, 1] = 1.0 - UV2[:, 1]
            attrs["TEXCOORD_1"] = UV2
            bake = PREFIX + lightmap
            textures.add(lightmap)
        textures.add(diffuse)
        mode = "alpha" if diffuse in CUTOUT else "solid"
        mesh = PREFIX + "_" + name
        if material == "InvisibleWall_Material":
            mesh = PREFIX + "_" + name + "InvisibleWall"
        elif name == "trk_invfloor":
            mesh += "Collision"
        elif material in NO_COLLISION_MATERIALS:
            mesh += "Transparent"
        binding = "%s%s~%s~%s" % (PREFIX, diffuse, bake, mode)
        items.append((name, mesh, {"name": binding, "doubleSided": True}, attrs, tris))
    # the open world keeps the rest of each model but for the triangles sunshine_link moves out
    route = sunshine_link.to_local(waypoints(export))[:, [0, 2]]
    route = np.vstack([route, route[:1]])
    stub_item = next(i for i in items if i[0] == "trk_streettunnel4")
    stub = sunshine_link.to_local(stub_item[3]["POSITION"][stub_item[4]].mean(1))[:, [0, 2]]
    stub = stub[stub[:, 1] < 150]
    stub = stub[np.argsort(stub[:, 1])]
    track, race = [], []
    for name, mesh, material, attrs, tris in items:
        if name in RACE_ONLY:
            race.append(glbio.Prim(mesh, material, attrs, tris))
            continue
        out = sunshine_link.triangles_for_race(name, attrs["POSITION"][tris], route, stub)
        if out.any():
            print("roam drops %4d of %5d triangles of %s" % (out.sum(), len(tris), name))
            race.append(glbio.Prim(mesh, material, attrs, tris[out]))
        if (~out).any():
            track.append(glbio.Prim(mesh, material, attrs, tris[~out]))
    track += sunshine_link.cliffs(track, glbio)
    geo = os.path.join(ROOT, "worlds", "geometry")
    glbio.write(os.path.join(geo, PREFIX + ".glb"), track, "BR1 Sunshine conversion")
    glbio.write(os.path.join(geo, PREFIX + "Race.glb"), race, "BR1 Sunshine conversion")
    for t in sorted(textures):
        shutil.copyfile(os.path.join(export, "Textures", t + ".png"),
                        os.path.join(ROOT, "worlds", "textures", PREFIX + t + ".png"))
    print("track parts", len(track), "race parts", len(race), "textures", len(textures))
    sunshine_link.bake(track)
    return models


def waypoints(export):
    models = fbx_ascii.read(os.path.join(export, "Shockwave3D", "SunshineWayPoints.fbx"))[0]
    rows = sorted((int("".join(c for c in n if c.isdigit())), m["props"]["Lcl Translation"])
                  for n, m in models.items() if n.startswith("Waypoint"))
    return to_port(np.array([p for _, p in rows]))


def yaw_quat(forward):
    """Quaternion turning the port's -Z forward onto `forward` (flat)."""
    f = np.array([forward[0], 0.0, forward[2]])
    f /= np.linalg.norm(f)
    yaw = np.arctan2(-f[0], -f[2])
    return [0.0, float(np.sin(yaw / 2)), 0.0, float(np.cos(yaw / 2))]


def layout(export, models):
    W = waypoints(export)
    finish = to_port(np.array(models["trk_finishline"]["props"]["Lcl Translation"]))
    # the finish line lies between two waypoints; laps start at the first waypoint after it
    along = np.einsum("ij,ij->i", W - finish, np.roll(W, -1, 0) - W)
    after = int(np.argmin(np.where(along > 0, np.linalg.norm(W - finish, axis=1), np.inf)))
    loop = np.roll(W, -after, 0)
    route = np.vstack([loop] * LAPS + [finish[None, :]])
    route[:, 1] += 0.0
    ahead = loop[1] - loop[0]
    q = yaw_quat(ahead)
    fwd = ahead / np.linalg.norm(ahead)
    side = np.array([-fwd[2], 0.0, fwd[0]])
    grid = {}
    slots = [("Player1Start_Object", -10.0, -3.5), ("AI1Start_Object", -10.0, 3.5),
             ("AI2Start_Object", -20.0, -3.5), ("AI3Start_Object", -20.0, 3.5)]
    for key, back, lateral in slots:
        p = finish + fwd * back + side * lateral
        p[1] = loop[0][1] + 0.6
        grid[key] = [[round(float(v), 4) for v in p] + [round(v, 6) for v in q]]
    marker = lambda p: [[round(float(v), 4) for v in p] + [round(v, 6) for v in q]]
    data = {
        "tiles": [[PREFIX, [0, 0, 0], False], [PREFIX + "Race", [0, 0, 0], False]],
        "route": [[round(float(v), 4) for v in p] for p in route],
        "markers": dict(grid, FinishLine_Object=marker(finish), StartLine_Object=marker(finish)),
    }
    json.dump(data, open(os.path.join(ROOT, "worlds", "layouts", PREFIX + ".json"), "w"), separators=(",", ":"))
    print("route", len(route), "lap length %.1f m" % np.linalg.norm(np.diff(np.vstack([loop, loop[:1]]), axis=0), axis=1).sum())


if __name__ == "__main__":
    export = sys.argv[1]
    layout(export, convert(export))
