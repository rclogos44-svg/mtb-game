extends SceneTree
## Builder mode inside the game: keys, modes, markers, pieces, saving.
##   godot --headless --path game --fixed-fps 120 -s tests/builder_mode_test.gd

var fails := 0
var main: Main


func check(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + detail)
	if not ok:
		fails += 1


func key(k: Key, shift := false, ctrl := false) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = k
		e.physical_keycode = k
		e.pressed = down
		e.shift_pressed = shift
		e.ctrl_pressed = ctrl
		Input.parse_input_event(e)
		await process_frame
		await process_frame


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	BuilderStorage.root_dir = "user://maps_modetest"
	for e in BuilderStorage.list():
		BuilderStorage.delete(e["path"])
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await frames(3)
	await run_tests()
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)


func run_tests() -> void:
	await key(KEY_B)
	var b: Builder = main.get_builder()
	check("B opens the builder", b.is_open and b.mode == "build" and main.bike.freeze and not main.bike.visible)

	await key(KEY_TAB)
	var ride := b.mode == "ride" and not main.bike.freeze
	await key(KEY_TAB)
	check("tab switches to ride and back", ride and b.mode == "build")

	var gy := b.terrain.ground_at(50, 20)
	b.place_marker(1, Vector3(50, gy, 20), 0.0)
	b.ghost.request_restart()
	var waited := 0
	while not b.ghost.running and waited < 200:
		await process_frame
		waited += 1
	var was_fast := Engine.time_scale > 1.0
	await key(KEY_TAB)
	check("ride mode restores time scale and bike", was_fast and Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 120
		and main.bike.visible and main.bike.collision_layer == 1 and not b.ghost.running,
		"fast %s ts %.1f layer %d" % [was_fast, Engine.time_scale, main.bike.collision_layer])

	var gy2 := b.terrain.ground_at(30, 60)
	b.place_marker(2, Vector3(30, gy2, 60), 0.5)
	await key(KEY_2)
	await frames(2)
	var want: Vector3 = b.to_global(Vector3(30, gy2 + 0.05, 60))
	var d := main.bike.global_position.distance_to(want)
	check("number keys teleport to markers", d < 0.1, "off by %.3f m" % d)

	main.bike.reset_bike(Transform3D(Basis(), b.to_global(Vector3(70, b.terrain.ground_at(70, 100) + 0.05, 100))))
	await frames(10)
	await key(KEY_R)
	await frames(2)
	d = main.bike.global_position.distance_to(want)
	check("R goes back to the last marker", d < 0.1, "off by %.3f m" % d)

	await key(KEY_TAB)
	var id := b.add_piece("takeoff", Vector3(50, 0, 40), 0.0)
	var lip0: float = (b.nodes[id].transform.affine_inverse() * Vector3(b.nodes[id].get_meta("lips")[0]["pos"])).y
	b.set_piece_param(id, "height", 2.2)
	var lip1: float = (b.nodes[id].transform.affine_inverse() * Vector3(b.nodes[id].get_meta("lips")[0]["pos"])).y
	b.undo.undo()
	var lip2: float = (b.nodes[id].transform.affine_inverse() * Vector3(b.nodes[id].get_meta("lips")[0]["pos"])).y
	var p: Dictionary = b.piece(id)
	check("add, change and undo a piece", absf((lip1 - lip0) - 0.7) < 0.05 and absf(lip2 - lip0) < 1e-4 and absf(float(p["params"].get("height", 1.5)) - 1.5) < 1e-6,
		"lips %.2f %.2f %.2f" % [lip0, lip1, lip2])
	b.remove_piece(id)
	var gone := not b.nodes.has(id)
	b.undo.undo()
	check("remove and undo brings the piece back", gone and b.nodes.has(id) and b.piece(id).get("type", "") == "takeoff")

	b.map.name = "Mode Test"
	await key(KEY_ESCAPE)
	var saved := BuilderStorage.list().any(func(e): return e["name"] == "Mode Test")
	check("esc closes and autosaves", not b.is_open and saved and main.bike.visible and not main.bike.freeze)
