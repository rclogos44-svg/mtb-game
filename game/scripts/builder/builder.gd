class_name Builder
extends Node3D
## The map builder: Build mode (fly camera, tools, the ghost rider) and Ride
## mode (the normal bike on the map you're making), toggled with Tab.
## Every edit goes through `undo` and restarts the ghost.
##
## Coordinates: this node sits at ORIGIN; the plot runs from (0, 0) to
## (size_x, size_z) in this node's space, downhill along +z.

signal changed                    ## map edited (UI refreshes)
signal selection_changed
signal mode_changed

const ORIGIN := Vector3(0, 0, 4000)
const GROUND_MASK := 16           ## physics layer the terrain is also on (placement rays)

var main: Main
var map: BuilderMap
var terrain: BuilderTerrain
var ghost: BuilderGhost
var fly: BuilderCamera
var undo := BuilderUndo.new()
var is_open := false
var as_level := false             ## opened as a level to ride (Slopestyle): not saved unless you edit it
var mode := "build"
var tool := "select"              ## select, sculpt, path, piece, marker
var brush := {"tool": "raise", "size": 6.0, "strength": 0.5, "kind": 1}
var piece_type := "takeoff"
var path_width := 3.0
var path_bank := true
var path_max_bank := 30.0
var nodes := {}                   ## piece id -> Node3D
var selected := -1                ## piece id
var selected_marker := -1         ## marker number
var selected_path := -1           ## index into map.paths
var active_marker := 1            ## where the ghost starts
var last_marker := 1
var lip_test := {}                ## {"id": piece id, "kmh": float} -> ghost launches before that lip
var ui: BuilderUI
var autosave_every := 30.0
var _autosave_t := 0.0

var _pieces_root: Node3D
var _markers_root: Node3D
var _paths_root: Node3D
var _outside: Node3D
var _drag := {}
var _stroke := {}
var _col_t := 0.0


func _ready() -> void:
	position = ORIGIN
	visible = false


# ------------------------------------------------------------------ open / close
func open(m: BuilderMap) -> void:
	if is_open:
		close()
	map = m
	is_open = true
	as_level = false
	visible = true
	undo.clear()
	for c in get_children():
		c.queue_free()
	nodes.clear()
	terrain = BuilderTerrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.bind(map)
	terrain.get_node("Ground").collision_layer = 1 | GROUND_MASK
	_outside = Node3D.new()
	_outside.name = "Outside"
	add_child(_outside)
	_build_outside()
	_pieces_root = Node3D.new()
	_pieces_root.name = "Pieces"
	add_child(_pieces_root)
	_markers_root = Node3D.new()
	_markers_root.name = "Markers"
	add_child(_markers_root)
	_paths_root = Node3D.new()
	_paths_root.name = "Paths"
	add_child(_paths_root)
	ghost = BuilderGhost.new()
	ghost.name = "Ghost"
	ghost.source = ghost_args
	add_child(ghost)
	fly = BuilderCamera.new()
	fly.name = "FlyCam"
	add_child(fly)
	fly.look_from(to_global(Vector3(map.size_x * 0.5, 25.0 - map.slope * 10.0, -18.0)), to_global(Vector3(map.size_x * 0.5, -map.slope * 40.0, 40.0)))
	for p in map.pieces:
		_spawn(p)
	_draw_markers()
	_draw_paths()
	selected = -1
	selected_marker = -1
	selected_path = -1
	if not map.markers.is_empty():
		active_marker = int(map.markers[0]["n"])
		last_marker = active_marker
	if main and main.hud:
		main.hud.set("map", null)
	if ui == null:
		ui = BuilderUI.new()
		ui.name = "BuilderUI"
		ui.builder = self
		(main if main else self).add_child(ui)
	lip_test = {}
	_autosave_t = 0.0
	set_mode("build")
	changed.emit()


func close() -> void:
	if not is_open:
		return
	if not as_level:
		save()
	ghost.stop()
	set_mode("ride")
	is_open = false
	visible = false
	for c in get_children():
		c.queue_free()
	nodes.clear()
	if main:
		main.bike.reset_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))
		if main.hud:
			main.hud.visible = true
	mode_changed.emit()


func _process(delta: float) -> void:
	if not is_open or as_level:
		return
	_autosave_t += delta / maxf(Engine.time_scale, 1e-3)
	if _autosave_t >= autosave_every:
		_autosave_t = 0.0
		save()


func save() -> String:
	if map == null:
		return ""
	return BuilderStorage.save(map)


func set_mode(m: String) -> void:
	mode = m
	# markers, trail points and the ghost's lines are building aids: not in your face while riding
	for n in [_markers_root, _paths_root, ghost]:
		if n:
			n.visible = m == "build"
	var bike: Bike = main.bike if main else null
	if m == "build":
		as_level = false          # editing it makes it your own map
		if bike:
			bike.freeze = true
			bike.visible = false
			bike.collision_layer = 0
			bike.set_physics_process(false)
		_rig(false)
		fly.active = true
		fly.current = true
		ghost.request_restart()
	else:
		if ghost:
			ghost.stop()
			ghost._restart_in = -1.0
		if fly:
			fly.active = false
		_end_drag()
		if bike:
			bike.freeze = false
			bike.visible = true
			bike.collision_layer = 1
			bike.set_physics_process(true)
		_rig(true)
		if is_open and m == "ride" and not as_level:
			save()
			if not teleport_to_marker(last_marker) and not teleport_to_marker(active_marker):
				if not map.markers.is_empty():
					teleport_to_marker(int(map.markers[0]["n"]))
				elif bike:
					var x := map.size_x * 0.5
					bike.reset_bike(_bike_xform(Vector3(x, terrain.ground_at(x, 3.0), 3.0), 0.0))
	mode_changed.emit()


func _rig(on: bool) -> void:
	if main == null or main.cam == null:
		return
	main.cam.set_process(on)
	main.cam.set_process_unhandled_input(on)
	var c: Camera3D = main.cam.get("cam")
	if c and on:
		c.current = true


## Solid grass all round the plot, on the base slope (so you can ride off the edge).
func _build_outside() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.31, 0.36, 0.17)
	mat.roughness = 1.0
	var sx := map.size_x
	var sz := map.size_z
	var far := 120.0
	var strips := [Rect2(-far, -far, far, sz + 2.0 * far), Rect2(sx, -far, far, sz + 2.0 * far),
		Rect2(0.0, -far, sx, far), Rect2(0.0, sz, sx, far)]
	var body := StaticBody3D.new()
	body.collision_layer = 1 | GROUND_MASK
	_outside.add_child(body)
	var tilt := Basis(Vector3.RIGHT, atan(map.slope))     # +z goes down
	for r in strips:
		var c := Vector3(r.position.x + r.size.x * 0.5, 0.0, r.position.y + r.size.y * 0.5)
		c.y = -map.slope * c.z - 0.25
		var size := Vector3(r.size.x, 0.5, r.size.y / cos(atan(map.slope)))
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.transform = Transform3D(tilt, c)
		body.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		mi.transform = Transform3D(tilt, c - Vector3(0, 0.02, 0))
		_outside.add_child(mi)


# ------------------------------------------------------------------ pieces
func piece(id: int) -> Dictionary:
	for p in map.pieces:
		if int(p["id"]) == id:
			return p
	return {}


func add_piece(type: String, pos: Vector3, yaw: float, params := {}) -> int:
	var p := {"type": type, "pos": Vector3(pos.x, 0, pos.z), "yaw": yaw, "params": params.duplicate(), "id": map.next_id()}
	var snap := p.duplicate(true)
	undo.push(func(): _insert_piece(snap.duplicate(true)), func(): _delete_piece(int(snap["id"])), "add " + type)
	return int(p["id"])


func remove_piece(id: int) -> void:
	var p := piece(id)
	if p.is_empty():
		return
	var snap := p.duplicate(true)
	var at := map.pieces.find(p)
	undo.push(func(): _delete_piece(id), func(): _insert_piece(snap.duplicate(true), at), "delete " + String(snap["type"]))


func duplicate_piece(id: int) -> int:
	var p := piece(id)
	if p.is_empty():
		return -1
	var yaw := float(p["yaw"])
	var off := Vector3(cos(yaw), 0, -sin(yaw)) * 4.0
	return add_piece(String(p["type"]), Vector3(p["pos"]) + off, yaw, p["params"])


func set_piece_param(id: int, name: String, value: float) -> void:
	var p := piece(id)
	if p.is_empty():
		return
	var had: bool = p["params"].has(name)
	var old: float = float(p["params"].get(name, 0.0))
	undo.push(func(): _set_param(id, name, value, true), func(): _set_param(id, name, old, had), "change " + name)


## Move/rotate a piece (one undo step).
func set_piece_xform(id: int, pos: Vector3, yaw: float, old_pos := Vector3.INF, old_yaw := INF) -> void:
	var p := piece(id)
	if p.is_empty():
		return
	var op: Vector3 = Vector3(p["pos"]) if old_pos == Vector3.INF else old_pos
	var oy: float = float(p["yaw"]) if old_yaw == INF else old_yaw
	undo.push(func(): _place(id, pos, yaw), func(): _place(id, op, oy), "move")


func _set_param(id: int, name: String, value: float, present: bool) -> void:
	var p := piece(id)
	if p.is_empty():
		return
	if present:
		p["params"][name] = value
	else:
		p["params"].erase(name)
	rebuild_piece(id)


func _place(id: int, pos: Vector3, yaw: float) -> void:
	var p := piece(id)
	if p.is_empty():
		return
	p["pos"] = Vector3(pos.x, 0, pos.z)
	p["yaw"] = yaw
	rebuild_piece(id)


func _insert_piece(p: Dictionary, at := -1) -> void:
	if at < 0 or at > map.pieces.size():
		map.pieces.append(p)
	else:
		map.pieces.insert(at, p)
	_spawn(p)
	_edited()


func _delete_piece(id: int) -> void:
	var p := piece(id)
	if p.is_empty():
		return
	map.pieces.erase(p)
	if nodes.has(id):
		nodes[id].queue_free()
		_pieces_root.remove_child(nodes[id])
		nodes.erase(id)
	if selected == id:
		select(-1)
	_edited()


func rebuild_piece(id: int) -> void:
	var p := piece(id)
	if nodes.has(id):
		_pieces_root.remove_child(nodes[id])
		nodes[id].queue_free()
		nodes.erase(id)
	if not p.is_empty():
		_spawn(p)
	_edited()


func rebuild_all_pieces() -> void:
	for id in nodes.keys():
		_pieces_root.remove_child(nodes[id])
		nodes[id].queue_free()
	nodes.clear()
	for p in map.pieces:
		_spawn(p)


func _spawn(p: Dictionary) -> void:
	var n := PieceFactory.build(p, map, terrain.ground_at)
	_pieces_root.add_child(n)
	nodes[int(p["id"])] = n
	if int(p["id"]) == selected:
		_highlight(n, true)


func select(id: int) -> void:
	if selected >= 0 and nodes.has(selected):
		_highlight(nodes[selected], false)
	selected = id
	if id >= 0:
		selected_marker = -1
		selected_path = -1
	if id >= 0 and nodes.has(id):
		_highlight(nodes[id], true)
	selection_changed.emit()


func _highlight(n: Node3D, on: bool) -> void:
	var ring := n.get_node_or_null("SelectRing")
	if on and ring == null:
		var mi := MeshInstance3D.new()
		mi.name = "SelectRing"
		var tm := TorusMesh.new()
		tm.inner_radius = 2.6
		tm.outer_radius = 2.8
		mi.mesh = tm
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.85, 0.2)
		mi.material_override = mat
		mi.position = Vector3(0, 0.15, 0)
		n.add_child(mi)
	elif not on and ring:
		ring.queue_free()


# ------------------------------------------------------------------ markers
func marker(n: int) -> Dictionary:
	for mk in map.markers:
		if int(mk["n"]) == n:
			return mk
	return {}


func place_marker(n: int, pos: Vector3, yaw: float) -> void:
	var old := marker(n).duplicate(true)
	var mk := {"n": n, "pos": pos, "yaw": yaw}
	undo.push(func(): _set_marker(n, mk), func(): _set_marker(n, old), "marker %d" % n)
	if map.markers.size() == 1 or marker(active_marker).is_empty():
		active_marker = n


func remove_marker(n: int) -> void:
	var old := marker(n).duplicate(true)
	if old.is_empty():
		return
	undo.push(func(): _set_marker(n, {}), func(): _set_marker(n, old), "delete marker %d" % n)


func _set_marker(n: int, mk: Dictionary) -> void:
	var cur := marker(n)
	if not cur.is_empty():
		map.markers.erase(cur)
	if not mk.is_empty():
		map.markers.append(mk.duplicate(true))
		map.markers.sort_custom(func(a, b): return int(a["n"]) < int(b["n"]))
	_draw_markers()
	_edited()


func next_free_marker() -> int:
	for n in range(1, 10):
		if marker(n).is_empty():
			return n
	return selected_marker if selected_marker > 0 else 9


## Bike spawn transform (global) for a plot-space point and heading yaw.
func _bike_xform(pos: Vector3, yaw: float) -> Transform3D:
	return global_transform * Transform3D(Basis(Vector3.UP, yaw + PI), pos + Vector3(0, 0.05, 0))


func marker_xform(n: int) -> Variant:
	var mk := marker(n)
	if mk.is_empty():
		return null
	return Transform3D(Basis(Vector3.UP, float(mk["yaw"]) + PI), Vector3(mk["pos"]) + Vector3(0, 0.05, 0))


func teleport_to_marker(n: int) -> bool:
	var mk := marker(n)
	if mk.is_empty() or main == null:
		return false
	main.bike.reset_bike(_bike_xform(Vector3(mk["pos"]), float(mk["yaw"])))
	last_marker = n
	active_marker = n
	return true


func _draw_markers() -> void:
	for c in _markers_root.get_children():
		c.queue_free()
	for mk in map.markers:
		var root := Node3D.new()
		root.position = Vector3(mk["pos"])
		root.rotation.y = float(mk["yaw"])
		var post := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.06
		cm.bottom_radius = 0.06
		cm.height = 2.2
		post.mesh = cm
		post.position = Vector3(0, 1.1, 0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.2, 0.6, 1.0) if int(mk["n"]) != active_marker else Color(0.2, 1.0, 0.5)
		post.material_override = mat
		root.add_child(post)
		var arrow := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(0.8, 1.2, 0.08)
		arrow.mesh = pm
		arrow.rotation = Vector3(PI * 0.5, 0, 0)
		arrow.position = Vector3(0, 0.08, 0.9)
		arrow.material_override = mat
		root.add_child(arrow)
		var lab := Label3D.new()
		lab.text = str(mk["n"])
		lab.font_size = 96
		lab.pixel_size = 0.008
		lab.outline_size = 12
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.no_depth_test = true
		lab.position = Vector3(0, 2.6, 0)
		root.add_child(lab)
		root.set_meta("marker", int(mk["n"]))
		_markers_root.add_child(root)


# ------------------------------------------------------------------ paths
func add_path_point(at: Vector3) -> void:
	var before := _paths_copy()
	if selected_path < 0 or selected_path >= map.paths.size():
		map.paths.append({"pts": [], "width": path_width, "bank": path_bank, "max_bank": path_max_bank})
		selected_path = map.paths.size() - 1
	map.paths[selected_path]["pts"].append(Vector2(at.x, at.z))
	_commit_paths(before, "path point")


func remove_last_path_point() -> void:
	if selected_path < 0 or selected_path >= map.paths.size():
		return
	var before := _paths_copy()
	var pts: Array = map.paths[selected_path]["pts"]
	pts.pop_back()
	if pts.is_empty():
		map.paths.remove_at(selected_path)
		selected_path = -1
	_commit_paths(before, "remove path point")


func delete_path(i: int) -> void:
	if i < 0 or i >= map.paths.size():
		return
	var before := _paths_copy()
	map.paths.remove_at(i)
	selected_path = -1
	_commit_paths(before, "delete path")


func set_path_prop(i: int, key: String, value: Variant) -> void:
	if i < 0 or i >= map.paths.size():
		return
	var before := _paths_copy()
	map.paths[i][key] = value
	_commit_paths(before, "path " + key)


func move_path_point(i: int, k: int, at: Vector3, before := []) -> void:
	if before.is_empty():
		before = _paths_copy()
	map.paths[i]["pts"][k] = Vector2(at.x, at.z)
	_commit_paths(before, "move path point")


func _paths_copy() -> Array:
	return map.paths.duplicate(true)


func _commit_paths(before: Array, label: String) -> void:
	var after := _paths_copy()
	undo.push(func(): _set_paths(after), func(): _set_paths(before), label)


func _set_paths(ps: Array) -> void:
	map.paths = ps.duplicate(true)
	_terrain_changed(Rect2i(0, 0, map.nx, map.nz))
	_draw_paths()


func _draw_paths() -> void:
	for c in _paths_root.get_children():
		c.queue_free()
	if tool != "path" and tool != "select":
		return
	for i in map.paths.size():
		for k in map.paths[i]["pts"].size():
			var q: Vector2 = map.paths[i]["pts"][k]
			var mi := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.3
			sm.height = 0.6
			mi.mesh = sm
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(1.0, 0.55, 0.15) if i == selected_path else Color(0.9, 0.9, 0.9)
			mi.material_override = mat
			mi.position = Vector3(q.x, terrain.ground_at(q.x, q.y) + 0.3, q.y)
			mi.set_meta("path_point", [i, k])
			_paths_root.add_child(mi)


## Which path a piece at `p` would snap onto: {"pos", "dir"} or {}.
func path_snap(p: Vector3) -> Dictionary:
	var best := {}
	var bd := INF
	for path in map.paths:
		if path["pts"].size() < 2:
			continue
		var n := BuilderPaths.nearest(path, p)
		var d := Vector2(n["pos"].x - p.x, n["pos"].z - p.z).length()
		if d < float(path.get("width", 3.0)) * 0.5 + 1.5 and d < bd:
			bd = d
			best = n
	return best


# ------------------------------------------------------------------ terrain edits
func _terrain_changed(rect: Rect2i) -> void:
	terrain.rebuild(rect)
	terrain.refresh(rect, true)
	rebuild_all_pieces()
	_edited()


func _edited() -> void:
	if ghost and mode == "build":
		ghost.request_restart()
	changed.emit()


func begin_stroke(at: Vector3) -> void:
	terrain.defer_carve = true
	_stroke = {"heights": map.heights.duplicate(), "paint": map.paint.duplicate(), "rect": Rect2i(),
		"from": at, "height": terrain.ground_at(at.x, at.z), "last": at}


func stroke_to(at: Vector3) -> void:
	if _stroke.is_empty():
		return
	var t: String = brush["tool"]
	var extra := {"height": _stroke["height"], "kind": brush["kind"]}
	if t == "slope":
		_stroke["last"] = at
		return
	var r := terrain.stroke(t, at, brush["size"], brush["strength"], extra)
	_stroke["rect"] = r if _stroke["rect"].size == Vector2i.ZERO else _stroke["rect"].merge(r)
	_col_t -= get_process_delta_time() / maxf(Engine.time_scale, 1e-3)
	terrain.refresh(r, _col_t <= 0.0)
	if _col_t <= 0.0:
		_col_t = 0.2


func end_stroke() -> void:
	if _stroke.is_empty():
		return
	if brush["tool"] == "slope":
		var a: Vector3 = _stroke["from"]
		var b: Vector3 = _stroke["last"]
		var A := Vector3(a.x, terrain.ground_at(a.x, a.z), a.z)
		var B := Vector3(b.x, terrain.ground_at(b.x, b.z), b.z)
		var L := Vector2(b.x - a.x, b.z - a.z).length()
		var n := maxi(1, int(L / 0.5))
		for i in n + 1:
			var p := A.lerp(B, float(i) / n)
			var r := terrain.stroke("slope", p, brush["size"], 1.0, {"from": A, "to": B})
			_stroke["rect"] = r if _stroke["rect"].size == Vector2i.ZERO else _stroke["rect"].merge(r)
	terrain.defer_carve = false
	var rect: Rect2i = terrain.clip(_stroke["rect"])
	if rect.size.x > 0 and rect.size.y > 0:
		var after := terrain.snapshot(rect)
		var before := _slice(_stroke["heights"], _stroke["paint"], rect)
		undo.record(func(): terrain.restore(after); _after_restore(), func(): terrain.restore(before); _after_restore(), "sculpt")
		_terrain_changed(rect)
	_stroke = {}


func _after_restore() -> void:
	rebuild_all_pieces()
	_edited()


func _slice(h: PackedFloat32Array, p: PackedByteArray, rect: Rect2i) -> Dictionary:
	var hs := PackedFloat32Array()
	var ps := PackedByteArray()
	for iz in range(rect.position.y, rect.end.y):
		var row := iz * map.nx
		hs.append_array(h.slice(row + rect.position.x, row + rect.end.x))
		ps.append_array(p.slice(row + rect.position.x, row + rect.end.x))
	return {"rect": rect, "heights": hs, "paint": ps}


# ------------------------------------------------------------------ the ghost
func all_lips() -> Array:
	var out: Array = []
	for n in nodes.values():
		out.append_array(n.get_meta("lips", []))
	return out


func all_landings() -> Array:
	var out: Array = []
	for n in nodes.values():
		out.append_array(n.get_meta("landings", []))
	return out


## What the ghost rides: from the active marker along the path it starts on.
func ghost_args() -> Dictionary:
	if not lip_test.is_empty() and nodes.has(int(lip_test["id"])):
		var lips: Array = nodes[int(lip_test["id"])].get_meta("lips", [])
		if not lips.is_empty():
			var lip: Dictionary = lips[0]
			var d: Vector3 = lip["dir"]
			var fl := Vector3(d.x, 0, d.z).normalized()
			var at: Vector3 = Vector3(lip["pos"]) - fl * 8.0
			var hit := _surface(at)
			var y: float = hit if not is_nan(hit) else terrain.ground_at(at.x, at.z)
			var yaw := atan2(fl.x, fl.z)
			# start fast enough to reach the lip at the chosen speed (the climb costs speed)
			var v := float(lip_test["kmh"]) / 3.6
			var v0 := sqrt(v * v + 2.0 * 9.8 * maxf(Vector3(lip["pos"]).y - y, 0.0))
			return {"from": Transform3D(Basis(Vector3.UP, yaw + PI), Vector3(at.x, y + 0.05, at.z)), "path": {},
				"lips": lips, "landings": all_landings(), "v0": v0, "pedal": 0.0}
	var from: Variant = marker_xform(active_marker)
	var path := {}
	if from != null:
		var p: Vector3 = (from as Transform3D).origin
		var bd := 6.0
		for pt in map.paths:
			if pt["pts"].size() < 2:
				continue
			var n := BuilderPaths.nearest(pt, p)
			var d := Vector2(n["pos"].x - p.x, n["pos"].z - p.z).length()
			if d < bd:
				bd = d
				path = pt
	return {"from": from, "path": path, "lips": all_lips(), "landings": all_landings()}


# ------------------------------------------------------------------ input
func _unhandled_input(e: InputEvent) -> void:
	if not is_open:
		return
	if e is InputEventKey and e.pressed and not e.echo:
		var k: Key = e.physical_keycode if e.physical_keycode != KEY_NONE else e.keycode
		if k == KEY_TAB:
			set_mode("ride" if mode == "build" else "build")
			_handled()
			return
		if k == KEY_ESCAPE:
			if ui and ui.maps_panel.visible:
				ui.maps_panel.visible = false
			elif not _drag.is_empty() or not _stroke.is_empty():
				_end_drag()
			else:
				close()
			_handled()
			return
		if e.ctrl_pressed and k == KEY_S:
			save()
			_handled()
			return
		if mode == "ride":
			if as_level and k != KEY_R:
				return                # area keys belong to the game here
			if k >= KEY_1 and k <= KEY_9:
				teleport_to_marker(k - KEY_0)
				_handled()
			elif k == KEY_R:
				teleport_to_marker(last_marker)
				_handled()
			return
		_build_key(e, k)
	elif mode == "build" and (e is InputEventMouseButton or e is InputEventMouseMotion):
		_mouse(e)


func _handled() -> void:
	var vp := get_viewport()
	if vp:
		vp.set_input_as_handled()


func _build_key(e: InputEventKey, k: Key) -> void:
	if e.ctrl_pressed:
		match k:
			KEY_Z:
				if e.shift_pressed:
					undo.redo()
				else:
					undo.undo()
			KEY_Y:
				undo.redo()
			KEY_D:
				if selected >= 0:
					select(duplicate_piece(selected))
		_handled()
		return
	match k:
		KEY_DELETE, KEY_BACKSPACE:
			if tool == "path" and k == KEY_BACKSPACE:
				remove_last_path_point()
			elif selected >= 0:
				remove_piece(selected)
			elif selected_marker > 0:
				remove_marker(selected_marker)
				selected_marker = -1
			elif selected_path >= 0:
				delete_path(selected_path)
			_handled()
		KEY_R:
			if selected >= 0:
				var p := piece(selected)
				var step := deg_to_rad(15.0 if e.shift_pressed else 5.0)
				set_piece_xform(selected, Vector3(p["pos"]), float(p["yaw"]) + step)
				_handled()
		KEY_F:
			if selected >= 0 and nodes.has(selected):
				fly.focus(nodes[selected].global_position)
			elif selected_marker > 0:
				fly.focus(to_global(Vector3(marker(selected_marker)["pos"])))
			_handled()
		KEY_ENTER, KEY_KP_ENTER:
			if tool == "path":
				selected_path = -1
				_draw_paths()
				_handled()
		_:
			if k >= KEY_1 and k <= KEY_9 and tool == "marker":
				selected_marker = k - KEY_0
				_handled()


func set_tool(t: String) -> void:
	tool = t
	_end_drag()
	if t != "path":
		selected_path = -1 if t != "select" else selected_path
	_draw_paths()
	selection_changed.emit()


## Height of the first surface (ground or a prop) under a plot point, NAN if none.
func _surface(at: Vector3) -> float:
	var a := to_global(Vector3(at.x, at.y + 60.0, at.z))
	var q := PhysicsRayQueryParameters3D.create(a, a - Vector3(0, 200, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return to_local(hit["position"]).y if not hit.is_empty() else NAN


## Mouse ray: first hit {"pos" (plot space), "collider"} or {}.
func pick(screen: Vector2, mask := 1) -> Dictionary:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return {}
	var a := cam.project_ray_origin(screen)
	var b := a + cam.project_ray_normal(screen) * 1500.0
	var q := PhysicsRayQueryParameters3D.create(a, b, mask)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	return {"pos": to_local(hit["position"]), "collider": hit["collider"], "normal": hit["normal"]}


func _piece_of(n: Node) -> int:
	while n and n != self:
		if n.has_meta("piece_id"):
			return int(n.get_meta("piece_id"))
		n = n.get_parent()
	return -1


func _mouse(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.button_index != MOUSE_BUTTON_LEFT:
			return
		if e.pressed:
			_press(e.position, e.shift_pressed)
		else:
			_release(e.position)
		_handled()
	elif e is InputEventMouseMotion and not _drag.is_empty() or not _stroke.is_empty():
		if e is InputEventMouseMotion:
			_motion(e.position)
			_handled()


func _press(sp: Vector2, shift: bool) -> void:
	match tool:
		"select":
			var hit := pick(sp)
			# path points and markers first (they're small)
			var pp := _near_path_point(hit.get("pos", Vector3.INF))
			if not pp.is_empty():
				selected_path = pp[0]
				_drag = {"kind": "path_point", "i": pp[0], "k": pp[1], "before": _paths_copy()}
				select(-1)
				selected_path = pp[0]
				_draw_paths()
				return
			var mk := _near_marker(hit.get("pos", Vector3.INF))
			if mk > 0:
				select(-1)
				selected_marker = mk
				_drag = {"kind": "marker", "n": mk, "old": marker(mk).duplicate(true)}
				selection_changed.emit()
				return
			var id := _piece_of(hit.get("collider")) if not hit.is_empty() else -1
			select(id)
			selected_marker = -1
			if id >= 0:
				var p := piece(id)
				var g := pick(sp, GROUND_MASK)
				_drag = {"kind": "piece", "id": id, "old_pos": Vector3(p["pos"]), "yaw": float(p["yaw"]),
					"grab": (Vector3(p["pos"]) - Vector3(g["pos"])) if not g.is_empty() else Vector3.ZERO, "moved": false}
		"piece":
			var g := pick(sp, 1)
			if g.is_empty():
				return
			var pos: Vector3 = g["pos"]
			var yaw := fly.yaw + PI      # facing away from the camera
			var sn := path_snap(pos)
			if not sn.is_empty():
				pos = sn["pos"]
				yaw = atan2(sn["dir"].x, sn["dir"].z)
			select(add_piece(piece_type, pos, yaw, PieceCatalog.defaults(piece_type)))
		"marker":
			var g := pick(sp, 1)
			if g.is_empty():
				return
			var n := selected_marker if selected_marker > 0 else next_free_marker()
			var yaw := fly.yaw + PI
			var sn := path_snap(g["pos"])
			if not sn.is_empty():
				yaw = atan2(sn["dir"].x, sn["dir"].z)
			place_marker(n, g["pos"], yaw)
			selected_marker = n
			active_marker = n
			_draw_markers()
			_edited()
		"sculpt":
			var g := pick(sp, GROUND_MASK)
			if g.is_empty():
				return
			begin_stroke(g["pos"])
			stroke_to(g["pos"])
		"path":
			var g := pick(sp, GROUND_MASK)
			if not g.is_empty():
				add_path_point(g["pos"])
				_draw_paths()


func _motion(sp: Vector2) -> void:
	if not _stroke.is_empty():
		var g := pick(sp, GROUND_MASK)
		if not g.is_empty():
			stroke_to(g["pos"])
		return
	var g := pick(sp, GROUND_MASK)
	if g.is_empty():
		return
	match _drag.get("kind", ""):
		"piece":
			var id: int = _drag["id"]
			var p := piece(id)
			var pos: Vector3 = Vector3(g["pos"]) + Vector3(_drag["grab"])
			var yaw := float(_drag["yaw"])
			var sn := path_snap(pos)
			if not sn.is_empty():
				pos = sn["pos"]
				yaw = atan2(sn["dir"].x, sn["dir"].z)
			p["pos"] = Vector3(pos.x, 0, pos.z)
			p["yaw"] = yaw
			_drag["moved"] = true
			if nodes.has(id):
				nodes[id].transform = PieceFactory.placement(p, terrain.ground_at, PieceWood.upright(String(p["type"])))
		"marker":
			var mk := marker(int(_drag["n"]))
			if not mk.is_empty():
				mk["pos"] = Vector3(g["pos"])
				_draw_markers()
		"path_point":
			map.paths[_drag["i"]]["pts"][_drag["k"]] = Vector2(g["pos"].x, g["pos"].z)
			_draw_paths()


func _release(_sp: Vector2) -> void:
	if not _stroke.is_empty():
		end_stroke()
		return
	match _drag.get("kind", ""):
		"piece":
			if _drag["moved"]:
				var p := piece(int(_drag["id"]))
				set_piece_xform(int(_drag["id"]), Vector3(p["pos"]), float(p["yaw"]), Vector3(_drag["old_pos"]), float(_drag["yaw"]))
		"marker":
			var n: int = _drag["n"]
			var now := marker(n).duplicate(true)
			var old: Dictionary = _drag["old"]
			if not now.is_empty() and Vector3(now["pos"]) != Vector3(old["pos"]):
				_set_marker(n, old)
				undo.push(func(): _set_marker(n, now), func(): _set_marker(n, old), "move marker")
		"path_point":
			_commit_paths(_drag["before"], "move path point")
	_drag = {}


func _end_drag() -> void:
	if not _stroke.is_empty():
		end_stroke()
	if not _drag.is_empty():
		_release(Vector2.ZERO)


func _near_path_point(p: Vector3) -> Array:
	if p == Vector3.INF:
		return []
	for i in map.paths.size():
		for k in map.paths[i]["pts"].size():
			var q: Vector2 = map.paths[i]["pts"][k]
			if Vector2(q.x - p.x, q.y - p.z).length() < 1.0:
				return [i, k]
	return []


func _near_marker(p: Vector3) -> int:
	if p == Vector3.INF:
		return -1
	for mk in map.markers:
		if Vector2(mk["pos"].x - p.x, mk["pos"].z - p.z).length() < 1.0:
			return int(mk["n"])
	return -1
