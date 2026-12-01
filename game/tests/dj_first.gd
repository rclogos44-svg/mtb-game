extends SceneTree
## From each line's teleport spot: pedal straight, pop (full / light / none),
## and report where each jump of the line touches down.
##   godot --headless --path game --fixed-fps 120 -s tests/dj_first.gd
var hop_hold := 0.0
var lips: Array = []
var m: TrailMap
func _initialize():
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func _run(main):
	await physics_frame
	var bike: Bike = main.bike
	m = main.get_dj()
	var fails := 0
	for line in ["pro", "mid", "flow"]:
		var r: Dictionary = m.route(line)
		lips = r["lips"]
		for pop in [["full pop", 6.0], ["light pop", 1.6], ["no pop", 0.0]]:
			hop_hold = pop[1]
			bike.autopilot = func(_b, _t): return {"brake": 1.0}
			bike.reset_bike(m.line_start_xform(line))
			for i in 3: await physics_frame
			var res := []
			var k := 0
			var in_air := false
			var hd := Vector3.FORWARD
			bike.autopilot = func(b: Bike, _t):
				var c := {"pedal": 1.0}
				# hold the pop for hop_hold metres before the lip, let go at it
				if k < lips.size():
					var L: Dictionary = lips[k]
					var lp := m.to_global(Vector3(float(L["lx"]), 0, float(L["lz"])))
					var hv := Vector3(b.linear_velocity.x, 0, b.linear_velocity.z)
					var d := Vector2(lp.x - b.global_position.x, lp.z - b.global_position.z).dot(Vector2(hv.x, hv.z).normalized()) if hv.length() > 0.5 else 99.0
					c["hop"] = d > 0.35 and d < hop_hold
				return c
			var t := 0.0
			var launch := []
			var rec := []
			while t < 40.0 and k < lips.size():
				await physics_frame
				t += 1.0 / 120.0
				if bike.bailed:
					res.append("%s BAIL (%s)" % [lips[k]["id"], bike.bail_reason])
					break
				var air := not (bike.rear.contact or bike.front.contact)
				if air and not in_air:
					hd = Vector3(bike.linear_velocity.x, 0, bike.linear_velocity.z).normalized()
					if k < lips.size():
						var lp0 := m.to_global(Vector3(float(lips[k]["lx"]), 0, float(lips[k]["lz"])))
						if absf((bike.global_position - lp0).dot(hd)) < 1.5:
							var lv0 := bike.linear_velocity
							launch = [snappedf(lv0.length() * 3.6, 0.1), snappedf(rad_to_deg(atan2(lv0.y, Vector2(lv0.x, lv0.z).length())), 0.1)]
					var lv := bike.linear_velocity
					if OS.get_environment("DBG") != "":
						print("  takeoff at ", m.to_local(bike.global_position), " v ", snappedf(lv.length() * 3.6, 0.1), " ang ", snappedf(rad_to_deg(atan2(lv.y, Vector2(lv.x, lv.z).length())), 0.1), " t ", t)
				if in_air and not air:
					var L: Dictionary = lips[k]
					var lp := m.to_global(Vector3(float(L["lx"]), 0, float(L["lz"])))
					if (bike.global_position - lp).dot(hd) > 1.0:
						var kp := m.to_global(Vector3(float(L["knx"]), 0, float(L["knz"])))
						var past := (bike.global_position - kp).dot(hd)
						var verdict: String = "CASED" if past < -0.3 else ("short" if past < 1.0 else ("OVER" if past > 7.0 else "clean"))
						res.append("%s: %s %.1f m" % [L["id"], verdict, past])
						rec.append([L["id"], verdict, snappedf(past, 0.01), launch])
						launch = []
						k += 1
				in_air = air
			print("%-5s %-9s %s" % [line, pop[0], ", ".join(res)])
			if pop[1] == 6.0:
				print("REC ", line, " ", JSON.stringify(rec))
			if bike.bailed or k < lips.size():
				fails += 1 if pop[1] == 6.0 else 0
	print("RESULT: %s" % ("OK" if fails == 0 else "FAILED"))
	quit()
