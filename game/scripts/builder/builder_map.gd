class_name BuilderMap
extends RefCounted
## A player-built map, as data: the sculpted height grid, paint, trails,
## pieces and spawn markers. Everything a map is lives here, so saving is
## to_dict() and loading is from_dict().

const STEP := 0.5               ## metres between height grid points
const VERSION := 1

var name := "New map"
var size_x := 100.0
var size_z := 150.0
var slope := 0.04               ## base downhill grade along +z
var nx := 0
var nz := 0
var heights := PackedFloat32Array()   ## sculpted ground (paths are carved on top), row-major z then x
var paint := PackedByteArray()        ## 0 grass, 1 dirt, 2 rock, 3 snow
var paths: Array = []                 ## {"pts": Array[Vector2], "width", "bank", "max_bank"}
var pieces: Array = []                ## {"type", "pos": Vector3, "yaw", "params": Dictionary, "id"}
var markers: Array = []               ## {"n": 1-9, "pos": Vector3, "yaw"}
var _next_id := 1
var file := ""                        ## where BuilderStorage saved it (not part of the map data)


static func new_plot(sx: float, sz: float, grade: float) -> BuilderMap:
	var m := BuilderMap.new()
	m.size_x = sx
	m.size_z = sz
	m.slope = grade
	m.nx = int(round(sx / STEP)) + 1
	m.nz = int(round(sz / STEP)) + 1
	m.heights.resize(m.nx * m.nz)
	for iz in m.nz:
		var h := m.base_height(iz * STEP)
		for ix in m.nx:
			m.heights[iz * m.nx + ix] = h
	m.paint.resize(m.nx * m.nz)
	return m


func base_height(z: float) -> float:
	return -slope * z


func index(ix: int, iz: int) -> int:
	return iz * nx + ix


func next_id() -> int:
	_next_id += 1
	return _next_id - 1


## Bilinear height of the sculpted grid at plot coordinates (x across, z down the plot).
func height_at(x: float, z: float) -> float:
	return sample(heights, x, z)


func sample(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf(x / STEP, 0.0, nx - 1.001)
	var fz := clampf(z / STEP, 0.0, nz - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var a := lerpf(arr[iz * nx + ix], arr[iz * nx + ix + 1], tx)
	var b := lerpf(arr[(iz + 1) * nx + ix], arr[(iz + 1) * nx + ix + 1], tx)
	return lerpf(a, b, tz)


# ------------------------------------------------------------------ save / load
func to_dict() -> Dictionary:
	var deltas := PackedFloat32Array()
	deltas.resize(heights.size())
	for iz in nz:
		var b := base_height(iz * STEP)
		for ix in nx:
			deltas[iz * nx + ix] = heights[iz * nx + ix] - b
	var hb := deltas.to_byte_array()
	return {
		"version": VERSION, "name": name, "size": [size_x, size_z], "slope": slope,
		"heights": Marshalls.raw_to_base64(hb.compress(FileAccess.COMPRESSION_DEFLATE)), "heights_len": hb.size(),
		"paint": Marshalls.raw_to_base64(paint.compress(FileAccess.COMPRESSION_DEFLATE)), "paint_len": paint.size(),
		"paths": paths.map(func(p): return {"pts": p["pts"].map(func(v): return [v.x, v.y]), "width": p.get("width", 3.0),
			"bank": p.get("bank", true), "max_bank": p.get("max_bank", 30.0)}),
		"pieces": pieces.map(func(p): return {"type": p["type"], "pos": [p["pos"].x, p["pos"].y, p["pos"].z],
			"yaw": p.get("yaw", 0.0), "params": p.get("params", {}), "id": p["id"]}),
		"markers": markers.map(func(mk): return {"n": mk["n"], "pos": [mk["pos"].x, mk["pos"].y, mk["pos"].z], "yaw": mk.get("yaw", 0.0)}),
		"next_id": _next_id,
	}


## Anything missing falls back to a default; an unreadable dictionary gives null.
static func from_dict(d: Variant) -> BuilderMap:
	if typeof(d) != TYPE_DICTIONARY:
		return null
	var size: Array = d.get("size", [100.0, 150.0])
	var m := new_plot(float(size[0]), float(size[1]), float(d.get("slope", 0.04)))
	m.name = String(d.get("name", "New map"))
	if d.has("heights"):
		var raw: PackedByteArray = Marshalls.base64_to_raw(String(d["heights"]))
		var hb := raw.decompress(int(d.get("heights_len", m.heights.size() * 4)), FileAccess.COMPRESSION_DEFLATE)
		var deltas := hb.to_float32_array()
		if deltas.size() == m.heights.size():
			for iz in m.nz:
				var b := m.base_height(iz * STEP)
				for ix in m.nx:
					m.heights[iz * m.nx + ix] = b + deltas[iz * m.nx + ix]
	if d.has("paint"):
		var pr: PackedByteArray = Marshalls.base64_to_raw(String(d["paint"]))
		var pb := pr.decompress(int(d.get("paint_len", m.paint.size())), FileAccess.COMPRESSION_DEFLATE)
		if pb.size() == m.paint.size():
			m.paint = pb
	for p in d.get("paths", []):
		m.paths.append({"pts": p.get("pts", []).map(func(a): return Vector2(float(a[0]), float(a[1]))),
			"width": float(p.get("width", 3.0)), "bank": bool(p.get("bank", true)), "max_bank": float(p.get("max_bank", 30.0))})
	for p in d.get("pieces", []):
		var pos: Array = p.get("pos", [0, 0, 0])
		m.pieces.append({"type": String(p.get("type", "takeoff")), "pos": Vector3(float(pos[0]), float(pos[1]), float(pos[2])),
			"yaw": float(p.get("yaw", 0.0)), "params": p.get("params", {}), "id": int(p.get("id", 0))})
	for mk in d.get("markers", []):
		var mp: Array = mk.get("pos", [0, 0, 0])
		m.markers.append({"n": int(mk.get("n", 1)), "pos": Vector3(float(mp[0]), float(mp[1]), float(mp[2])), "yaw": float(mk.get("yaw", 0.0))})
	var top := 0
	for p in m.pieces:
		top = maxi(top, int(p["id"]))
	m._next_id = maxi(int(d.get("next_id", 1)), top + 1)
	return m
