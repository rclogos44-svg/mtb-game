extends SceneTree
## Berm pictures for checking the shape against real ones:
##   xvfb-run ... -s tests/berm_shots.gd -- OUTDIR
var out := ""
func _initialize():
	out = OS.get_cmdline_user_args()[0]
	_run.call_deferred()
func snap(n):
	for i in 4: await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
func _run():
	var main: Main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await physics_frame
	var m := BuilderMap.new_plot(120.0, 140.0, 0.08)
	var R := 12.0
	for spec in [["berm", Vector2(35, 40), 90.0], ["wood_berm", Vector2(85, 40), -90.0]]:
		var st: Vector2 = spec[1]
		var pts: Array = [st - Vector2(0, 25), st]
		var a1 := deg_to_rad(absf(spec[2]))
		var sg := signf(spec[2])
		for k in range(1, 10):
			var a := a1 * k / 9.0
			pts.append(st + Vector2(sg * R * (1.0 - cos(a)), R * sin(a)))
		pts.append(pts[-1] + Vector2(sg * sin(a1), cos(a1)) * 20.0)
		m.paths.append({"pts": pts, "width": 4.0, "bank": false, "max_bank": 0.0})
		m.pieces.append({"type": spec[0], "pos": Vector3(st.x, 0, st.y), "yaw": 0.0, "params": {"radius": R, "turn": spec[2]}, "id": m.next_id()})
	main.open_builder(m)
	var b: Builder = main.get_builder()
	b.ui.visible = false
	b.ui.maps_panel.visible = false
	for spec in [["dirt", Vector2(35, 40), 1.0], ["wood", Vector2(85, 40), -1.0]]:
		var st: Vector2 = spec[1]
		var s: float = spec[2]
		var y := b.terrain.ground_at(st.x, st.y)
		var c := Vector3(st.x + s * R * 0.4, y, st.y + R * 0.6)
		b.fly.look_from(b.to_global(Vector3(st.x, y + 1.6, st.y - 12.0)), b.to_global(c + Vector3(0, 1, 0)))
		await snap("%s_approach" % spec[0])
		b.fly.look_from(b.to_global(c + Vector3(s * 18.0, 3.0, -6.0)), b.to_global(c + Vector3(0, 0.5, 0)))
		await snap("%s_side" % spec[0])
		b.fly.look_from(b.to_global(c + Vector3(-s * 6.0, 6.0, -10.0)), b.to_global(c + Vector3(s * 4.0, 0.5, 2.0)))
		await snap("%s_three_quarter" % spec[0])
		b.fly.look_from(b.to_global(c + Vector3(-s * 16.0, 4.0, 10.0)), b.to_global(c + Vector3(-s * 3.0, 0.8, 0)))
		await snap("%s_behind" % spec[0])
	quit()
