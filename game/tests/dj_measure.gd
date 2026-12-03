extends SceneTree
## Ride one dirt jump line from its teleport spot (pedal flat out, pop each
## lip) and print, per jump, where the bike touched down relative to the
## landing's knuckle (along the landing's own direction) as JSON.
##   LINE=pro HOLD=6 godot --headless --path game --fixed-fps 120 -s tests/dj_measure.gd
var lips: Array = []
var m: TrailMap
var hold := 6.0


func _initialize():
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)


func _run(main):
	await physics_frame
	var line := OS.get_environment("LINE") if OS.get_environment("LINE") != "" else "pro"
	hold = float(OS.get_environment("HOLD")) if OS.get_environment("HOLD") != "" else 6.0
	var bike: Bike = main.bike
	m = main.get_dj()
	lips = m.route(line)["lips"]
	var route_pts: Array = m.route(line).get("pts", [])
	var steer := OS.get_environment("STEER") != ""
	bike.autopilot = func(_b, _t): return {"brake": 1.0}
	bike.reset_bike(m.line_start_xform(line))
	for i in 3: await physics_frame
	var k := 0
	var in_air := false
	var air_t := 0.0
	var takeoff := Vector3.ZERO
	var out := []
	var idx := [0]
	bike.autopilot = func(b: Bike, _t):
		var c := {"pedal": 1.0}
		if steer and route_pts.size() > 2:
			# follow the line like a rider: aim a few metres ahead, also in the air (a hip is turned in the air)
			var pos := b.global_position
			var best: int = idx[0]
			var bd := INF
			for q in range(maxi(idx[0] - 3, 0), mini(idx[0] + 40, route_pts.size())):
				var a: Array = route_pts[q]
				var gp := m.to_global(Vector3(float(a[0]), float(a[1]), float(a[2])))
				var dd := Vector2(gp.x - pos.x, gp.z - pos.z).length()
				if dd < bd:
					bd = dd
					best = q
			idx[0] = best
			var ta: Array = route_pts[mini(best + 6, route_pts.size() - 1)]
			var tgt := m.to_global(Vector3(float(ta[0]), float(ta[1]), float(ta[2])))
			var lt := b.global_transform.basis.inverse() * (tgt - pos)
			c["steer"] = clampf(atan2(-lt.x, -lt.z) * 2.2, -1.0, 1.0)
		if k < lips.size():
			var L: Dictionary = lips[k]
			var lp := m.to_global(Vector3(float(L["lx"]), 0, float(L["lz"])))
			var hv := Vector3(b.linear_velocity.x, 0, b.linear_velocity.z)
			var d := Vector2(lp.x - b.global_position.x, lp.z - b.global_position.z).dot(Vector2(hv.x, hv.z).normalized()) if hv.length() > 0.5 else 99.0
			c["hop"] = d > 0.35 and d < hold
		return c
	var t := 0.0
	var kmh := 0.0
	while t < 45.0 and k < lips.size():
		await physics_frame
		t += 1.0 / 120.0
		if bike.bailed:
			out.append({"id": lips[k]["id"], "bail": bike.bail_reason})
			break
		var air := not (bike.rear.contact or bike.front.contact)
		var L: Dictionary = lips[k]
		var lp := m.to_global(Vector3(float(L["lx"]), 0, float(L["lz"])))
		if OS.get_environment("DBG") != "" and air != in_air:
			print("  %s at %s  lip %s z %.1f  %.0f km/h" % ["takeoff" if air else "touchdown", m.to_local(bike.global_position).snapped(Vector3.ONE * 0.1), L["id"], float(L["lz"]), bike.linear_velocity.length() * 3.6])
		if air and not in_air:
			takeoff = bike.global_position
			air_t = 0.0
			kmh = bike.linear_velocity.length() * 3.6
		if air:
			air_t += 1.0 / 120.0
		var kp := m.to_global(Vector3(float(L["knx"]), 0, float(L["knz"])))
		var lk := Vector3(kp.x - lp.x, 0, kp.z - lp.z)
		var along := Vector3(takeoff.x - lp.x, 0, takeoff.z - lp.z).dot(lk.normalized())
		# left from the lip, or anywhere between it and the knuckle (a step-down's deck edge)
		var from_lip := Vector2(takeoff.x - lp.x, takeoff.z - lp.z).length() < 3.0 or (along > -1.0 and along < lk.length() + 3.0)
		if in_air and not air and air_t > 0.2 and from_lip:
			var w: Bike.Wheel = bike.rear if bike.rear.contact else bike.front
			var hd := Vector3(kp.x - lp.x, 0, kp.z - lp.z).normalized()
			var past := (w.point - kp).dot(hd)
			out.append({"id": L["id"], "past": snappedf(past, 0.01), "kmh": snappedf(kmh, 0.1), "air": snappedf(air_t, 0.01)})
			k += 1
		in_air = air
	if k < lips.size() and (out.is_empty() or not out[-1].has("bail")):
		out.append({"id": lips[k]["id"], "missing": true})
	print("MEASURE ", JSON.stringify(out))
	quit()
