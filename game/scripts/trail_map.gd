class_name TrailMap
extends Node3D
## A downhill map built offline by art/maps/build_map.py: terrain, trail
## treads and timber from <id>.glb, collision from the carved heightfield,
## scenery instanced from the map's Blender asset kit, plus signs, course
## flags, start hut, finish arch, a run timer and crash checkpoints.

signal run_started(route: String)
signal run_finished(seconds: float)

@export var map_id := "alpine_ridge"
@export var kit_id := "alpine_kit"

## Where the map sits in the world (far from the baseplate).
const ORIGIN := Vector3(4000.0, -100.0, 0.0)

const LINE_COLORS := {
	"black": Color(0.08, 0.08, 0.09), "red": Color(0.80, 0.13, 0.10), "blue": Color(0.13, 0.33, 0.80),
	"green": Color(0.15, 0.55, 0.22), "finish": Color(0.95, 0.75, 0.10), "link": Color(0.55, 0.22, 0.75),
}
## (plain characters: the web build's font has no arrows or diamonds)
const LINE_SYMBOL := {"black": "", "red": "", "blue": "", "green": "", "finish": "", "link": ""}
## How far away each kind of scenery is still drawn (m).
const DRAW_RANGE := {
	"Tree": 420.0, "Boulder": 260.0, "Outcrop": 700.0, "Cliff": 1200.0, "Juniper": 140.0,
	"GrassTuft": 60.0, "Deadfall": 140.0,
}
const CHUNK := 160.0

var layout: Dictionary
var kit_meshes := {}
var bike: Bike
var timing := false
var run_time := 0.0
var best_time := -1.0
var last_time := -1.0
var route_name := ""
var finish_pos: Vector3
var finish_dir: Vector3
var start_pos: Vector3
var checkpoints: Array = []
var _last_cp := -1


var is_dj := false      ## a dirt jump park: no trail meshes, start hut, finish or clock


func _ready() -> void:
	var f := FileAccess.open("res://assets/maps/%s_layout.json" % map_id, FileAccess.READ)
	layout = JSON.parse_string(f.get_as_text())
	is_dj = layout.get("kind", "") == "dj"
	position = ORIGIN
	if layout.has("origin"):
		var o: Array = layout["origin"]
		position = Vector3(float(o[0]), float(o[1]), float(o[2]))
	_load_kit()
	_terrain_and_trails()
	_heightfield()
	_terrain_gpu()
	_scatter()
	_colliders()
	_bridges()
	_signs()
	_flags()
	_start_finish()
	_backdrop()
	for cp in layout["markers"]["checkpoints"]:
		checkpoints.append(cp)


# ------------------------------------------------------------------ build
func _load_kit() -> void:
	var kit: Node = load("res://assets/maps/%s.glb" % kit_id).instantiate()
	for n in kit.find_children("*", "MeshInstance3D", true, false):
		kit_meshes[String(n.name)] = (n as MeshInstance3D).mesh
	kit.free()


func _terrain_and_trails() -> void:
	if not ResourceLoader.exists("res://assets/maps/%s.glb" % map_id):
		return
	var scene: Node3D = load("res://assets/maps/%s.glb" % map_id).instantiate()
	scene.name = "MapMeshes"
	add_child(scene)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/map_terrain.gdshader")
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		if nm.begins_with("Terrain") or nm.begins_with("Trail"):
			mi.material_override = mat
		if nm.begins_with("Trail") or nm.begins_with("Wood"):
			# ridden surfaces collide exactly as drawn
			var body := StaticBody3D.new()
			body.name = nm + "_body"
			var cs := CollisionShape3D.new()
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(mi.mesh.get_faces())
			shape.backface_collision = true
			cs.shape = shape
			body.add_child(cs)
			mi.add_child(body)
		if nm.begins_with("Terrain"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


var _heights: PackedFloat32Array


func _heightfield() -> void:
	var g: Dictionary = layout["grid"]
	var nx := int(g["nx"])
	var nz := int(g["nz"])
	var step := float(g["step"])
	var data := FileAccess.get_file_as_bytes("res://assets/maps/%s_height.bin" % map_id).to_float32_array()
	_heights = data
	var shape := HeightMapShape3D.new()
	shape.map_width = nx
	shape.map_depth = nz
	shape.map_data = data
	var body := StaticBody3D.new()
	body.name = "Ground"
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3.ONE * step
	cs.position = Vector3(float(g["x0"]) + (nx - 1) * step * 0.5, 0.0, float(g["z0"]) + (nz - 1) * step * 0.5)
	body.add_child(cs)
	add_child(body)


## The hillside: flat grid chunks lifted in the vertex shader by the same
## heightfield the collision uses, so a 1 km map costs ~1.6 MB, not ~16 MB of mesh.
func _terrain_gpu() -> void:
	var g: Dictionary = layout["grid"]
	var nx := int(g["nx"])
	var nz := int(g["nz"])
	var step := float(g["step"])
	var himg := Image.create_from_data(nx, nz, false, Image.FORMAT_RF, _heights.to_byte_array())
	var mimg := Image.create_from_data(nx, nz, false, Image.FORMAT_RGBA8,
		FileAccess.get_file_as_bytes("res://assets/maps/%s_mask.bin" % map_id))
	var htex := ImageTexture.create_from_image(himg)
	var mtex := ImageTexture.create_from_image(mimg)
	var shader: Shader = load("res://scripts/map_terrain_gpu.gdshader")
	var hmin := INF
	var hmax := -INF
	for h in _heights:
		hmin = minf(hmin, h)
		hmax = maxf(hmax, h)
	hmin *= step
	hmax *= step
	var root := Node3D.new()
	root.name = "Terrain"
	add_child(root)
	var CH := 48
	var meshes := {}
	for cz in range(0, nz - 1, CH):
		for cx in range(0, nx - 1, CH):
			var w := mini(CH, nx - 1 - cx)
			var d := mini(CH, nz - 1 - cz)
			var key := Vector2i(w, d)
			if not meshes.has(key):
				meshes[key] = grid_mesh(w, d, step)
			var mi := MeshInstance3D.new()
			mi.mesh = meshes[key]
			mi.position = Vector3(float(g["x0"]) + cx * step, 0.0, float(g["z0"]) + cz * step)
			mi.custom_aabb = AABB(Vector3(0, hmin - 1.0, 0), Vector3(w * step, hmax - hmin + 2.0, d * step))
			var mat := ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("height_tex", htex)
			mat.set_shader_parameter("mask_tex", mtex)
			mat.set_shader_parameter("step", step)
			mat.set_shader_parameter("grid_size", Vector2i(nx, nz))
			mat.set_shader_parameter("chunk_cell", Vector2i(cx, cz))
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mi)


static func grid_mesh(w: int, d: int, step: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	verts.resize((w + 1) * (d + 1))
	for j in d + 1:
		for i in w + 1:
			verts[j * (w + 1) + i] = Vector3(i * step, 0.0, j * step)
	var idx := PackedInt32Array()
	idx.resize(w * d * 6)
	var k := 0
	for j in d:
		for i in w:
			var a := j * (w + 1) + i
			# same split as the trail builder's grids (a -> a+row+1 diagonal)
			idx[k] = a
			idx[k + 1] = a + w + 2
			idx[k + 2] = a + w + 1
			idx[k + 3] = a
			idx[k + 4] = a + 1
			idx[k + 5] = a + w + 2
			k += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _range_for(name: String) -> float:
	for k in DRAW_RANGE:
		if name.begins_with(k):
			return DRAW_RANGE[k]
	return 300.0


## Scenery: one MultiMesh per asset per 160 m chunk, so far chunks drop out.
func _scatter() -> void:
	var root := Node3D.new()
	root.name = "Scenery"
	add_child(root)
	var inst: Dictionary = layout["instances"]
	var touch := Main.is_touch()
	for name in inst:
		if not kit_meshes.has(name):
			push_warning("kit has no mesh " + name)
			continue
		var chunks := {}
		for it in inst[name]:
			var key := Vector2i(floori(float(it[0]) / CHUNK), floori(float(it[2]) / CHUNK))
			if not chunks.has(key):
				chunks[key] = []
			chunks[key].append(it)
		var rng := _range_for(name)
		if touch:
			rng *= 0.7
		for key in chunks:
			var list: Array = chunks[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = kit_meshes[name]
			mm.instance_count = list.size()
			var c := Vector3((key.x + 0.5) * CHUNK, 0.0, (key.y + 0.5) * CHUNK)
			var cy := 0.0
			for it in list:
				cy += float(it[1])
			c.y = cy / list.size()
			for i in list.size():
				var it: Array = list[i]
				var s := float(it[4])
				var b := Basis(Vector3.UP, float(it[3])).scaled(Vector3(s, s, s))
				mm.set_instance_transform(i, Transform3D(b, Vector3(float(it[0]), float(it[1]), float(it[2])) - c))
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.position = c
			mmi.visibility_range_end = rng
			mmi.visibility_range_end_margin = 20.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			if name.begins_with("Grass") or name.begins_with("Juniper") or (touch and not name.begins_with("Tree")):
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mmi)


## Tree trunks and big rocks near the trails are solid.
func _colliders() -> void:
	var body := StaticBody3D.new()
	body.name = "SceneryColliders"
	body.add_to_group("camera_ignore")
	add_child(body)
	for c in layout["colliders"]:
		var cs := CollisionShape3D.new()
		if c[0] == "tree":
			var cyl := CylinderShape3D.new()
			cyl.radius = float(c[4])
			cyl.height = float(c[5])
			cs.shape = cyl
			cs.position = Vector3(float(c[1]), float(c[2]) + cyl.height * 0.5, float(c[3]))
		else:
			var sp := SphereShape3D.new()
			sp.radius = float(c[4]) * 0.8
			cs.shape = sp
			cs.position = Vector3(float(c[1]), float(c[2]), float(c[3]))
		body.add_child(cs)


func _bridges() -> void:
	for b in layout["markers"]["bridges"]:
		var xf := Transform3D(Basis(Vector3.UP, float(b["yaw"])) * Basis(Vector3.RIGHT, float(b["pitch"])),
			Vector3(float(b["x"]), float(b["y"]), float(b["z"])))
		var mi := MeshInstance3D.new()
		mi.mesh = kit_meshes["BridgeSegment"]
		mi.transform = xf
		add_child(mi)
		var pier := MeshInstance3D.new()
		pier.mesh = kit_meshes["BridgePier"]
		pier.transform = xf
		add_child(pier)
		var body := StaticBody3D.new()
		body.transform = xf
		for part in [[Vector3(3.0, 0.1, 2.05), Vector3(0, -0.05, 0)], [Vector3(0.12, 1.0, 2.0), Vector3(-1.45, 0.5, 0)],
				[Vector3(0.12, 1.0, 2.0), Vector3(1.45, 0.5, 0)]]:
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = part[0]
			cs.shape = box
			cs.position = part[1]
			body.add_child(cs)
		add_child(body)


func _signs() -> void:
	var board_mats := {}
	for s in layout["markers"]["signs"]:
		var root := Node3D.new()
		root.position = Vector3(float(s["x"]), float(s["y"]), float(s["z"]))
		root.rotation.y = float(s["yaw"])
		add_child(root)
		var boards: Array = s["boards"]
		for k in boards.size():
			var bd: Dictionary = boards[k]
			var dy := -0.42 * k
			var post := MeshInstance3D.new()
			post.mesh = kit_meshes["SignPost"]
			post.position.y = dy + 0.42 * (boards.size() - 1)
			post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(post)
			var col: Color = LINE_COLORS.get(bd["color"], Color.BLACK)
			var lab := Label3D.new()
			var arrow := ""
			var dir := float(bd.get("dir", 0.0))
			if dir > 0.5:
				arrow = "< "
			elif dir < -0.5:
				arrow = " >"
			var sym: String = LINE_SYMBOL.get(bd["color"], "")
			var title: String = ("! " if bd.get("warn", false) else "") + (sym + " " if sym != "" else "") + String(bd["text"])
			lab.text = (arrow if dir > 0.5 else "") + title + (arrow if dir < -0.5 else "")
			if String(bd.get("sub", "")) != "":
				lab.text += "\n" + String(bd["sub"])
			lab.font_size = 40
			lab.pixel_size = 0.0029
			lab.modulate = col if bd["color"] != "finish" else Color(0.25, 0.2, 0.05)
			lab.outline_size = 0
			lab.line_spacing = -4
			lab.autowrap_mode = TextServer.AUTOWRAP_OFF
			lab.position = Vector3(-0.03, 1.62 + post.position.y, -0.141)
			lab.rotation.y = PI
			lab.double_sided = false
			lab.fixed_size = false
			root.add_child(lab)


func _flags() -> void:
	var mats := {}
	for fl in layout["markers"]["flags"]:
		var mi := MeshInstance3D.new()
		mi.mesh = kit_meshes["FlagMarker"]
		mi.position = Vector3(float(fl[0]), float(fl[1]), float(fl[2]))
		mi.rotation.y = randf() * TAU
		var c: String = fl[3]
		if not mats.has(c):
			var m := StandardMaterial3D.new()
			m.albedo_color = LINE_COLORS.get(c, Color.YELLOW)
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			mats[c] = m
		for si in mi.mesh.get_surface_count():
			if mi.mesh.surface_get_material(si) and String(mi.mesh.surface_get_material(si).resource_name).begins_with("Flag"):
				mi.set_surface_override_material(si, mats[c])
		mi.visibility_range_end = 260.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _start_finish() -> void:
	if is_dj:
		var st: Dictionary = layout["markers"]["start"]
		start_pos = Vector3(float(st["x"]), float(st["y"]), float(st["z"]))
		var lab := Label3D.new()
		lab.text = String(layout["name"]).to_upper()
		lab.font_size = 96
		lab.pixel_size = 0.014
		lab.modulate = Color(0.95, 0.9, 0.8)
		lab.outline_size = 18
		lab.position = start_pos + Vector3(0, 3.2, -7.0)
		add_child(lab)
		return
	# the start hut sits just uphill of the first metres of trail, its gate facing down
	var sx := transform.affine_inverse() * start_xform()
	start_pos = sx.origin
	var fwd := -sx.basis.z
	var hut := MeshInstance3D.new()
	hut.mesh = kit_meshes["StartHut"]
	hut.transform = Transform3D(sx.basis, start_pos - fwd * 8.4 + Vector3(0, -0.1, 0))
	add_child(hut)
	var fin: Dictionary = layout["markers"]["finish"]
	finish_pos = Vector3(float(fin["x"]), float(fin["y"]), float(fin["z"]))
	var arch := MeshInstance3D.new()
	arch.mesh = kit_meshes["FinishArch"]
	arch.position = finish_pos
	arch.rotation.y = float(fin["yaw"])
	add_child(arch)
	finish_dir = -arch.transform.basis.z
	var lab := Label3D.new()
	lab.text = "FINISH"
	lab.font_size = 96
	lab.pixel_size = 0.012
	lab.modulate = Color(0.12, 0.12, 0.12)
	lab.position = finish_pos + Vector3(0, 3.4, 0) - finish_dir * 0.19
	lab.rotation.y = float(fin["yaw"])
	add_child(lab)
	var lab2 := lab.duplicate() as Label3D
	lab2.text = layout["name"].to_upper()
	lab2.font_size = 64
	lab2.pixel_size = 0.009
	lab2.modulate = Color.WHITE
	lab2.position = start_pos - fwd * 6.62 + Vector3(0, 2.45, 0)
	lab2.rotation.y = sx.basis.get_euler().y + PI
	add_child(lab2)


## Distant peaks all round, and a skirt under the edges of the map.
func _backdrop() -> void:
	if is_dj:
		# open ground all round, following the park's own fall: level behind the
		# start deck, then the same gentle downhill grade as the riding area
		var grade := float(layout.get("grade", 0.045))
		var z_top := float(layout.get("grade_from", 0.0))
		var gm := StandardMaterial3D.new()
		gm.albedo_color = Color(0.27, 0.36, 0.17)
		gm.roughness = 1.0
		for part in [[Vector3(0, -0.25, z_top - 1000.0), 0.0], [Vector3(0, -0.25 - grade * 1000.0, z_top + 1000.0), atan(grade)]]:
			var g := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(3000, 2000.0 / cos(part[1]))
			g.mesh = plane
			g.material_override = gm
			g.position = part[0]
			g.rotation.x = part[1]
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(g)
			# and solid: ride off the end of a line and you're on grass, not falling
			var body := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(3000, 1.0, 2000.0 / cos(part[1]))
			cs.shape = box
			cs.position = Vector3(0, -0.5, 0)
			body.add_child(cs)
			body.position = part[0]
			body.rotation.x = part[1]
			add_child(body)
		return
	if kit_meshes.has("Backdrop"):
		var bd := MeshInstance3D.new()
		bd.mesh = kit_meshes["Backdrop"]
		# the kit's ring is 1.8-2.3 km out: pull it in to just beyond the map's walls
		bd.scale = Vector3(0.55, 0.6, 0.55)
		bd.position = Vector3(0, 120, 600)
		bd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bd)
	var skirt := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6000, 6000)
	skirt.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.20, 0.27, 0.18)
	m.roughness = 1.0
	skirt.material_override = m
	skirt.position = Vector3(0, 60, 600)
	skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(skirt)


# ------------------------------------------------------------------ riding
## Spawn at the top, in the start hut gate, facing down the start ramp.
func start_xform() -> Transform3D:
	var st: Dictionary = layout["markers"]["start"]
	if is_dj:
		return line_start_xform(_start_line)
	var ln: Dictionary = layout["lines"][0]
	var p0: Array = ln["pts"][0]
	var p1: Array = ln["pts"][2]
	var pos := Vector3(float(p0[0]), float(p0[1]) + 0.05, float(p0[2]))
	var dir := Vector3(float(p1[0]) - pos.x, 0, float(p1[2]) - pos.z).normalized()
	return global_transform * Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), pos)


var _start_line := "pro"


## Dirt jump park: the top of a line's roll-in, on the start deck.
func line_start_xform(line_id: String) -> Transform3D:
	var starts: Dictionary = layout["markers"]["starts"]
	var st: Dictionary = starts.get(line_id, layout["markers"]["start"])
	return global_transform * Transform3D(Basis(Vector3.UP, float(st["yaw"])),
		Vector3(float(st["x"]), float(st["y"]) + 0.05, float(st["z"])))


## Each press: the next line's roll-in (Pro, Mid, Flow, round again).
func next_start() -> Transform3D:
	var ids: Array = layout["markers"]["starts"].keys()
	_start_line = ids[(ids.find(_start_line) + 1) % ids.size()]
	return line_start_xform(_start_line)


## Start of a route (for tests): its first point, facing along it.
func route_xform(route_id: String) -> Transform3D:
	for r in layout["routes"]:
		if r["id"] == route_id:
			var p0: Array = r["pts"][0]
			var p1: Array = r["pts"][3]
			var dir := Vector3(float(p1[0]) - float(p0[0]), 0, float(p1[2]) - float(p0[2])).normalized()
			return global_transform * Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)),
				Vector3(float(p0[0]), float(p0[1]) + 0.05, float(p0[2])))
	return start_xform()


func route(route_id: String) -> Dictionary:
	for r in layout["routes"]:
		if r["id"] == route_id:
			return r
	return {}


## Mountain air: thinner haze than the baseplate (the map is a kilometre long),
## deeper sky, a higher sun. Applied while the bike is on the map.
const ENV := {"fog_density": 0.0004, "fog_light_color": Color(0.70, 0.78, 0.90),
	"sky_top": Color(0.20, 0.42, 0.78), "sky_horizon": Color(0.66, 0.76, 0.88), "sun_energy": 1.35,
	"sun_rot": Vector3(-42, -150, 0)}
## The dirt jump park: a clear afternoon in a clearing in the woods.
const DJ_ENV := {"fog_density": 0.0009, "fog_light_color": Color(0.74, 0.80, 0.86),
	"sky_top": Color(0.22, 0.45, 0.80), "sky_horizon": Color(0.68, 0.78, 0.88), "sun_energy": 1.4,
	"sun_rot": Vector3(-38, -130, 0)}
var _env_saved := {}
var _env_on := false


func _apply_env(on: bool) -> void:
	if on == _env_on:
		return
	_env_on = on
	var we := get_parent().get_node_or_null("WorldEnvironment") as WorldEnvironment
	var sun := get_parent().get_node_or_null("Sun") as DirectionalLight3D
	if we == null or sun == null:
		return
	var env := we.environment
	var sm := env.sky.sky_material as ProceduralSkyMaterial
	if on:
		_env_saved = {"fog_density": env.fog_density, "fog_light_color": env.fog_light_color,
			"sky_top": sm.sky_top_color, "sky_horizon": sm.sky_horizon_color, "sun_energy": sun.light_energy,
			"sun_rot": sun.rotation_degrees, "shadow": sun.directional_shadow_max_distance}
	var e: Dictionary = (DJ_ENV if is_dj else ENV) if on else _env_saved
	env.fog_density = e["fog_density"]
	env.fog_light_color = e["fog_light_color"]
	sm.sky_top_color = e["sky_top"]
	sm.sky_horizon_color = e["sky_horizon"]
	sun.light_energy = e["sun_energy"]
	sun.rotation_degrees = e["sun_rot"]


func _physics_process(delta: float) -> void:
	if bike == null or not is_instance_valid(bike):
		return
	var p := to_local(bike.global_position)
	var g: Dictionary = layout["grid"]
	var inside := p.x > float(g["x0"]) and p.z > float(g["z0"]) and p.x < float(g["x0"]) + float(g["nx"]) * float(g["step"]) \
		and p.z < float(g["z0"]) + float(g["nz"]) * float(g["step"])
	_apply_env(inside)
	if not inside or is_dj:
		timing = false
		return
	# the clock starts when you roll out of the start area, stops under the arch
	if not timing and p.distance_to(start_pos) < 1.5:
		run_time = 0.0
		_last_cp = -1
	if not timing and p.distance_to(start_pos) > 3.0 and p.distance_to(start_pos) < 10.0 and not bike.bailed:
		timing = true
		run_time = 0.0
		run_started.emit("")
	if timing:
		run_time += delta
		var rel := p - finish_pos
		if absf(rel.dot(finish_dir)) < 0.8 and Vector2(rel.x, rel.z).length() < 6.0:
			timing = false
			last_time = run_time
			if best_time < 0.0 or run_time < best_time:
				best_time = run_time
			run_finished.emit(run_time)
	# crash checkpoints: the last one you rode through is where you come back
	if not bike.bailed:
		for k in checkpoints.size():
			var cp: Dictionary = checkpoints[k]
			var q := Vector3(float(cp["x"]), float(cp["y"]), float(cp["z"]))
			if k != _last_cp and p.distance_to(q) < 3.5:
				_last_cp = k
				bike.spawn_xform = global_transform * Transform3D(Basis(Vector3.UP, float(cp["yaw"])), q + Vector3(0, 0.05, 0))


## For the HUD: "1:23.4" while running, last and best afterwards.
func timer_text() -> String:
	if timing:
		return _fmt(run_time)
	if last_time >= 0.0:
		return "Finish %s   best %s" % [_fmt(last_time), _fmt(best_time)]
	return ""


static func _fmt(t: float) -> String:
	return "%d:%04.1f" % [int(t) / 60, fmod(t, 60.0)]
