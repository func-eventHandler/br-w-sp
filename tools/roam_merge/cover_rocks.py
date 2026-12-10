"""Place rock props over the cracks left between merged regions (developer tool).

    python tools/roam_merge/cover_rocks.py

Runs the seam checker on the City-Industrial seam, keeps the open edges with nothing underneath
(sea shows through them, from the road and from the air) and spaces game rocks along them, scaled
up and sunk into the ground. Rocks never go near a traffic lane. The result is written to
cover_rocks.json, which merge_roam.py adds to the WorldRoam markers.
"""
import json, math, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import seam_check

ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(HERE, "cover_rocks.json")
ZONES = ["City-Industrial seam"]
MIN_EDGE = 8.0      # shorter open edges are hidden by the terrain around them
SPACING = 11.0      # metres between rocks along an edge (jittered)
SCALE = (1.2, 1.7)
BURY = 0.6          # share of each rock's height pushed below the edge
ROAD_CLEAR = 14.0   # no rock this close to a traffic lane
# low, wide rocks; value is the model's top above its origin
ROCKS = {"Rock4_Object": 6.5, "Rock2_Object": 4.8}


def lanes():
    pts = []
    for lane in json.load(open(os.path.join(ROOT, "campaign", "data", "WorldRoam_traffic.json"))):
        pts += lane["points"]
    return np.array(pts, float)


def main():
    road = lanes()
    rng = np.random.default_rng(7)
    rocks = {}
    count = 0
    for zone in seam_check.ZONES:
        if zone[0] not in ZONES:
            continue
        for e in seam_check.check(zone):
            if e["drop"] is not None or e["len"] < MIN_EDGE:
                continue
            a, b = np.array(e["a"]), np.array(e["b"])
            n = max(1, int(math.ceil(e["len"] / SPACING)))
            for k in range(n + 1):
                t = min(1.0, max(0.0, (k + rng.uniform(-0.3, 0.3)) / n))
                p = a + (b - a) * t
                side = np.array([b[2] - a[2], 0.0, a[0] - b[0]])
                p = p + side / (np.linalg.norm(side) + 1e-9) * rng.uniform(-2.5, 2.5)
                if np.min(np.hypot(road[:, 0] - p[0], road[:, 2] - p[2])) < ROAD_CLEAR:
                    continue
                key = list(ROCKS)[int(rng.integers(len(ROCKS)))]
                s = float(rng.uniform(*SCALE))
                sink = ROCKS[key] * s * BURY
                yaw = float(rng.uniform(0, 2 * math.pi))
                q = [0.0, round(math.sin(yaw / 2), 6), 0.0, round(math.cos(yaw / 2), 6)]
                pose = [round(float(p[0]), 2), round(float(p[1]) - sink, 2), round(float(p[2]), 2)] + q
                rocks.setdefault(key, []).append(pose + [{"scale": [round(s, 2)] * 3}])
                count += 1
    json.dump(rocks, open(OUT, "w"), indent=1)
    print("rocks", count, {k: len(v) for k, v in rocks.items()})


if __name__ == "__main__":
    main()
