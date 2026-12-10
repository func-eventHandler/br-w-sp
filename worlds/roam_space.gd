extends RefCounted
## Coordinates of the seamless free-roam world (layout WorldRoam).
## tools/roam_merge/merge_roam.py places each region with a yaw and an offset and writes
## worlds/roam_regions.json, including a coarse grid that names the region at any position.

const DATA := preload("res://worlds/roam_regions.json")
const REGIONS := ["City","Desert","Snow","Jungle","Industrial"]

static func info(region: String) -> Dictionary:
	return DATA.data.regions.get(region, {"yaw":0.0,"offset":[0,0,0]})

static func yaw(region: String) -> float:
	return deg_to_rad(float(info(region).yaw))

static func offset(region: String) -> Vector3:
	var o: Array = info(region).offset
	return Vector3(o[0], o[1], o[2])

## Region-local (original layout) position to seamless world position.
static func to_world(region: String, local: Vector3) -> Vector3:
	return Basis(Vector3.UP, yaw(region)) * local + offset(region)

static func to_local(region: String, world: Vector3) -> Vector3:
	return Basis(Vector3.UP, -yaw(region)) * (world - offset(region))

static func region_at(pos: Vector3) -> String:
	var grid: Dictionary = DATA.data.grid
	var rows: Array = grid.rows
	var cell := float(grid.cell)
	var gz := clampi(int((pos.z - float(grid.origin[1])) / cell), 0, rows.size() - 1)
	var row: String = rows[gz]
	var gx := clampi(int((pos.x - float(grid.origin[0])) / cell), 0, row.length() - 1)
	return str(grid.codes.get(row[gx], "City"))
