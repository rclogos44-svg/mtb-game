extends SceneTree
## Screenshots of the builder: xvfb-run ... -s tests/builder_shots.gd -- OUTDIR
var out := "user://"
func _initialize():
	out = OS.get_cmdline_user_args()[0]
	BuilderStorage.root_dir = "user://maps_shots"
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func snap(n):
	for i in 3: await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
func _run(main):
	for i in 3: await physics_frame
	var m := BuilderMap.new_plot(100.0, 150.0, 0.04)
	main.open_builder(m)
	var b: Builder = main.get_builder()
	b.map.paths.append({"pts": [Vector2(50, 6), Vector2(50, 60), Vector2(56, 100), Vector2(70, 140)], "width": 3.0, "bank": true, "max_bank": 30.0})
	b._set_paths(b.map.paths)
	for t in [["double", 50, 25, {}], ["drop_deck", 50.5, 50, {}], ["rollers", 53, 80, {}]]:
		var sn := b.path_snap(Vector3(t[1], 0, t[2]))
		b.add_piece(t[0], sn["pos"], atan2(sn["dir"].x, sn["dir"].z), t[3])
	b.add_piece("skinny", Vector3(30, 0, 40), 0.0)
	b.add_piece("wallride", Vector3(20, 0, 40), 0.0)
	b.add_piece("a_frame", Vector3(34, 0, 60), 0.0)
	b.add_piece("ladder_bridge", Vector3(40, 0, 70), 0.0)
	b.add_piece("tower", Vector3(75, 0, 20), 0.5)
	b.add_piece("berm", Vector3(80, 0, 60), 0.0)
	b.add_piece("hip", Vector3(15, 0, 80), 0.0)
	b.add_piece("seesaw", Vector3(25, 0, 95), 0.0)
	for k in 12:
		b.add_piece(["tree", "rock", "bush"][k % 3], Vector3(5 + k * 8, 0, 120 + (k % 3) * 6), k, {"variant": k % 3})
	b.add_piece("start_hut", Vector3(50, 0, 2), PI)
	b.place_marker(1, Vector3(50, b.terrain.ground_at(50, 7), 7), 0.0)
	b.active_marker = 1
	b._draw_markers()
	b.ghost.request_restart()
	var f := 0
	while (b.ghost.running or b.ghost.restarts == 0 or b.ghost._restart_in >= 0.0) and f < 3000:
		await process_frame
		f += 1
	print("ghost ", b.ghost.status, " ", b.ghost.touchdowns.map(func(t): return t["kind"]))
	b.fly.look_from(b.to_global(Vector3(85, 22, 0)), b.to_global(Vector3(45, -2, 45)))
	b.ui._set_tool("piece")
	b.select(b.map.pieces[0]["id"])
	await snap("builder_overview")
	b.ui.show_maps()
	await snap("builder_maps")
	b.ui.maps_panel.visible = false
	b.fly.look_from(b.to_global(Vector3(60, 6, 18)), b.to_global(Vector3(50, -1.5, 32)))
	await snap("builder_double")
	b.fly.look_from(b.to_global(Vector3(38, 6, 30)), b.to_global(Vector3(28, -2, 48)))
	await snap("builder_wood")
	quit()
