extends SceneTree
## Screenshots of the dirt jump park: xvfb-run ... -s tests/dj_shots.gd -- OUTDIR
var out := "user://"
var pts: Array = []
var lips: Array = []
var idx := 0
var m: TrailMap
func _initialize():
	out = OS.get_cmdline_user_args()[0]
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func snap(n):
	await process_frame
	await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
func _p(i: int) -> Vector3:
	var a: Array = pts[clampi(i, 0, pts.size() - 1)]
	return m.to_global(Vector3(float(a[0]), float(a[1]), float(a[2])))
func pilot(b: Bike, _t: float) -> Dictionary:
	var pos := b.global_position
	var best := idx
	var bd := 1e9
	for k in range(maxi(idx - 5, 0), mini(idx + 40, pts.size())):
		var d := Vector2(pos.x - _p(k).x, pos.z - _p(k).z).length()
		if d < bd:
			bd = d
			best = k
	idx = best
	var v := b.linear_velocity.length()
	var tgt := _p(idx + int(3.5 + 0.55 * v))
	var lt := b.global_transform.basis.inverse() * (tgt - pos)
	var ground := b.rear.contact or b.front.contact
	var c := {"steer": clampf(atan2(-lt.x, -lt.z) * 2.6, -1.0, 1.0) if ground else 0.0}
	var vt := float(pts[idx][3])
	if v < vt - 0.4:
		c["pedal"] = 1.0
	var hop := false
	for l in lips:
		var dl := float(l["lip"]) - float(idx)
		if dl > 0.4 and dl < 6.0:
			hop = true
	c["hop"] = hop
	return c
func _run(main):
	await process_frame
	var bike: Bike = main.bike
	var cam = main.cam
	m = main.get_dj()
	bike.reset_bike(m.line_start_xform("pro"))
	bike.autopilot = func(_b, _t): return {"brake": 1.0}
	for i in 60: await process_frame
	await snap("d1_start")
	cam.mode = 2
	cam.yaw = 2.5
	cam.pitch = -0.55
	cam.dist = 55.0
	for i in 60: await process_frame
	await snap("d2_overview")
	# ride the pro line and catch it in the air
	cam.mode = 0
	var r: Dictionary = m.route("pro")
	pts = r["pts"]
	lips = r["lips"]
	idx = 0
	bike.reset_bike(m.route_xform("pro"))
	await physics_frame
	bike.autopilot = pilot
	var shots := 0
	var was_air := false
	var t0 := 0
	for i in 20000:
		await process_frame
		var air := not (bike.rear.contact or bike.front.contact)
		if air and not was_air:
			t0 = i
		if air and bike.air_time > 0.5 and bike.air_time < 0.6 and i - t0 > 2 and shots < 4:
			t0 = i + 100000
			shots += 1
			cam.mode = 1 if shots % 2 == 0 else 0
			await snap("d3_air%d" % shots)
		was_air = air
		if shots >= 4:
			break
	cam.mode = 2
	cam.yaw = 1.57
	cam.pitch = -0.12
	cam.dist = 18.0
	bike.autopilot = func(_b, _t): return {"brake": 1.0}
	bike.reset_bike(m.global_transform * Transform3D(Basis(), Vector3(10, 0.5, 32)))
	for i in 60: await process_frame
	await snap("d4_side")
	quit()
