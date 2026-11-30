extends SceneTree
## Screenshots around Alpine Ridge: xvfb-run ... -s tests/alpine_shots.gd -- OUTDIR
var out := "user://"
func _initialize():
	out = OS.get_cmdline_user_args()[0]
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func snap(n):
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
func at(m: TrailMap, route: String, s: float) -> Transform3D:
	var r: Dictionary = m.route(route)
	var i := clampi(int(s), 0, r["pts"].size() - 4)
	var p: Array = r["pts"][i]
	var q: Array = r["pts"][i + 3]
	var dir := Vector3(float(q[0]) - float(p[0]), 0, float(q[2]) - float(p[2])).normalized()
	return m.global_transform * Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), Vector3(float(p[0]), float(p[1]) + 0.1, float(p[2])))
func _run(main):
	await process_frame
	var bike: Bike = main.bike
	var cam = main.cam
	var m: TrailMap = main.get_alpine()
	bike.autopilot = func(_b, _t): return {"brake": 1.0}
	if OS.get_cmdline_user_args().has("start"):
		var shots0 := [["a1_start", "ridgeback", 0.0], ["a8_finish", "ridgeback", 990.0]]
		for sh in shots0:
			bike.reset_bike(at(m, sh[1], sh[2]))
			for i in 50: await process_frame
			await snap(sh[0])
		cam.mode = 2
		cam.yaw = 1.2
		cam.pitch = -0.3
		cam.dist = 25.0
		bike.reset_bike(m.start_xform())
		for i in 60: await process_frame
		await snap("b0_start_side")
		quit()
		return
	var shots := [["a1_start", "ridgeback", 0.0], ["a2_ridge", "ridgeback", 180.0], ["a3_ridge_gap", "ridgeback", 205.0],
		["a4_meadows", "meadows", 330.0], ["a5_bridge", "meadows", 600.0], ["a6_scree", "scree", 280.0],
		["a7_scree_rocks", "scree", 60.0], ["a8_finish", "ridgeback", 990.0], ["a9_forest", "meadows", 840.0]]
	for sh in shots:
		bike.reset_bike(at(m, sh[1], sh[2]))
		for i in 50: await process_frame
		await snap(sh[0])
	cam.mode = 2
	cam.yaw = 1.2
	cam.pitch = -0.3
	cam.dist = 25.0
	bike.reset_bike(m.start_xform())
	for i in 60: await process_frame
	await snap("b0_start_side")
	cam.yaw = 0.6
	cam.pitch = -0.45
	cam.dist = 160.0
	bike.reset_bike(at(m, "ridgeback", 330.0))
	for i in 60: await process_frame
	await snap("b1_overview")
	cam.yaw = 2.6
	cam.pitch = -0.2
	cam.dist = 40.0
	bike.reset_bike(at(m, "ridgeback", 205.0))
	for i in 60: await process_frame
	await snap("b2_gap_side")
	quit()
