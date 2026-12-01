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
