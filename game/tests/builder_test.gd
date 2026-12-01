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
