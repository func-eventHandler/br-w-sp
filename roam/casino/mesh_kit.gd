extends RefCounted
## Flat-shaded geometry for roam/casino/casino.gdshader.
## Set the brush with paint(), then add shapes. Every triangle carries the current brush:
## COLOR = tint, UV = planar texture coordinates, UV2 = (atlas cell, glow).

## WorldStreet_Texture atlas cells (4x4 grid, row-major).
const GRASS := 0
const CONCRETE := 4
const SAND := 6
const DIRT := 11
const ROCK := 14
const ASPHALT := 15
## Sunshine City's ground, from its own textures (casino.gdshader). Paint with tile = 1 m per unit.
const SUN_SAND := 16
const SUN_GRASS := 17
## The road's asphalt without its lane markings, also in metres. Grain runs along V (see strip).
const PLAIN_ASPHALT := 18

var st := SurfaceTool.new()
var cell := -1.0
var tint := Color.WHITE
var glow := 0.0
var tile := 8.0
var uv_origin := Vector2.ZERO
var count := 0
## Road strip mapping (see strip): top faces take U across the road and V along it.
var strip_on := false
var strip_at := Vector3.ZERO
var strip_along := Vector3.FORWARD
var strip_v := 0.0
var strip_u := 0.0

func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

func paint(color: Color, atlas_cell := -1, neon := 0.0, tile_m := 8.0, origin := Vector2.ZERO) -> void:
	tint = color
	cell = float(atlas_cell)
	glow = neon
	tile = tile_m
	uv_origin = origin

## Map top faces along a road segment from `at` (on its centre line) heading `along`, `run` metres
## from the road's start, so lane markings follow the road. `u0` shifts the centre line across.
func strip(at: Vector3, along: Vector3, run: float, u0: float) -> void:
	strip_on = true
	strip_at = at
	strip_along = Vector3(along.x, 0.0, along.z).normalized()
	strip_v = run
	strip_u = u0

func strip_off() -> void:
	strip_on = false

func _uv(p: Vector3, n: Vector3) -> Vector2:
	var a := n.abs()
	var uv: Vector2
	if a.y >= a.x and a.y >= a.z and strip_on:
		var d := p - strip_at
		var across := Vector3(strip_along.z, 0.0, -strip_along.x)
		uv = Vector2(d.dot(across) + strip_u, d.dot(strip_along) + strip_v)
		return uv / tile
	if a.y >= a.x and a.y >= a.z:
		uv = Vector2(p.x, p.z)
	elif a.x >= a.z:
		uv = Vector2(p.z, -p.y)
	else:
		uv = Vector2(p.x, -p.y)
	return (uv - uv_origin) / tile

## One triangle. `outward` flips the normal so it points away from that direction's opposite.
func tri(a: Vector3, b: Vector3, c: Vector3, outward := Vector3.ZERO) -> void:
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	if outward != Vector3.ZERO and n.dot(outward) < 0.0:
		n = -n
	elif outward == Vector3.ZERO and n.y < 0.0 and absf(n.y) > 0.5:
		n = -n
	for p in [a, b, c]:
		st.set_normal(n)
		st.set_color(tint)
		st.set_uv(_uv(p, n))
		st.set_uv2(Vector2(cell, glow))
		st.add_vertex(p)
	count += 1

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward := Vector3.ZERO) -> void:
	tri(a, b, c, outward)
	tri(a, c, d, outward)

## A solid with a four-corner top (any heights) and a flat bottom.
func prism(top: Array, bottom_y: float, skip_bottom := true) -> void:
	var centre := Vector3.ZERO
	for p in top:
		centre += p
	centre /= 4.0
	centre.y = (centre.y + bottom_y) * 0.5
	quad(top[0], top[1], top[2], top[3], Vector3.UP)
	for i in 4:
		var p: Vector3 = top[i]
		var q: Vector3 = top[(i + 1) % 4]
		var pb := Vector3(p.x, bottom_y, p.z)
		var qb := Vector3(q.x, bottom_y, q.z)
		var side_mid := (p + q) * 0.5
		quad(p, q, qb, pb, Vector3(side_mid.x - centre.x, 0.0, side_mid.z - centre.z))
	if not skip_bottom:
		var bottom: Array = []
		for p in top:
			bottom.append(Vector3(p.x, bottom_y, p.z))
		quad(bottom[0], bottom[1], bottom[2], bottom[3], Vector3.DOWN)

func box(lo: Vector3, hi: Vector3, with_bottom := false) -> void:
	prism([Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)], lo.y, not with_bottom)

static func polar(angle: float, radius: float, y: float) -> Vector3:
	# Same handedness as Basis(Vector3.UP, angle): angle 0 is +X, positive turns toward -Z.
	return Vector3(cos(angle) * radius, y, -sin(angle) * radius)

## Annulus (or disc when r0 = 0) between two heights, from angle a0 to a1.
func ring(r0: float, y0: float, r1: float, y1: float, segments: int, a0 := 0.0, a1 := TAU, centre := Vector3.ZERO) -> void:
	for i in segments:
		var p := lerpf(a0, a1, float(i) / segments)
		var q := lerpf(a0, a1, float(i + 1) / segments)
		var up := Vector3.UP if y0 >= y1 else Vector3.ZERO
		if r0 <= 0.0:
			tri(centre + Vector3(0, y0, 0), centre + polar(p, r1, y1), centre + polar(q, r1, y1), up)
		else:
			quad(centre + polar(p, r0, y0), centre + polar(p, r1, y1), centre + polar(q, r1, y1), centre + polar(q, r0, y0), up)

## Vertical cylinder wall facing outward.
func wall(radius: float, y0: float, y1: float, segments: int, inward := false, centre := Vector3.ZERO) -> void:
	for i in segments:
		var p := TAU * i / segments
		var q := TAU * (i + 1) / segments
		var mid := polar((p + q) * 0.5, 1.0, 0.0)
		quad(centre + polar(p, radius, y0), centre + polar(q, radius, y0), centre + polar(q, radius, y1), centre + polar(p, radius, y1), -mid if inward else mid)

## Upright cylinder with a flat top at `centre`.
func column(centre: Vector3, radius: float, y0: float, y1: float, segments := 10, top := true) -> void:
	wall(radius, y0, y1, segments, false, Vector3(centre.x, 0.0, centre.z))
	if top:
		ring(0.0, y1, radius, y1, segments, 0.0, TAU, Vector3(centre.x, 0.0, centre.z))

## A tapered tube between two arbitrary points (palm trunks, posts). No end caps.
func tube(a: Vector3, b: Vector3, r0: float, r1: float, sides := 6) -> void:
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.FORWARD if absf(axis.y) > 0.9 else Vector3.UP).normalized()
	var other := axis.cross(side).normalized()
	for i in sides:
		var p := TAU * i / sides
		var q := TAU * (i + 1) / sides
		var dp := side * cos(p) + other * sin(p)
		var dq := side * cos(q) + other * sin(q)
		quad(a + dp * r0, a + dq * r0, b + dq * r1, b + dp * r1, (dp + dq) * 0.5)

## Extruded polygon: `outline` is a closed XZ loop (Vector2 x,z) between heights y0 and y1.
func slab(outline: Array, y0: float, y1: float, keel_scale := 1.0, keel_y := NAN) -> void:
	var centre := Vector2.ZERO
	for p: Vector2 in outline:
		centre += p
	centre /= outline.size()
	var low_y := y0 if is_nan(keel_y) else keel_y
	for i in outline.size():
		var p: Vector2 = outline[i]
		var q: Vector2 = outline[(i + 1) % outline.size()]
		var pk := centre + (p - centre) * keel_scale
		var qk := centre + (q - centre) * keel_scale
		var mid := (p + q) * 0.5 - centre
		quad(Vector3(p.x, y1, p.y), Vector3(q.x, y1, q.y), Vector3(qk.x, low_y, qk.y), Vector3(pk.x, low_y, pk.y), Vector3(mid.x, 0.0, mid.y))
		tri(Vector3(centre.x, y1, centre.y), Vector3(p.x, y1, p.y), Vector3(q.x, y1, q.y), Vector3.UP)

func commit() -> ArrayMesh:
	return st.commit()
