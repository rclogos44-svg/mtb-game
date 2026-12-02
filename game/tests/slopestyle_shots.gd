extends SceneTree
## Screenshots of the Slopestyle with the ghost's lines: xvfb-run ... -s tests/slopestyle_shots.gd -- OUTDIR
var out := "user://"
func _initialize():
	out = OS.get_cmdline_user_args()[0]
	BuilderStorage.root_dir = "user://maps_shots"
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func snap(n):
	for i in 4: await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
func _run(main):
	for i in 3: await physics_frame
	main.open_slopestyle()
	var b: Builder = main.get_builder()
	b.set_mode("build")
	var f := 0
	while (b.ghost.running or b.ghost.restarts == 0 or b.ghost._restart_in >= 0.0) and f < 20000:
		await process_frame
		f += 1
	b.ui.visible = false
	print("ghost ", b.ghost.status, " lips ", b.ghost.lip_speeds.map(func(l): return roundi(l["kmh"])), " td ", b.ghost.touchdowns.map(func(t): return "%s@%d %s" % [t["kind"], roundi(t["lip_speed"]), Vector3(t["pos"]).snapped(Vector3.ONE * 0.1)]))
	if OS.get_environment("ONLY_GHOST") != "": quit(); return
	var feats := b.map.pieces.filter(func(p): return p["type"] in ["tower", "double", "drop_deck", "berm", "wood_berm"])
	var k := 0
	for p in feats:
		var at: Vector3 = Vector3(p["pos"])
		at.y = b.terrain.ground_at(at.x, at.z)
		var yaw := float(p["yaw"])
		var fw := Vector3(sin(yaw), 0, cos(yaw))
		var side := Vector3(cos(yaw), 0, -sin(yaw))
		var tgt := at + fw * 12.0
		if OS.get_environment("TOP") != "":
			if not p["type"].ends_with("berm"):
				continue
			b.fly.look_from(b.to_global(tgt + Vector3(0, 45, -0.01)), b.to_global(tgt))
		else:
			b.fly.look_from(b.to_global(tgt - side * 26.0 - fw * 6.0 + Vector3(0, 9, 0)), b.to_global(tgt + Vector3(0, 1, 0)))
		await snap("ss_%02d_%s" % [k, p["type"]])
		k += 1
	b.fly.look_from(b.to_global(Vector3(10, 30, 0)), b.to_global(Vector3(110, -30, 170)))
	await snap("ss_overview")
	quit()
