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
	await run_ui_tests()
	await run_slopestyle_tests()
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)


func run_tests() -> void:
	await key(KEY_B)
	var b: Builder = main.get_builder()
	check("B opens the builder", b.is_open and b.mode == "build" and main.bike.freeze and not main.bike.visible and b.ui.maps_panel.visible)
	await key(KEY_ESCAPE)
	check("esc first closes the map list", b.is_open and not b.ui.maps_panel.visible)

	await key(KEY_TAB)
	var ride: bool = b.mode == "ride" and not main.bike.freeze and not b.ghost.visible and not b.get_node("Markers").visible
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


# ------------------------------------------------------------------ Task 9: panels and autosave
func run_ui_tests() -> void:
	main.open_builder(BuilderMap.new_plot(100.0, 150.0, 0.04))
	var b: Builder = main.get_builder()
	var ui: BuilderUI = b.ui
	await frames(2)
	var missing := []
	for t in PieceCatalog.TYPES:
		if not ui.palette_buttons.has(t):
			missing.append(t)
	check("palette lists every catalog type", missing.is_empty() and ui.palette_buttons.size() == PieceCatalog.TYPES.size(), str(missing))

	var id := b.add_piece("takeoff", Vector3(50, 0, 40), 0.0)
	b.select(id)
	await frames(2)
	var sl: HSlider = ui.inspector_sliders.get("height")
	var ok := sl != null
	var lip := 0.0
	if ok:
		sl.value = 2.0
		await frames(1)
		var n: Node3D = b.nodes[id]
		lip = (n.transform.affine_inverse() * Vector3(n.get_meta("lips")[0]["pos"])).y
	check("inspector slider changes the piece", ok and absf(lip - 2.0) < 1e-3 and float(b.piece(id)["params"]["height"]) == 2.0, "lip %.3f" % lip)
	b.undo.undo()
	await frames(1)
	check("undo shows the old value in the inspector", ok and absf(ui.inspector_sliders["height"].value - 1.5) < 1e-6, "slider %.2f" % ui.inspector_sliders["height"].value)

	ui.show_maps()
	ui.new_size_x.value = 160
	ui.new_size_z.value = 240
	ui.new_slope.value = 8
	ui.new_name.text = "Big One"
	ui.create_button.pressed.emit()
	await frames(2)
	check("new map dialog makes the chosen size", b.map.nx == 321 and b.map.nz == 481 and absf(b.map.slope - 0.08) < 1e-6 and b.map.name == "Big One"
		and not ui.maps_panel.visible, "%d x %d slope %.2f" % [b.map.nx, b.map.nz, b.map.slope])

	for e in BuilderStorage.list():
		BuilderStorage.delete(e["path"])
	b.map.file = ""
	b.map.name = "Autosaved"
	var t0 := Time.get_ticks_msec()
	for i in 31 * 120:
		await process_frame
	var saved := BuilderStorage.list().any(func(e): return e["name"] == "Autosaved")
	check("autosave after 30 s", saved, "%.1f s real" % ((Time.get_ticks_msec() - t0) / 1000.0))

	b.place_marker(1, Vector3(50, b.terrain.ground_at(50, 20), 20), 0.0)
	var jid := b.add_piece("takeoff", Vector3(50, 0, 60), 0.0)
	b.select(jid)
	await frames(2)
	ui.lip_speed.value = 30.0
	ui.lip_test.button_pressed = true
	var w := 0
	while (b.ghost.restarts == 0 or b.ghost._restart_in >= 0.0 or b.ghost.running) and w < 4000:
		await process_frame
		w += 1
	var lsp: Array = b.ghost.lip_speeds
	check("lip speed launches the ghost at that jump", lsp.size() >= 1 and absf(float(lsp[0]["kmh"]) - 30.0) < 4.0,
		str(lsp.map(func(x): return snappedf(x["kmh"], 0.1))))
	ui.lip_test.button_pressed = false
	b.close()


# ------------------------------------------------------------------ the Slopestyle level
func run_slopestyle_tests() -> void:
	var before := BuilderStorage.list().size()
	await key(KEY_8)
	await frames(3)
	var b: Builder = main.get_builder()
	var top: Vector3 = b.to_global(Vector3(b.marker(1)["pos"]))
	var d := main.bike.global_position.distance_to(top + Vector3(0, 0.05, 0))
	check("8 opens the slopestyle to ride from the tower", b.is_open and b.as_level and b.mode == "ride" and b.map.name == "Slopestyle"
		and d < 0.3 and b.map.pieces.size() > 20, "off by %.2f m, %d pieces" % [d, b.map.pieces.size()])
	main.bike.reset_bike(Transform3D(Basis(), b.to_global(Vector3(60, 0, 200))))
	await frames(5)
	await key(KEY_8)
	await frames(3)
	d = main.bike.global_position.distance_to(top + Vector3(0, 0.05, 0))
	check("8 again goes back to the top", d < 0.3, "off by %.2f m" % d)
	await key(KEY_4)
	await frames(3)
	check("an area key leaves the slopestyle without saving it", not b.is_open and BuilderStorage.list().size() == before
		and main.bike.global_position.distance_to(main.get_alpine().start_xform().origin) < 1.0)
