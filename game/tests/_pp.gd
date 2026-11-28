extends SceneTree
## Ride the big line holding W and popping every lip; report lip speed and
## where each jump touches down relative to its landing.
var bl: BigLine
func pilot(_b, t):
	var off: float = _b.global_position.x - BigLine.ORIGIN.x
	var yaw_err: float = (-_b.global_transform.basis.z).x
	var u: float = BigLine.ORIGIN.y - _b.global_position.z
	var hop := false
	for j in bl.jumps:
		var win: float = 3.5 if OS.get_cmdline_user_args().has("half") else 7.0
		if u > float(j["lip_u"]) - win and u < float(j["lip_u"]) - 0.35:
			hop = true
	var eff: float = 1.0 if (t < 1.0 or OS.get_cmdline_user_args().has("pedal")) else 0.0
	return {"pedal": eff, "steer": clampf(off * 0.6 + yaw_err * 3.0, -1.0, 1.0), "hop": hop and OS.get_cmdline_user_args().has("pop")}
func _initialize():
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func _run(main):
	await physics_frame
	var bike: Bike = main.bike
	bl = main.get_node("BigLine")
	bike.autopilot = pilot
	bike.reset_bike(bl.start_xform())
	await physics_frame
	await physics_frame
	bike.sim_time = 0.0
	var res := {}
	var cur := -1
	var was_air := false
	for i in 120 * 60:
		await physics_frame
		if bike.bailed:
			print("BAIL ", bike.bail_reason, " at u ", BigLine.ORIGIN.y - bike.global_position.z)
			break
		var u := BigLine.ORIGIN.y - bike.global_position.z
		var air := not (bike.rear.contact or bike.front.contact)
		for k in bl.jumps.size():
			var j: Dictionary = bl.jumps[k]
			if not res.has(j["id"]) and absf(u - float(j["lip_u"])) < 0.4:
				res[j["id"]] = {"v": bike.speed_kmh()}
				cur = k
		if cur >= 0 and was_air and not air:
			var j: Dictionary = bl.jumps[cur]
			var r: Dictionary = res[j["id"]]
			if not r.has("land"):
				r["land"] = u
				r["kn"] = float(j["kn_u"])
				r["end"] = float(j["land_end"])
				r["curve_end"] = float(j["curve_end"])
		was_air = air
		if u > bl.line_end - 5.0: break
	print("RES ", JSON.stringify(res))
	quit()
