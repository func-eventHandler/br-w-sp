"""Combine the five free-roam regions into one seamless world.

    python tools/roam_merge/merge_roam.py            (from the Godot project folder)

Reads worlds/geometry/World<Region>.glb, worlds/layouts/World<Region>.json,
campaign/data/World<Region>_traffic.json and roam/detonator_targets.json, and writes:

  worlds/geometry/Roam<Region>.glb     region geometry in shared world coordinates, clipped/ramped
  worlds/geometry/RoamFiller.glb       generated terrain between City and Snow, Snow skirts, global sea
  (plus BR1's Br1Sunshine.glb next to the casino when tools/br1/convert_sunshine.py has made it)
  worlds/layouts/WorldRoam.json        tiles, merged markers and traffic paths
  campaign/data/WorldRoam_traffic.json merged traffic lanes
  roam/detonator_targets_roam.json     nuclear detonator targets in world coordinates
  worlds/roam_regions.json             region transforms and the region lookup grid

Region placement (City stays at the origin):
  Industrial  the shared western mountain registers to within ~0.25 m at (-2825.5, -0.8, 297.5)
  Desert      its causeway continues the City south pier; both are ramped from 28.6 m up to 93.1 m
  Snow        rotated so its tunnel tube continues the City tunnel inside the north-east headland,
              raised 50 m so the tunnel floors meet (52.9 m)
  Jungle      reached by boat across open sea east of the City harbour pier
"""
import json, math, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import glbio, filler, seam_fix, bridge_fix

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
REGIONS = ["City", "Industrial", "Desert", "Snow", "Jungle"]

# ---------------------------------------------------------------- placement
CITY_TUNNEL_END = np.array([1939.55, 52.91, -2674.1])   # centre of the tunnel floor's end edge
CITY_TUNNEL_YAW = -math.degrees(math.atan2(7.0, 18.7))   # end edge runs (18.7, 7.0): tunnel heads NNE
SNOW_PORTAL = np.array([881.0, 2.91, -133.1])            # right (driven) bore of the Snow tube

DESERT_JOIN_LOCAL_Z = -2626.35                           # first desert causeway vertex
CITY_PIER_END_Z = -176.8
# Jungle: open sea all round, so it can sit anywhere. Moved 250 m east and 200 m south of its
# first spot (3400, -1300) to leave more water between it and Snow's south coast.
JUNGLE_OFFSET = np.array([3650.0, 0.0, -1100.0])
JUNGLE_SHIFT = JUNGLE_OFFSET - np.array([3400.0, 0.0, -1300.0])


def yaw_matrix(deg):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    # Godot Basis(Vector3.UP, a): x' = x c + z s, z' = -x s + z c
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def placement():
    t = {}
    t["City"] = (0.0, np.zeros(3))
    # The two regions share a mountain; this lines the Industrial copy up with the City's (fitted on
    # ~300 matching vertices along the seam: the earlier (-2825.5, -0.8, 297.5) left the docks road
    # 1.1 m out of line where the copies meet).
    t["Industrial"] = (0.0, np.array([-2825.5 + 0.7311, -0.8 - 0.0479, 297.5 + 0.8282]))
    t["Desert"] = (0.0, np.array([1422.4 - 1116.2, 0.0, CITY_PIER_END_Z - DESERT_JOIN_LOCAL_Z]))
    yaw = CITY_TUNNEL_YAW
    rot = yaw_matrix(yaw)
    t["Snow"] = (yaw, CITY_TUNNEL_END - rot @ SNOW_PORTAL)
    t["Jungle"] = (0.0, JUNGLE_OFFSET)
    return t


PLACE = placement()


def to_world(region, p):
    yaw, off = PLACE[region]
    return np.asarray(p, float) @ yaw_matrix(yaw).T + off


def quat_yaw(deg):
    a = math.radians(deg) / 2
    return np.array([0.0, math.sin(a), 0.0, math.cos(a)])


def quat_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return np.array([aw * bx + ax * bw + ay * bz - az * by,
                     aw * by - ax * bz + ay * bw + az * bx,
                     aw * bz + ax * by - ay * bx + az * bw,
                     aw * bw - ax * bx - ay * by - az * bz])


# ---------------------------------------------------------------- desert bridge ramp
RAMP_X = (1360.0, 1485.0)
RAMP_Z = (-700.0, 470.0)       # city pier from the toll door to desert landfall
RAMP_Y = (28.6, 93.1)


def ramp_target(z):
    t = np.clip((z - RAMP_Z[0]) / (RAMP_Z[1] - RAMP_Z[0]), 0, 1)
    t = t * t * (3 - 2 * t)
    return RAMP_Y[0] + (RAMP_Y[1] - RAMP_Y[0]) * t


def ramp(region, P):
    """Bend the pier/causeway deck to the smooth ramp; pillars stretch, the sea stays put."""
    if region not in ("City", "Desert"):
        return P
    m = (P[:, 0] > RAMP_X[0]) & (P[:, 0] < RAMP_X[1]) & (P[:, 2] > RAMP_Z[0]) & (P[:, 2] < RAMP_Z[1] + 40)
    if region == "City":
        m &= P[:, 2] <= CITY_PIER_END_Z + 0.5
        base = RAMP_Y[0]
    else:
        m &= P[:, 2] >= CITY_PIER_END_Z - 0.5
        base = RAMP_Y[1]
    if not m.any():
        return P
    P = P.copy()
    delta = ramp_target(P[m, 2]) - base
    w = np.clip(P[m, 1] / base, 0, 1)
    P[m, 1] += delta * w
    return P


# ---------------------------------------------------------------- clipping
SEAM_X = 150.0          # City / Industrial seam inside the shared mountain
# The City's copy of the mountain only reaches x = 150 near the connecting road; along most of the
# seam it starts further east (about x = 168). East of the seam an Industrial triangle is therefore
# dropped only where the City has its own surface at about the same height (the duplicate copy);
# elsewhere it stays and closes the crack that a straight cut leaves.
SEAM_MARGIN = 2.5
SEAM_CELL = 2.0
SEAM_SAME = 3.0
_city_cover = None


def city_cover():
    """City top/bottom heights on a 2 m grid around the seam."""
    global _city_cover
    if _city_cover is None:
        x0, z0 = 100.0, -2800.0
        w, h = int(200 / SEAM_CELL), int(3500 / SEAM_CELL)
        meshes = [(p.attrs["POSITION"], p.indices) for p in glbio.read(os.path.join(ROOT, "worlds", "geometry", "WorldCity.glb"))
                  if not any(k in p.mesh for k in ("Sea", "Waves", "InvisibleWall", "Transparent", "Pool"))]
        top, bot = filler.raster_minmax(meshes, x0, z0, w, h, SEAM_CELL)
        _city_cover = (x0, z0, top, bot)
    return _city_cover


def duplicates_city(C):
    x0, z0, top, bot = city_cover()
    gx = ((C[:, 0] - x0) / SEAM_CELL).astype(int)
    gz = ((C[:, 2] - z0) / SEAM_CELL).astype(int)
    ok = (gx >= 0) & (gx < top.shape[1]) & (gz >= 0) & (gz < top.shape[0])
    out = np.zeros(len(C), bool)
    t = top[gz[ok], gx[ok]]
    b = bot[gz[ok], gx[ok]]
    out[ok] = np.isfinite(t) & (C[ok, 1] > b - SEAM_SAME) & (C[ok, 1] < t + SEAM_SAME)
    return out


def keep_triangles(region, mesh, C, top_offset=(0.0, 0.0)):
    """C: (n,3) triangle centroids in world space. Returns bool mask."""
    keep = np.ones(len(C), bool)
    # along most of the mountain seam_fix.py cuts both regions exactly (see clip in build_region)
    own = seam_fix.handles(C[:, 2])
    if region == "Industrial":
        keep &= (C[:, 0] < SEAM_X + SEAM_MARGIN) | ~duplicates_city(C) | own
    if region == "City":
        keep &= (C[:, 0] > SEAM_X - SEAM_MARGIN) | own
    # walls that would block the new physical connections
    if "InvisibleWall" in mesh:
        for box in OPEN_WALLS.get(region, []):
            inside = (C[:, 0] > box[0]) & (C[:, 0] < box[1]) & (C[:, 2] > box[2]) & (C[:, 2] < box[3])
            keep &= ~inside
    for box in DECK_CLEAR.get(region, []):
        if box[4] in mesh:
            inside = (C[:, 0] > box[0]) & (C[:, 0] < box[1]) & (C[:, 2] > box[2]) & (C[:, 2] < box[3])
            deck = ramp_target(C[:, 2])
            top, low = top_offset
            keep &= ~(inside & (C[:, 1] + top > deck + box[5]) & (C[:, 1] + low < deck + 5.0))
    for box in REMOVE.get(region, []):
        if box[4] in mesh or box[4] == "*":
            inside = (C[:, 0] > box[0]) & (C[:, 0] < box[1]) & (C[:, 2] > box[2]) & (C[:, 2] < box[3])
            if len(box) > 5:
                inside &= (C[:, 1] > box[5]) & (C[:, 1] < box[6])
            keep &= ~inside
    return keep


# world-space XZ boxes (xmin, xmax, zmin, zmax) where invisible walls are removed
OPEN_WALLS = {
    "City": [(1380, 1470, -400, 60),            # south pier toward the Desert
             (1850, 2600, -1700, -1500),          # harbour pier toward the Jungle
             (1700, 2100, -2760, -2560)],         # tunnel end toward Snow
    "Desert": [(1380, 1470, -400, 600)],
    # boxes measured with the Jungle at its first spot, shifted with it
    "Jungle": [(1850 + JUNGLE_SHIFT[0], 2700 + JUNGLE_SHIFT[0], -1700 + JUNGLE_SHIFT[2], -1500 + JUNGLE_SHIFT[2]),
               (2270 + JUNGLE_SHIFT[0], 2410 + JUNGLE_SHIFT[0], -2810 + JUNGLE_SHIFT[2], -2670 + JUNGLE_SHIFT[2])],
    "Snow": [],
    "Industrial": [],
}
# Where the City pier meets the Desert causeway, each region still has its own end
# structure standing on the deck (the City's broken-bridge tower, the Desert's end block).
# (xmin, xmax, zmin, zmax, mesh-substring, clearance): triangles over the road span that rise
# more than `clearance` above the ramped deck and also reach down into the driving space
# (lowest point under deck + 5 m) are removed. Overhead bracing stays.
DECK_CLEAR = {
    "City": [(1403.5, 1441.5, -252.0, -176.0, "Buildings", 1.6)],
    "Desert": [(1404.0, 1441.0, -190.0, -170.0, "Buildings", 1.6)],
}
# (xmin, xmax, zmin, zmax, mesh-substring[, ymin, ymax]) triangles removed outright
REMOVE = {
    # the Desert causeway's broken-arch end piece, left floating once DECK_CLEAR takes its pillars
    "Desert": [(1390, 1470, -190, -167.6, "Buildings", 60, 140),
               (1390, 1470, -166.6, -158, "Buildings", 60, 140),
               # anything the Desert still has over the City pier (its deck starts at -176.8)
               (1380, 1520, -260, -177, "*", 50, 140)],
    "Snow": [],
    # the City pier's end-tower top, which rested on the Desert pillars removed above
    "City": [(1395, 1450, -222, -185, "Buildings", 60, 140),
             # stubs of the broken bridge's cables and hangers, hanging in the air beside the deck
             (1395, 1450, -234, -218, "Buildings", 97, 140),
             (1395, 1450, -219.6, -219.3, "Buildings", 52.9, 62),
             (1395, 1450, -196.2, -195.9, "Buildings", 54.8, 62),
             (1395, 1450, -188.5, -176, "Buildings", 56.45, 70)],
}


# ---------------------------------------------------------------- geometry
def flat_sea(prim):
    if not prim.mesh.endswith("Sea"):
        return False
    y = prim.attrs["POSITION"][:, 1]
    return abs(y.max() - y.min()) < 0.05 and abs(y.mean()) < 0.5


def build_region(region):
    src = os.path.join(ROOT, "worlds", "geometry", "World%s.glb" % region)
    yaw, off = PLACE[region]
    rot = yaw_matrix(yaw)
    out = []
    sea_template = None
    for p in glbio.read(src):
        if flat_sea(p):
            if sea_template is None and region == "City":
                sea_template = p
            continue
        P = p.attrs["POSITION"] @ rot.T + off
        P = ramp(region, P)
        p.attrs["POSITION"] = P
        if "NORMAL" in p.attrs:
            p.attrs["NORMAL"] = p.attrs["NORMAL"] @ rot.T
        C = P[p.indices].mean(1)
        span = (P[p.indices].max(1)[:, 1] - C[:, 1], P[p.indices].min(1)[:, 1] - C[:, 1])
        p.indices = p.indices[keep_triangles(region, p.mesh, C, span)]
        p = seam_fix.bend(ROOT, PLACE, region, seam_fix.clip(region, p))
        if len(p.indices):
            out.append(p)
    return out, sea_template


# ---------------------------------------------------------------- layout data
CASINO_ORIGIN = (2950.0, 0.0, 450.0)
SUNSHINE_AT = (CASINO_ORIGIN[0] + 445.0, 5.0, CASINO_ORIGIN[2])
SUNSHINE_YAW = 180.0

GATE_MARKERS = {  # travel markers replaced by physical connections
    "CityToDesert", "CityFromDesert", "DesertToCity", "DesertFromCity",
    "CityToSnow", "CityFromSnow", "SnowToCity", "SnowFromCity",
    "CityToIndustrial", "CityFromIndustrial", "IndustrialToCity", "IndustrialFromCity",
    "CityToJungle", "CityFromJungle", "JungleToCity", "JungleFromCity",
}


def transform_entry(region, e):
    p = to_world(region, e[:3])
    p = ramp(region, p.reshape(1, 3))[0]
    q = quat_mul(quat_yaw(PLACE[region][0]), np.array(e[3:7], float))
    return [round(float(v), 4) for v in p] + [round(float(v), 6) for v in q]


def merge_layouts():
    merged = {"tiles": [], "markers": {}, "route": [], "traffic": {}}
    for region in REGIONS:
        lay = json.load(open(os.path.join(ROOT, "worlds", "layouts", "World%s.json" % region)))
        for key, entries in lay["markers"].items():
            stem = key.split("_")[0]
            if stem in GATE_MARKERS and key.endswith("_Marker"):
                # kept under a Roam prefix so locked regions can still explain themselves
                key = "Gate" + key
            for e in entries:
                merged["markers"].setdefault(key, []).append(transform_entry(region, e))
        for road, pts in lay.get("traffic", {}).items():
            P = to_world(region, np.array(pts, float)[:, :3])
            P = ramp(region, P)
            merged["traffic"][road] = [[round(float(v), 4) for v in q] for q in P]
    # Harbour boat switch: the City pier end becomes a Car <-> Boat swap like Industrial's docks.
    pier = merged["markers"]["GateCityToJungle_Marker"][0]
    back = merged["markers"]["GateCityFromJungle_Marker"][0]
    east = quat_yaw(-90.0).tolist()   # facing +X (out to sea)
    boat = [1985.0, 0.4, pier[2]] + [round(v, 6) for v in east]
    merged["markers"]["CityCarToBoat_Marker"] = [pier]
    merged["markers"]["CityBoatFromCar_Marker"] = [boat]
    merged["markers"]["CityBoatToCar_Marker"] = [boat]
    merged["markers"]["CityCarFromBoat_Marker"] = [back]
    # Jungle oil rig: landing on the helipad swaps the helicopter for a boat on the open water below
    west = quat_yaw(90.0).tolist()
    merged["markers"]["JungleHelicopterToBoat_Marker"] = [[3110.9, 69.2, -2156.7, 0.0, 0.0, 0.0, 1.0]]
    merged["markers"]["JungleBoatFromHelicopter_Marker"] = [[3110.0, 0.0, -2240.0] + [round(v, 6) for v in west]]
    return merged


def merge_traffic():
    lanes = []
    for region in REGIONS:
        for lane in json.load(open(os.path.join(ROOT, "campaign", "data", "World%s_traffic.json" % region))):
            P = to_world(region, np.array(lane["points"], float)) if lane["points"] else np.zeros((0, 3))
            if len(P):
                P = ramp(region, P)
            lane = dict(lane)
            lane["points"] = [[round(float(v), 4) for v in q] for q in P]
            lane["region"] = region
            lanes.append(lane)
    return lanes


def merge_detonators():
    data = json.load(open(os.path.join(ROOT, "roam", "detonator_targets.json")))
    out = {}
    for key, rows in data.items():
        region = next((r for r in REGIONS if key.startswith("NuclearDetonator" + r)), None)
        if region is None:
            continue
        new = []
        for row in rows:
            p = ramp(region, to_world(region, row[1:4]).reshape(1, 3))[0]
            new.append([row[0]] + [round(float(v), 4) for v in p])
        out[key] = new
    return out


def main():
    geo = os.path.join(ROOT, "worlds", "geometry")
    region_prims = {}
    sea_template = None
    for region in REGIONS:
        prims, sea = build_region(region)
        sea_template = sea_template or sea
        region_prims[region] = prims
        print(region, "parts", len(prims), "tris", sum(len(p.indices) for p in prims))
    region_prims["City"] += bridge_fix.taper(region_prims["City"], region_prims["Desert"])
    extra, grid = filler.build(region_prims, sea_template, PLACE)
    traffic = merge_traffic()
    filler.clear_roads(extra, traffic, region_prims)
    seam = seam_fix.open_faces(region_prims["City"] + region_prims["Industrial"] + region_prims["Snow"])
    print("seam cliffs tris", sum(len(p.indices) for p in seam))
    extra += seam
    for region in REGIONS:
        glbio.write(os.path.join(geo, "Roam%s.glb" % region), region_prims[region])
    glbio.write(os.path.join(geo, "RoamFiller.glb"), extra)
    layout = merge_layouts()
    layout["tiles"] = [["Roam%s" % r, [0, 0, 0], False] for r in REGIONS] + [["RoamFiller", [0, 0, 0], False]]
    # Burnin' Rubber 1's Sunshine City beside the casino island (tools/br1/convert_sunshine.py;
    # the same offset and yaw are SUNSHINE_AT / SUNSHINE_YAW in roam/casino/casino.gd).
    if os.path.exists(os.path.join(geo, "Br1Sunshine.glb")):
        layout["tiles"].append(["Br1Sunshine", list(SUNSHINE_AT), False, SUNSHINE_YAW])
    json.dump(layout, open(os.path.join(ROOT, "worlds", "layouts", "WorldRoam.json"), "w"), separators=(",", ":"))
    json.dump(traffic, open(os.path.join(ROOT, "campaign", "data", "WorldRoam_traffic.json"), "w"), separators=(",", ":"))
    json.dump(merge_detonators(), open(os.path.join(ROOT, "roam", "detonator_targets_roam.json"), "w"), separators=(",", ":"))
    regions = {"regions": {r: {"yaw": PLACE[r][0], "offset": [round(float(v), 4) for v in PLACE[r][1]]} for r in REGIONS},
               "grid": grid}
    json.dump(regions, open(os.path.join(ROOT, "worlds", "roam_regions.json"), "w"), indent=1)
    print("done")


if __name__ == "__main__":
    main()
