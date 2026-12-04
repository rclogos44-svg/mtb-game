extends SceneTree
## Map builder: data, terrain, undo, paths, pieces, storage.
##   godot --headless --path game --fixed-fps 120 -s tests/builder_test.gd

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + detail)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	test_map()
	await test_terrain()
	test_undo_paths()
	await test_dirt_pieces()
	await test_wood_pieces()
	test_storage()
	await test_real_berms()
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)


# ------------------------------------------------------------------ Task 1: map data
func test_map() -> void:
	var m := BuilderMap.new_plot(100.0, 150.0, 0.04)
	check("new plot has the right grid", m.nx == 201 and m.nz == 301 and absf(m.height_at(10.0, 100.0) + 4.0) < 1e-4,
		"nx %d nz %d h %.3f" % [m.nx, m.nz, m.height_at(10.0, 100.0)])

	m.name = "Test line"
	m.heights[m.index(20, 30)] += 1.5
	m.heights[m.index(21, 30)] -= 0.5
	m.paint[m.index(5, 5)] = 1
	m.paths.append({"pts": [Vector2(1, 2), Vector2(3, 40)], "width": 2.5, "bank": true, "max_bank": 30.0})
	m.pieces.append({"type": "takeoff", "pos": Vector3(5, 0, 20), "yaw": 0.3, "params": {"height": 1.8}, "id": m.next_id()})
	m.markers.append({"n": 1, "pos": Vector3(0, 0, 2), "yaw": 0.0})
	var back := BuilderMap.from_dict(JSON.parse_string(JSON.stringify(m.to_dict())))
	var same := back.nx == m.nx and back.nz == m.nz and back.name == m.name and absf(back.slope - m.slope) < 1e-6
	var maxd := 0.0
	for i in m.heights.size():
		maxd = maxf(maxd, absf(back.heights[i] - m.heights[i]))
	same = same and maxd < 1e-4 and back.paint == m.paint
	same = same and back.paths.size() == 1 and back.paths[0]["pts"][1] == Vector2(3, 40) and back.paths[0]["width"] == 2.5
	same = same and back.pieces.size() == 1 and back.pieces[0]["pos"] == Vector3(5, 0, 20) and back.pieces[0]["params"]["height"] == 1.8
	same = same and back.markers.size() == 1 and back.markers[0]["pos"] == Vector3(0, 0, 2)
	same = same and back.next_id() > m.pieces[0]["id"]
	check("save/load round trip is identical", same, "max height diff %.6f" % maxd)

	var partial := BuilderMap.from_dict({"version": 1, "size": [100, 150]})
	check("loads a map with missing keys", partial != null and partial.nx == 201 and absf(partial.slope - 0.04) < 1e-6 and partial.pieces.is_empty())


# ------------------------------------------------------------------ Task 2: terrain
func ray_y(t: BuilderTerrain, x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(t.to_global(Vector3(x, 200, z)), t.to_global(Vector3(x, -200, z)))
	var hit: Dictionary = t.get_world_3d().direct_space_state.intersect_ray(q)
	return t.to_local(hit["position"]).y if hit else NAN


func test_terrain() -> void:
	var m := BuilderMap.new_plot(100.0, 150.0, 0.04)
	var t := BuilderTerrain.new()
	root.add_child(t)
	t.position = Vector3(0, 0, 4000)
	t.bind(m)
	var r := t.stroke("raise", Vector3(50, 0, 75), 10.0, 1.0)
	for i in 3:
		r = r.merge(t.stroke("raise", Vector3(50, 0, 75), 10.0, 1.0))
	t.refresh(r, true)
	await physics_frame
	await physics_frame
	var ry := ray_y(t, 50.0, 75.0)
	check("raise stroke lifts the ground and collision agrees", m.height_at(50, 75) > -3.0 + 0.5 and absf(ry - m.height_at(50, 75)) < 0.02,
		"map %.3f ray %.3f" % [m.height_at(50, 75), ry])

	for i in 6:
		t.stroke("flatten", Vector3(30, 0, 40), 8.0, 1.0, {"height": -1.0})
	var flat := true
	for p in [Vector2(30, 40), Vector2(31, 40), Vector2(30, 41.5), Vector2(28.5, 39)]:
		flat = flat and absf(m.height_at(p.x, p.y) + 1.0) < 0.02
	check("flatten levels to the clicked height", flat, "h %.3f" % m.height_at(31, 40))

	var a := Vector3(70, -2.0, 20)
	var b := Vector3(70, -6.0, 60)
	var z := 20.0
	while z <= 60.0:
		t.stroke("slope", Vector3(70, 0, z), 6.0, 1.0, {"from": a, "to": b})
		z += 0.5
	var worst := 0.0
	for k in range(2, 19):
		var zz := 20.0 + k * 2.0
		worst = maxf(worst, absf(m.height_at(70, zz) - lerpf(-2.0, -6.0, (zz - 20.0) / 40.0)))
	check("slope makes an even incline", worst < 0.05, "worst %.3f" % worst)

	t.stroke("paint", Vector3(10, 0, 10), 4.0, 1.0, {"kind": 1})
	check("paint marks dirt", m.paint[m.index(20, 20)] == 1 and m.paint[m.index(60, 60)] == 0)

	var before := m.heights.duplicate()
	var corner := t.snapshot(Rect2i(0, 0, 40, 40))
	var er := t.stroke("raise", Vector3(0, 0, 0), 30.0, 1.0)
	t.refresh(er, true)
	await physics_frame
	await physics_frame
	var ok := er.position.x >= 0 and er.position.y >= 0 and er.end.x <= m.nx and er.end.y <= m.nz
	var pts := ""
	for p in [Vector2(0.2, 0.2), Vector2(6, 3), Vector2(2, 9)]:
		var y := ray_y(t, p.x, p.y)
		pts += " %.3f/%.3f" % [y, m.height_at(p.x, p.y)]
		ok = ok and absf(y - m.height_at(p.x, p.y)) < 0.02
	check("edge stroke stays in bounds and matches", ok, str(er) + pts)

	var snap := t.snapshot(er)
	t.restore(corner)
	t.stroke("lower", Vector3(5, 0, 5), 6.0, 1.0)
	t.restore(t.snapshot(Rect2i()))   # an empty snapshot is harmless
	var full := t.snapshot(Rect2i(0, 0, m.nx, m.nz))
	t.restore(corner)
	var diff := 0.0
	for i in 40:
		for j in 40:
			diff = maxf(diff, absf(m.heights[m.index(i, j)] - before[m.index(i, j)]))
	check("snapshot/restore puts heights back exactly", diff == 0.0 and snap.has("rect") and full.has("rect"), "diff %.6f" % diff)
	t.queue_free()


# ------------------------------------------------------------------ Task 3: undo and paths
func test_undo_paths() -> void:
	var m := BuilderMap.new_plot(100.0, 150.0, 0.04)
	var t := BuilderTerrain.new()
	root.add_child(t)
	t.bind(m)
	var u := BuilderUndo.new()
	var area := Rect2i(80, 120, 40, 40)
	var before := t.snapshot(area)
	var h0 := m.height_at(50, 70)
	u.push(func(): t.refresh(t.stroke("raise", Vector3(50, 0, 70), 8.0, 1.0)), func(): t.restore(before), "raise")
	var h1 := m.height_at(50, 70)
	u.undo()
	var h2 := m.height_at(50, 70)
	u.redo()
	check("undo and redo a raise stroke", h1 > h0 + 0.2 and absf(h2 - h0) < 1e-6 and absf(m.height_at(50, 70) - h1) < 1e-6,
		"%.3f %.3f %.3f" % [h0, h1, h2])

	var n := [0]
	var u2 := BuilderUndo.new()
	for i in 250:
		u2.push(func(): n[0] += 1, func(): n[0] -= 1, "step")
	var undone := 0
	while u2.undo():
		undone += 1
	check("undo limit is 200", undone == 200 and n[0] == 50, "undone %d n %d" % [undone, n[0]])

	# a 2 m bump across the line of a straight path
	for i in 8:
		t.stroke("raise", Vector3(50, 0, 60), 8.0, 1.0)
	var path := {"pts": [Vector2(50, 20), Vector2(50, 50), Vector2(50, 75), Vector2(50, 110)], "width": 3.0, "bank": true, "max_bank": 30.0}
	var bump := m.height_at(50, 60) - m.base_height(60)
	m.paths.append(path)
	t.rebuild(Rect2i(0, 0, m.nx, m.nz))
	t.refresh(Rect2i(0, 0, m.nx, m.nz))
	var worst := 0.0
	var z := 30.0
	while z < 100.0:
		worst = maxf(worst, absf(t.ground_at(50, z + 1.0) - t.ground_at(50, z)))
		z += 1.0
	check("path carves an even grade", bump > 1.9 and worst <= 0.12, "bump %.2f worst %.3f per m" % [bump, worst])
	check("path paints dirt", t.dirt_at(50.0, 40.0) and t.dirt_at(51.2, 80.0) and not t.dirt_at(60.0, 40.0))

	var curve := {"pts": [Vector2(10, 10), Vector2(30, 20), Vector2(40, 40)], "width": 3.0, "bank": true, "max_bank": 30.0}
	var near := BuilderPaths.nearest(curve, Vector3(31, 0, 21.5))
	var pts := BuilderPaths.sample(curve)
	var s_i := int(round(float(near["s"]) / 0.5))
	var tan := (pts[mini(s_i + 1, pts.size() - 1)] - pts[maxi(s_i - 1, 0)])
	tan.y = 0.0
	var dir: Vector3 = near["dir"]
	check("pieces snap to a path", dir.dot(tan.normalized()) > 0.99 and Vector2(near["pos"].x - 31, near["pos"].z - 21.5).length() < 2.0,
		"dot %.3f pos %s" % [dir.dot(tan.normalized()), near["pos"]])

	var with_path := t.ground.duplicate()
	u.push(func(): m.paths.erase(path); t.rebuild(Rect2i(0, 0, m.nx, m.nz)),
		func(): m.paths.append(path); t.rebuild(Rect2i(0, 0, m.nx, m.nz)), "delete path")
	var gone := absf(t.ground_at(50, 60) - m.height_at(50, 60)) < 1e-6
	u.undo()
	check("undo restores a carved path exactly", gone and t.ground == with_path)

	u.undo()     # the path is gone again; put it back for a drag across it
	m.paths.append(path)
	t.rebuild(Rect2i(0, 0, m.nx, m.nz))
	t.defer_carve = true
	var dr := Rect2i()
	for i in 10:
		dr = dr.merge(t.stroke("raise", Vector3(50 + i * 0.5, 0, 85), 10.0, 1.0)) if dr.size != Vector2i.ZERO else t.stroke("raise", Vector3(50, 0, 85), 10.0, 1.0)
	var during := t.ground_at(50, 85)
	t.defer_carve = false
	t.rebuild(dr)
	var fresh := BuilderTerrain.new()
	root.add_child(fresh)
	fresh.bind(m)
	check("a brush drag across a trail re-carves it on release", t.ground == fresh.ground,
		"during %.3f after %.3f" % [during, t.ground_at(50, 85)])
	fresh.queue_free()
	t.queue_free()


# ------------------------------------------------------------------ Task 4: dirt pieces
func ray_down(node: Node3D, x: float, z: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 100, z), Vector3(x, -100, z))
	var hit: Dictionary = node.get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"].y if hit else NAN


func ray_hit(node: Node3D, x: float, z: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 100, z), Vector3(x, -100, z))
	return node.get_world_3d().direct_space_state.intersect_ray(q)


func place(m: BuilderMap, type: String, params := {}, pos := Vector3.ZERO, yaw := 0.0) -> Node3D:
	var n := PieceFactory.build({"type": type, "pos": pos, "yaw": yaw, "params": params, "id": 1}, m)
	root.add_child(n)
	return n


func test_dirt_pieces() -> void:
	var m := BuilderMap.new_plot(100.0, 150.0, 0.0)
	var tk := place(m, "takeoff", {"height": 1.8, "angle": 40.0})
	await physics_frame
	await physics_frame
	var lip: Dictionary = tk.get_meta("lips")[0]
	var lp: Vector3 = lip["pos"]
	var top := ray_down(tk, lp.x, lp.z - 0.01)
	var back := ray_down(tk, lp.x, lp.z - 0.31)
	var ang := rad_to_deg(atan((top - back) / 0.3))
	check("takeoff lip height and angle", absf(top - 1.8) < 0.03 and absf(ang - 40.0) < 2.0, "top %.3f angle %.1f" % [top, ang])
	tk.queue_free()

	var dbl := place(m, "double", {"height": 1.6, "gap": 3.5, "land_height": 1.4})
	await physics_frame
	await physics_frame
	var dl: Vector3 = dbl.get_meta("lips")[0]["pos"]
	var kn: Vector3 = dbl.get_meta("landings")[0]["knuckle"]
	var mid := ray_down(dbl, 0.0, (dl.z + kn.z) * 0.5)
	var kh := ray_down(dbl, 0.0, kn.z + 0.1)
	# the gap is the bare ground: the piece itself has no surface there (a sheet
	# of piece lying on the ground flickers against the terrain)
	check("double has a gap and a landing", is_nan(mid) and absf(kh - 1.4) < 0.03 and absf(kn.y - 1.4) < 0.03,
		"lip %.2f gap %.2f knuckle %.2f/%.2f" % [dl.y, mid, kh, kn.y])
	dbl.queue_free()

	# a landing deck: a short jump lands on a table top behind the knuckle
	# (falling gently toward it), and the gap between lip and deck stays open
	var dd := place(m, "double", {"height": 2.0, "gap": 12.0, "land_height": 3.0, "deck": 4.0})
	await physics_frame
	await physics_frame
	var dlp: Vector3 = dd.get_meta("lips")[0]["pos"]
	var dkn: Vector3 = dd.get_meta("landings")[0]["knuckle"]
	var d_mid := ray_down(dd, 0.0, dkn.z - 2.0)
	var d_back := ray_down(dd, 0.0, dkn.z - 3.9)
	var d_open := ray_down(dd, 0.0, dlp.z + 2.0)
	check("landing deck reaches back from the knuckle", absf(d_mid - (3.0 + 2.0 * tan(deg_to_rad(4.0)))) < 0.05
		and d_back > d_mid and absf(d_back - (3.0 + 3.9 * tan(deg_to_rad(4.0)))) < 0.05 and is_nan(d_open),
		"deck %.2f / %.2f, open gap %.2f" % [d_mid, d_back, d_open])
	dd.queue_free()

	# a straight landing: one even slope from the knuckle roll-over down to a
	# short round-off at the ground, not a long curve
	var sl := place(m, "double", {"height": 2.0, "gap": 8.0, "land_height": 5.0, "land_angle": 40.0, "straight": 1.0})
	await physics_frame
	await physics_frame
	var skn: Vector3 = sl.get_meta("landings")[0]["knuckle"]
	var angs := []
	for u in [2.5, 4.0, 5.0]:
		var ya := ray_down(sl, 0.0, skn.z + u)
		var yb := ray_down(sl, 0.0, skn.z + u + 0.3)
		angs.append(rad_to_deg(atan((ya - yb) / 0.3)))
	var flat_end := ray_down(sl, 0.0, skn.z + 5.0 / tan(deg_to_rad(40.0)) + 3.0)
	check("straight landing is one even slope", angs.all(func(a): return absf(a - 40.0) < 1.5) and (is_nan(flat_end) or absf(flat_end) < 0.05),
		"slope at 2.5/4/5 m: %s, past the bottom %.2f" % [angs.map(func(a): return snappedf(a, 0.1)), flat_end])
	sl.queue_free()

	var hip := place(m, "hip", {"turn": 45.0}, Vector3(0, 0, 0), 0.3)
	var hd: Vector3 = hip.get_meta("landings")[0]["dir"]
	var want := Vector3(sin(0.3 + deg_to_rad(45.0)), 0, cos(0.3 + deg_to_rad(45.0)))
	check("hip landing is turned", rad_to_deg(Vector3(hd.x, 0, hd.z).normalized().angle_to(want)) < 1.0, "dir %s" % hd)
	hip.queue_free()

	var berm := place(m, "berm", {"radius": 6.0, "turn": 90.0, "bank": 45.0})
	await physics_frame
	await physics_frame
	# mid-turn: centre at (+6, 0, 0); riding line at radius 6 through the start
	var a := deg_to_rad(45.0)
	var c := Vector3(6, 0, 0)
	var radial := Vector3(-cos(a), 0, sin(a))
	var p0 := c + radial * 5.8
	var p1 := c + radial * 6.2
	var b0 := ray_down(berm, p0.x, p0.z)
	var b1 := ray_down(berm, p1.x, p1.z)
	var bank := rad_to_deg(atan((b1 - b0) / 0.4))
	check("berm banks to its angle", absf(bank - 45.0) < 3.0, "bank %.1f" % bank)
	berm.queue_free()

	var all_ok := true
	var bad := ""
	var lips_ok := true
	var lip_info := ""
	for type in PieceCatalog.TYPES:
		if PieceCatalog.TYPES[type]["group"] != "dirt":
			continue
		var n := place(m, type, {}, Vector3(0, 0, 0))
		await physics_frame
		await physics_frame
		var has_mesh := false
		var has_col := false
		for ch in n.find_children("*", "MeshInstance3D", true, false):
			has_mesh = has_mesh or (ch as MeshInstance3D).mesh != null
		for ch in n.find_children("*", "CollisionShape3D", true, false):
			has_col = has_col or (ch as CollisionShape3D).shape != null
		if not (has_mesh and has_col):
			all_ok = false
			bad += type + " "
		for l in n.get_meta("lips", []):
			var q: Vector3 = l["pos"]
			var d: Vector3 = l["dir"]
			var flat := Vector3(d.x, 0, d.z).normalized()
			var y := ray_down(n, q.x - flat.x * 0.02, q.z - flat.z * 0.02)
			if absf(y - q.y) > 0.05:
				lips_ok = false
				lip_info += "%s %.2f/%.2f " % [type, y, q.y]
		n.free()
	check("every dirt type builds with defaults", all_ok, bad)
	check("lips metadata matches the mesh", lips_ok, lip_info)


# ------------------------------------------------------------------ Task 5: wood, start, scenery
func frames(n: int) -> void:
	for i in n:
		await physics_frame


func test_wood_pieces() -> void:
	var m := BuilderMap.new_plot(100.0, 150.0, 0.0)
	var sk := place(m, "skinny", {"width": 0.3, "height": 0.5}, Vector3(10, 0, 10))
	await frames(2)
	var mid: Vector3 = sk.get_meta("surface_mid")
	var on := ray_down(sk, mid.x + 0.1, mid.z)
	var off := ray_down(sk, mid.x + 0.2, mid.z)
	check("skinny surface is solid and narrow", absf(on - 0.5) < 0.03 and not (off > 0.1), "on %.3f off %.3f" % [on, off])
	sk.queue_free()

	var wr := place(m, "wallride", {"angle": 70.0}, Vector3(20, 0, 10))
	await frames(2)
	var wm: Vector3 = wr.get_meta("surface_mid")
	var hit := ray_hit(wr, wm.x, wm.z)
	var wang := rad_to_deg(Vector3(hit.get("normal", Vector3.UP)).angle_to(Vector3.UP)) if hit else -1.0
	check("wallride is steep and rideable", absf(wang - 70.0) < 1.5, "normal angle %.1f" % wang)
	wr.queue_free()

	var ss := place(m, "seesaw", {}, Vector3(30, 0, 10))
	await frames(30)
	var plank: RigidBody3D = ss.find_children("*", "RigidBody3D", true, false)[0]
	var a0 := plank.global_rotation.x
	var hi_end: Vector3 = ss.get_meta("high_end")
	var box := RigidBody3D.new()
	box.mass = 90.0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.4, 0.4, 0.4)
	cs.shape = bs
	box.add_child(cs)
	root.add_child(box)
	box.global_position = hi_end + Vector3(0, 0.6, 0)
	var turned := 0.0
	for i in 120:
		await physics_frame
		turned = maxf(turned, rad_to_deg(absf(plank.global_rotation.x - a0)))
	check("seesaw tips under a weight", turned > 5.0, "turned %.1f deg" % turned)
	box.queue_free()
	ss.queue_free()

	var tw := place(m, "tower", {"height": 5.0}, Vector3(40, 0, 10))
	await frames(2)
	var sh: Vector3 = tw.get_meta("spawn_hint")
	var deck := ray_down(tw, sh.x, sh.z)
	check("tower deck is at its height", absf(deck - 5.0) < 0.03, "deck %.3f" % deck)
	tw.queue_free()

	var bad := ""
	for type in PieceCatalog.TYPES:
		var n := place(m, type, {}, Vector3(50, 0, 50))
		var meshes := n.find_children("*", "MeshInstance3D", true, false).filter(func(x): return x.mesh != null)
		var cols := n.find_children("*", "CollisionShape3D", true, false).filter(func(x): return x.shape != null)
		var g: String = PieceCatalog.TYPES[type]["group"]
		var needs_col: bool = (g != "scenery" and type != "gate") or type in ["tree", "rock", "log"]
		if meshes.is_empty() or (needs_col and cols.is_empty()):
			bad += type + " "
		n.free()
	check("every type in the catalog builds", bad == "" and PieceCatalog.TYPES.size() >= 31, bad + " (%d types)" % PieceCatalog.TYPES.size())


# ------------------------------------------------------------------ Task 6: storage
func test_storage() -> void:
	BuilderStorage.root_dir = "user://maps_test"
	for e in BuilderStorage.list():
		BuilderStorage.delete(e["path"])
	var m := BuilderMap.new_plot(120.0, 160.0, 0.06)
	m.name = "My Line!"
	m.pieces.append({"type": "double", "pos": Vector3(10, 0, 30), "yaw": 0.1, "params": {"gap": 4.0}, "id": m.next_id()})
	m.heights[m.index(3, 4)] = 7.25
	var path := BuilderStorage.save(m)
	var listed := BuilderStorage.list()
	check("save then list shows the map", listed.size() == 1 and listed[0]["name"] == "My Line!" and listed[0]["path"] == path
		and listed[0]["size"] == Vector2(120, 160), str(listed))
	var back := BuilderStorage.load(path)
	check("load returns an identical map", back != null and back.heights == m.heights and back.pieces.size() == 1
		and back.pieces[0]["params"]["gap"] == 4.0 and absf(back.slope - 0.06) < 1e-6)
	var m2 := BuilderMap.new_plot(100.0, 150.0, 0.04)
	m2.name = "My Line!"
	var path2 := BuilderStorage.save(m2)
	var again := BuilderStorage.save(m)
	check("two maps with the same name get distinct files", path2 != path and again == path and BuilderStorage.list().size() == 2,
		"%s %s %s" % [path, path2, again])
	BuilderStorage.delete(path)
	check("delete removes it", BuilderStorage.list().size() == 1 and not FileAccess.file_exists(path))
	BuilderStorage.delete(path2)


# ------------------------------------------------------------------ berms shaped like real ones
## Highest surface on a line across the berm (from the turn centre outwards).
func across_top(n: Node3D, c: Vector3, out: Vector3, r0: float, r1: float) -> float:
	var best := -INF
	var r := r0
	while r <= r1:
		var p := c + out * r
		var y := ray_down(n, p.x, p.z)
		if not is_nan(y):
			best = maxf(best, y)
		r += 0.1
	return best


## Slope (degrees) of the surface across the berm at distance r from the centre.
func face_slope(n: Node3D, c: Vector3, out: Vector3, r: float) -> float:
	var p0 := c + out * (r - 0.1)
	var p1 := c + out * (r + 0.1)
	return rad_to_deg(atan((ray_down(n, p1.x, p1.z) - ray_down(n, p0.x, p0.z)) / 0.2))


func test_real_berms() -> void:
	var m := BuilderMap.new_plot(100.0, 150.0, 0.0)
	for type in ["berm", "wood_berm"]:
		var n := place(m, type, {"radius": 12.0, "turn": 90.0, "bank": 50.0, "height": 2.2}, Vector3(40, 0, 40))
		await frames(2)
		var c := Vector3(40 + 12.0, 0, 40)        # turn centre (turning towards +x)
		var tops := []
		for frac in [0.2, 0.5, 0.8]:
			var a := deg_to_rad(90.0 * frac)
			var out := Vector3(-cos(a), 0, sin(a))
			tops.append(across_top(n, c, out, 9.0, 17.0))
		check("%s: wall stays full height round the turn" % type, tops.all(func(t): return t > 2.2 * 0.9),
			"tops %s" % str(tops.map(func(t): return snappedf(t, 0.01))))
		# 2.5 m before the turn starts, along the approach: the wall is already growing
		var pre := across_top(n, Vector3(40, 0, 40 - 2.5), Vector3(-1, 0, 0), -1.0, 6.0)
		check("%s: wall grows in before the turn" % type, pre > 0.3, "%.2f m" % pre)
		# concave face: shallow low down, steeper higher up
		var a5 := deg_to_rad(47.0)          # between two of the mesh sections
		var o5 := Vector3(-cos(a5), 0, sin(a5))
		var low := face_slope(n, c, o5, 12.0)
		var high := face_slope(n, c, o5, 12.4)       # near the top of the face
		check("%s: face is concave (steeper higher up), %d° at the riding line" % [type, 50], high > low + 8.0 and absf(low - 50.0) < 4.0,
			"%.0f° at the line, %.0f° higher" % [low, high])
		n.free()
	var w := place(m, "wood_berm", {"radius": 12.0, "turn": 90.0, "height": 2.2}, Vector3(40, 0, 40))
	await frames(2)
	var frame := w.find_child("Frame", true, false)
	# behind the lip there's no solid mound: a ray just outside the wall reaches the ground
	var a := deg_to_rad(45.0)
	var outer := Vector3(52, 0, 40) + Vector3(-cos(a), 0, sin(a)) * 17.5
	var behind := ray_hit(w, outer.x, outer.z)
	check("wooden berm is a plank deck on an open timber frame", frame != null and frame.get_child_count() == 0 and (behind.is_empty() or Vector3(behind["position"]).y < 0.2),
		"frame %s, behind %s" % [frame != null, behind.get("position", "nothing")])
	w.free()
