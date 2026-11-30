extends SceneTree
## Wheelie turn wobble and 360-backflip over-rotation checks.
##   godot --headless --path game --fixed-fps 120 -s tests/tricks_test.gd
var phase := ""
var trick_len := 1.2
var trick_steer := 1.0
var t0 := 0.0
func pilot(_b, t):
	match phase:
		"wheelie", "wturn":
			var pw := rad_to_deg(asin(clampf((-_b.global_transform.basis.z).y, -1.0, 1.0)))
			return {"pedal": 1.0 if _b.linear_velocity.length() < 4.5 else 0.4, "tilt": 1.0 if pw < 28.0 else 0.0,
				"brake": 0.7 if pw > 36.0 else 0.0, "steer": 1.0 if phase == "wturn" else 0.0}
		"trick":
			return {"tilt": 1.0, "steer": trick_steer} if t - t0 < trick_len else {}
	return {}
func _initialize():
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func _run(main):
	await physics_frame
	var bike: Bike = main.bike
	bike.autopilot = pilot
	bike.reset_bike(Transform3D(Basis(), Vector3(60, 0.05, 80)))
	for i in 120: await physics_frame
	phase = "wheelie"
	t0 = bike.sim_time
	for i in 360: await physics_frame
	phase = "wturn"
	var flips := 0
	var last := 0.0
	var worst := 0.0
	var up_ticks := 0
	var yaw0: float = bike.global_rotation.y
	for i in 240:
		await physics_frame
		var fwd := -bike.global_transform.basis.z
		var rr := bike.angular_velocity.dot(fwd)
		worst = maxf(worst, absf(rr))
		if absf(rr) > 0.25 and signf(rr) != signf(last) and last != 0.0:
			flips += 1
		if absf(rr) > 0.25:
			last = rr
		if not bike.front.contact and bike.rear.contact:
			up_ticks += 1
	var fails := 0
	if flips > 1 or worst > 0.5 or up_ticks < 200:
		fails += 1
	print("WHEELIE TURN: roll-rate reversals %d, worst roll rate %.2f rad/s, turned %.0f deg, front up %d%%, bailed %s" % [flips, worst, rad_to_deg(absf(wrapf(bike.global_rotation.y - yaw0, -PI, PI))), up_ticks * 100 / 240, bike.bailed])
	for combo in [[1.2, 1.0], [1.5, 1.0], [0.9, 1.0], [1.4, 0.0], [0.8, 0.0], [1.7, 0.0]]:
		trick_len = combo[0]
		trick_steer = combo[1]
		phase = ""
		bike.reset_bike(Transform3D(Basis(), Vector3(-80, 2.0, 150)))
		await physics_frame
		await physics_frame
		bike.linear_velocity = Vector3(0, 8.5, -10.0)
		phase = "trick"
		t0 = bike.sim_time
		var minup := 1.0
		var crossings := 0
		var was_down := false
		for i in 600:
			await physics_frame
			var uy := bike.global_transform.basis.y.y
			if uy < -0.3 and not was_down:
				crossings += 1
			was_down = uy < -0.3
			if bike.rear.contact or bike.front.contact:
				break
		var td_up := bike.global_transform.basis.y.y
		for i in 120: await physics_frame
		if combo[0] < 1.6 and (crossings > 1 or (combo[1] == 0.0 and crossings != 1) or td_up < 0.6):
			fails += 1
		print("TRICK hold %.1f s %s: went upside down %d time(s), touchdown up.y %.2f, bailed %s" % [combo[0], "360 backflip" if combo[1] > 0 else "backflip", crossings, td_up, bike.bailed])
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)
