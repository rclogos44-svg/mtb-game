class_name BuilderTerrain
extends Node3D
## The builder's ground: draws the map's height grid on the GPU (same shader
## as the downhill maps) and keeps a HeightMapShape3D with the exact same
## numbers, so what you see is what the bike rides on. Brushes edit the
## BuilderMap's sculpted heights; `ground` is what is drawn and collided
## with (sculpted heights, plus trails carved in by BuilderPaths).

const CH := 48                    ## grid cells per drawn chunk

var map: BuilderMap
var ground := PackedFloat32Array()   ## metres, same layout as map.heights
var dirt := PackedByteArray()        ## 1 where a trail packs the ground

var _hs := PackedFloat32Array()      ## ground / STEP, for the shader and the shape
var _himg: Image
var _htex: ImageTexture
var _mimg: Image
var _mtex: ImageTexture
var _shape: HeightMapShape3D
var _chunks: Node3D
var _body: StaticBody3D
var _path_rect := Rect2i()           ## grid area the trails covered last rebuild
var _dirty := Rect2i()               ## changed since the last refresh
## While a brush is being dragged, trails aren't re-carved on every dab (that
## costs ~25 ms on a big plot): ground off the trails follows the brush and
## the trails are carved again when the stroke ends (rebuild()).
var defer_carve := false


func bind(m: BuilderMap) -> void:
	map = m
	for c in get_children():
		c.queue_free()
	ground = m.heights.duplicate()
	_hs.resize(ground.size())
	dirt.resize(ground.size())
	dirt.fill(0)
	_path_rect = Rect2i()
	var all := Rect2i(0, 0, m.nx, m.nz)
	_rebuild_ground(all)
	_himg = Image.create_from_data(m.nx, m.nz, false, Image.FORMAT_RF, _hs.to_byte_array())
	_htex = ImageTexture.create_from_image(_himg)
	_mimg = Image.create(m.nx, m.nz, false, Image.FORMAT_RGBA8)
	_paint_rows(all)
	_mtex = ImageTexture.create_from_image(_mimg)

	_body = StaticBody3D.new()
	_body.name = "Ground"
	var cs := CollisionShape3D.new()
	_shape = HeightMapShape3D.new()
	_shape.map_width = m.nx
	_shape.map_depth = m.nz
	_shape.map_data = _hs
	cs.shape = _shape
	cs.scale = Vector3.ONE * BuilderMap.STEP
	cs.position = Vector3((m.nx - 1) * BuilderMap.STEP * 0.5, 0.0, (m.nz - 1) * BuilderMap.STEP * 0.5)
	_body.add_child(cs)
	add_child(_body)
	_build_chunks()


func _build_chunks() -> void:
	_chunks = Node3D.new()
	_chunks.name = "Chunks"
	add_child(_chunks)
	var shader: Shader = load("res://scripts/map_terrain_gpu.gdshader")
	var s := BuilderMap.STEP
	var meshes := {}
	for cz in range(0, map.nz - 1, CH):
		for cx in range(0, map.nx - 1, CH):
			var w := mini(CH, map.nx - 1 - cx)
			var d := mini(CH, map.nz - 1 - cz)
			var key := Vector2i(w, d)
			if not meshes.has(key):
				meshes[key] = TrailMap.grid_mesh(w, d, s)
			var mi := MeshInstance3D.new()
			mi.mesh = meshes[key]
			mi.position = Vector3(cx * s, 0.0, cz * s)
			# heights change while sculpting, so the cull box is generous
			mi.custom_aabb = AABB(Vector3(0, -80.0, 0), Vector3(w * s, 160.0, d * s))
			var mat := ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("height_tex", _htex)
			mat.set_shader_parameter("mask_tex", _mtex)
			mat.set_shader_parameter("step", s)
			mat.set_shader_parameter("grid_size", Vector2i(map.nx, map.nz))
			mat.set_shader_parameter("chunk_cell", Vector2i(cx, cz))
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_chunks.add_child(mi)


## Height of what is drawn and ridden at plot coordinates.
func ground_at(x: float, z: float) -> float:
	return map.sample(ground, x, z)


func dirt_at(x: float, z: float) -> bool:
	var ix := clampi(int(round(x / BuilderMap.STEP)), 0, map.nx - 1)
	var iz := clampi(int(round(z / BuilderMap.STEP)), 0, map.nz - 1)
	return dirt[iz * map.nx + ix] == 1 or map.paint[iz * map.nx + ix] == 1


func clip(r: Rect2i) -> Rect2i:
	return r.intersection(Rect2i(0, 0, map.nx, map.nz))


# ------------------------------------------------------------------ brushes
## One brush dab at plot position `at` (y ignored), `size` = diameter in m.
## Returns the grid rect it changed (possibly empty).
func stroke(tool: String, at: Vector3, size: float, strength: float, extra := {}) -> Rect2i:
	var s := BuilderMap.STEP
	var rad := maxf(size * 0.5, s)
	var r := clip(Rect2i(int(floor((at.x - rad) / s)), int(floor((at.z - rad) / s)),
		int(ceil(2.0 * rad / s)) + 2, int(ceil(2.0 * rad / s)) + 2))
	if r.size.x <= 0 or r.size.y <= 0:
		return Rect2i()
	strength = clampf(strength, 0.0, 1.0)
	var src := map.heights
	var old := map.heights.duplicate() if tool == "smooth" else PackedFloat32Array()
	var a: Vector3 = extra.get("from", Vector3.ZERO)
	var b: Vector3 = extra.get("to", Vector3.ZERO)
	var ab := Vector2(b.x - a.x, b.z - a.z)
	for iz in range(r.position.y, r.end.y):
		for ix in range(r.position.x, r.end.x):
			var x := ix * s
			var z := iz * s
			var dist := Vector2(x - at.x, z - at.z).length()
			if dist > rad:
				continue
			var w := 1.0 - smoothstep(rad * 0.35, rad, dist)
			var i := iz * map.nx + ix
			match tool:
				"raise":
					src[i] += 0.25 * strength * w
				"lower":
					src[i] -= 0.25 * strength * w
				"smooth":
					var sum := 0.0
					var n := 0
					for dz in range(-1, 2):
						for dx in range(-1, 2):
							var jx := ix + dx
							var jz := iz + dz
							if jx >= 0 and jz >= 0 and jx < map.nx and jz < map.nz:
								sum += old[jz * map.nx + jx]
								n += 1
					src[i] = lerpf(old[i], sum / n, strength * w)
				"flatten":
					src[i] = lerpf(src[i], float(extra.get("height", src[i])), strength * w)
				"slope":
					var t := 0.0
					if ab.length_squared() > 1e-6:
						t = clampf(Vector2(x - a.x, z - a.z).dot(ab) / ab.length_squared(), 0.0, 1.0)
					src[i] = lerpf(src[i], lerpf(a.y, b.y, t), strength * w)
				"paint":
					if w > 0.5:
						map.paint[i] = int(extra.get("kind", 1))
	map.heights = src
	if tool != "paint":
		_rebuild_ground(r)
	return r


## Push a changed rect to the drawn ground and, if `collision`, to the shape.
func refresh(rect: Rect2i, collision := true) -> void:
	rect = clip(_grow(rect, _dirty))
	_dirty = Rect2i()
	if rect.size.x > 0 and rect.size.y > 0:
		_himg.set_data(map.nx, map.nz, false, Image.FORMAT_RF, _hs.to_byte_array())
		_htex.update(_himg)
		_paint_rows(rect)
		_mtex.update(_mimg)
	if collision:
		_shape.map_data = _hs


## Recompute ground from sculpted heights (and trails) inside rect.
func rebuild(rect: Rect2i) -> void:
	_rebuild_ground(clip(rect))


func _rebuild_ground(r: Rect2i) -> void:
	if defer_carve and not map.paths.is_empty():
		for iz in range(r.position.y, r.end.y):
			var row := iz * map.nx
			for ix in range(r.position.x, r.end.x):
				if dirt[row + ix] == 0:
					ground[row + ix] = map.heights[row + ix]
	elif map.paths.is_empty() and _path_rect.size == Vector2i.ZERO:
		for iz in range(r.position.y, r.end.y):
			var row := iz * map.nx
			for ix in range(r.position.x, r.end.x):
				ground[row + ix] = map.heights[row + ix]
	else:
		# trails depend on the ground around them: start again from the
		# sculpted heights and carve every trail, in order
		ground = map.heights.duplicate()
		dirt.fill(0)
		var covered := Rect2i()
		for p in map.paths:
			covered = _grow(covered, BuilderPaths.carve(map, p, ground, dirt))
		r = _grow(_grow(r, covered), _path_rect)
		_path_rect = covered
	var inv := 1.0 / BuilderMap.STEP
	for iz in range(r.position.y, r.end.y):
		var row := iz * map.nx
		for ix in range(r.position.x, r.end.x):
			_hs[row + ix] = ground[row + ix] * inv
	_dirty = _grow(_dirty, r)


static func _grow(a: Rect2i, b: Rect2i) -> Rect2i:
	if a.size.x <= 0 or a.size.y <= 0:
		return b
	if b.size.x <= 0 or b.size.y <= 0:
		return a
	return a.merge(b)


func _paint_rows(r: Rect2i) -> void:
	for iz in range(r.position.y, r.end.y):
		for ix in range(r.position.x, r.end.x):
			var k := map.paint[iz * map.nx + ix]
			if k == 0 and dirt[iz * map.nx + ix] == 1:
				k = 1
			_mimg.set_pixel(ix, iz, Color(1.0 if k == 1 else 0.0, 1.0 if k == 2 else 0.0, 1.0 if k == 3 else 0.0, 0.0))


# ------------------------------------------------------------------ undo support
func snapshot(rect: Rect2i) -> Dictionary:
	rect = clip(rect)
	var h := PackedFloat32Array()
	var p := PackedByteArray()
	for iz in range(rect.position.y, rect.end.y):
		var row := iz * map.nx
		h.append_array(map.heights.slice(row + rect.position.x, row + rect.end.x))
		p.append_array(map.paint.slice(row + rect.position.x, row + rect.end.x))
	return {"rect": rect, "heights": h, "paint": p}


func restore(snap: Dictionary) -> void:
	var rect: Rect2i = snap.get("rect", Rect2i())
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var h: PackedFloat32Array = snap["heights"]
	var p: PackedByteArray = snap["paint"]
	var k := 0
	for iz in range(rect.position.y, rect.end.y):
		for ix in range(rect.position.x, rect.end.x):
			map.heights[iz * map.nx + ix] = h[k]
			map.paint[iz * map.nx + ix] = p[k]
			k += 1
	_rebuild_ground(rect)
	refresh(rect, true)
