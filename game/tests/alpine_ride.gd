extends SceneTree
## Rides every Alpine Ridge route (or the ones named on the command line) with
## a test rider that follows the line, holds the design speed and pops each
## lip. Reports time, bails and whether it reached the finish.
##   godot --headless --fixed-fps 120 -s tests/alpine_ride.gd -- [route ...] [fast]
var m: TrailMap
var pts: Array = []
var lips: Array = []
var idx := 0
var fast := false
var log_air := []

func _initialize():
	var main: Node = preload("res://tests/physics_fixture.gd").new()
	root.add_child(main)
	_run.call_deferred(main)

func _p(i: int) -> Vector3:
	var a: Array = pts[clampi(i, 0, pts.size() - 1)]
	return m.to_global(Vector3(float(a[0]), float(a[1]), float(a[2])))

var no_pop := false
var human := false
var full := OS.get_environment("FULL") != ""     ## dirt jumps: pedal flat out the whole way, pop every lip
var coast := OS.get_environment("COAST") != "" or full   ## dirt jumps: no pedalling, just the drop-in's speed and a pop
var brake_over := 1.0     ## only brake this far over the design speed (players carry more)
var worst_off := [0.0, 0]
var berm_stats := [0.0, 0.0, 0.0]
var snaps := 0
var last_snap := -10.0
var cur_jump := -1
var was_air := false
var jumps := []
var app_v := {}

func pilot(b: Bike, _t: float) -> Dictionary:
	var pos := b.global_position
	# progress along the route (points are 1 m apart)
	var best := idx
	var bd := 1e9
	for k in range(maxi(idx - 5, 0), mini(idx + 40, pts.size())):
		var d := Vector2(pos.x - _p(k).x, pos.z - _p(k).z).length()
		if d < bd:
			bd = d
			best = k
	idx = best
	var v := b.linear_velocity.length()
	var look := 3.5 + 0.55 * v
	var tgt := _p(idx + int(look))
	var lt := b.global_transform.basis.inverse() * (tgt - pos)
	var ang := atan2(-lt.x, -lt.z)
	var ground := b.rear.contact or b.front.contact
	var vt := float(pts[mini(idx + int(v * 0.8) + 2, pts.size() - 1)][3]) * (1.08 if fast else 1.0)
	var c := {"steer": clampf(ang * 2.6, -1.0, 1.0) if ground else 0.0}
	if human and ground:
		# a player on a keyboard: full lock or nothing
		c["steer"] = signf(ang) if absf(ang) > 0.06 else 0.0
	if b.rear.contact and b.front.contact:
		var n: Vector3 = (b.rear.normal + b.front.normal).normalized()
		var bank := rad_to_deg(acos(clampf(n.y, -1.0, 1.0)))
		if bank > 15.0:
			var ub := b.global_transform.basis.y
			if OS.get_environment("SNAP") != "" and bank > 32.0 and snaps < 3 and b.sim_time - last_snap > 3.0:
				last_snap = b.sim_time
				snaps += 1
				b.get_viewport().get_texture().get_image().save_png(OS.get_environment("SNAP") + "/berm%d.png" % snaps)
			berm_stats[0] = maxf(berm_stats[0], bank)
			berm_stats[1] = maxf(berm_stats[1], rad_to_deg(acos(clampf(ub.dot(n), -1.0, 1.0))))
			berm_stats[2] = maxf(berm_stats[2], rad_to_deg(acos(clampf(ub.y, -1.0, 1.0))))
	var a0: Array = pts[idx]
	var off := Vector2(pos.x - _p(idx).x, pos.z - _p(idx).z).length()
	if ground and b.sim_time > 1.0 and off > worst_off[0]:
		worst_off = [off, idx]
	var past_jumps := lips.is_empty() or float(idx) > float(lips[-1]["lip"]) + 9.0
	if full and not past_jumps:
		c["pedal"] = 1.0
	elif v < vt - 0.4 and (not coast or (idx < 6 and v < 4.0) or past_jumps):      # coasting: just roll off the deck
		c["pedal"] = 1.0
	elif v > vt * brake_over + 0.6 and not coast:
		c["brake"] = clampf((v - vt * brake_over) * 0.5, 0.2, 1.0)
	var hop := false
	for l in lips:
		var dl := float(l["lip"]) - float(idx)
		if l.has("lx"):
			# dirt jumps: by the real distance to the lip along the way we're going
			var lp := m.to_global(Vector3(float(l["lx"]), 0, float(l["lz"])))
			var hv := Vector3(b.linear_velocity.x, 0, b.linear_velocity.z)
			var d := Vector2(lp.x - pos.x, lp.z - pos.z)
			if hv.length() > 0.5 and d.length() < 8.0:
				dl = d.dot(Vector2(hv.x, hv.z).normalized())
			else:
				dl = 99.0
		if dl > 0.35 and dl < 6.0 and not String(l["t"]).contains("drop"):
			hop = true
	c["hop"] = hop and not no_pop
	# landing check: where each jump touches down (route metres, from the projected position)
	var air := not ground
	for k in lips.size():
		if absf(float(lips[k]["lip"]) - 14.0 - float(idx)) < 0.8:
			app_v[k] = int(b.speed_kmh())
		if absf(float(lips[k]["lip"]) - float(idx)) < 0.8 and cur_jump != k:
			cur_jump = k
			jumps.append({"id": lips[k].get("id", ""), "name": lips[k]["name"], "v": int(b.speed_kmh()), "land": -1.0, "res": "?", "want": lips[k]["v_lip"], "app": app_v.get(k, -1), "app_want": lips[k]["v_app"]})
	if cur_jump >= 0 and air and not was_air and not jumps[-1].has("launch"):
		var lv := b.linear_velocity
		jumps[-1]["launch"] = [snappedf(lv.length() * 3.6, 0.1), snappedf(rad_to_deg(atan2(lv.y, Vector2(lv.x, lv.z).length())), 0.1)]
		jumps[-1]["hdir"] = Vector3(lv.x, 0, lv.z).normalized()
	if cur_jump >= 0 and was_air and not air and jumps[-1].has("launch") and not jumps[-1].has("td"):
		jumps[-1]["td"] = snappedf(b.linear_velocity.length() * 3.6, 0.1)
	if cur_jump >= 0 and was_air and not air and jumps[-1]["land"] < 0.0 and float(idx) > float(lips[cur_jump]["lip"]) + 0.5:
		var L: Dictionary = lips[cur_jump]
		var x := float(idx)
		jumps[-1]["land"] = x
		if L.has("knx"):
			# dirt jumps: where it touched down past the knuckle, along the flight
			# measured along the take-off heading (a cased landing bounces the bike backwards)
			var hv: Vector3 = jumps[-1].get("hdir", Vector3(b.linear_velocity.x, 0, b.linear_velocity.z).normalized())
			var kp := m.to_global(Vector3(float(L["knx"]), 0, float(L["knz"])))
			var past := (b.global_position - kp).dot(hv)
			jumps[-1]["land"] = past
			jumps[-1]["res"] = "CASED" if (past < -0.3 and L["t"] != "table") else ("OVER" if past > 6.0 else ("short" if past < 1.6 and L["t"] != "table" else "ok"))
		else:
			jumps[-1]["res"] = "CASED" if (x < float(L["kn"]) - 0.3 and L["t"] != "table") else ("OVER" if x > float(L["end"]) + 1.0 else "ok")
	was_air = air
	return c

func _run(main):
	await physics_frame
	var bike: Bike = main.bike
	m = main.get_dj() if OS.get_environment("MAP") == "dj" else main.get_alpine()
	var want := []
	for a in OS.get_cmdline_user_args():
		if a == "fast":
			fast = true
		elif a == "nopop":
			no_pop = true
		elif a == "human":
			human = true
		elif a.begins_with("over="):
			brake_over = float(a.substr(5))
		else:
			want.append(a)
	var all_ok := true
	for r in m.layout["routes"]:
		if want.size() > 0 and not want.has(r["id"]):
			continue
		pts = r["pts"]
		lips = r["lips"]
		idx = 0
		jumps = []
		worst_off = [0.0, 0]
		cur_jump = -1
		bike.autopilot = func(_b, _t): return {"brake": 1.0}
		bike.reset_bike(m.route_xform(r["id"]))
		await physics_frame
		await physics_frame
		await physics_frame
		idx = 0
		cur_jump = -1
		jumps = []
		app_v = {}
		bike.autopilot = pilot
		bike.sim_time = 0.0
		var bails := []
		var t := 0.0
		var stuck := 0.0
		var last_idx := 0
		var maxv := 0.0
		var done := false
		while t < 400.0:
			await physics_frame
			t += 1.0 / 120.0
			maxv = maxf(maxv, bike.speed_kmh())
			if bike.bailed and (bails.is_empty() or bails[-1][0] != idx):
				var fwdb := -bike.global_transform.basis.z
				bails.append([idx, bike.bail_reason, snappedf(t, 0.1), m.to_local(bike.global_position), bike.get_colliding_bodies().map(func(c): return c.name), "pitch %.0f" % rad_to_deg(asin(fwdb.y)), "rear %s front %s" % [bike.rear.contact, bike.front.contact], "rear_s %.2f/%.2f" % [bike.rear.s, bike.rear.travel]])
				while bike.bailed:
					await physics_frame
					t += 1.0 / 120.0
				# respawned at the last checkpoint: find where that is on the route
				var best := 0
				var bd := 1e9
				for k in pts.size():
					var d := _p(k).distance_to(bike.global_position)
					if d < bd:
						bd = d
						best = k
				idx = best
			var tr_t := OS.get_environment("TRACE_T")
			if ((OS.get_environment("TRACE") != "" and idx > int(OS.get_environment("TRACE")) - 25 and idx < int(OS.get_environment("TRACE")) + 25) or (tr_t != "" and absf(t - float(tr_t)) < 1.5)) and Engine.get_physics_frames() % 12 == 0:
				var lp := m.to_local(bike.global_position)
				var a: Array = pts[idx]
				print("  t %.2f idx %d off %.2f dy %.2f v %.1f air %s fwd %s up %s steer %.2f bank %.2f" % [t, idx, Vector2(lp.x - float(a[0]), lp.z - float(a[2])).length(), lp.y - float(a[1]), bike.speed_kmh(), str(not (bike.rear.contact or bike.front.contact)), str(-bike.global_transform.basis.z), str(bike.global_transform.basis.y), bike.in_steer, bike.bank_lean])
			if idx > last_idx:
				last_idx = idx
				stuck = 0.0
			else:
				stuck += 1.0 / 120.0
			if stuck > 12.0:
				print("  stuck at ", m.to_local(bike.global_position), " v ", bike.speed_kmh(), " contact ", bike.rear.contact, bike.front.contact, " frame contacts ", bike.get_contact_count())
				break
			if idx >= pts.size() - 3:
				done = true
				break
		var bad := jumps.filter(func(j): return j["res"] != "ok" and j["res"] != "short")
		var ok := done and bails.is_empty() and bad.is_empty()
		print("   furthest off the line: %.1f m at %d m" % worst_off)
		print("   berms: steepest %.0f deg, bike off square to the surface by up to %.0f deg, bike leaned up to %.0f deg" % berm_stats)
		berm_stats = [0.0, 0.0, 0.0]
		print("   speeds: ", JSON.stringify(jumps.map(func(j): return [j["id"], j["v"], j["res"], snappedf(j["land"], 0.1), j.get("launch", []), j.get("td", 0)])))
		print("   jumps: ", ", ".join(jumps.map(func(j): return "%s app %d(%s) lip %d(%s) %s %.1f" % [j["name"], j["app"], str(j["app_want"]), j["v"], str(j["want"]), j["res"], j["land"]])))
		all_ok = all_ok and ok
		print("ROUTE %-10s %s  %5.1f s  reached %d/%d m  max %.0f km/h  bails %s" % [r["id"], "OK  " if ok else "FAIL", t, idx, pts.size(), maxv, str(bails)])
	print("ALL_OK" if all_ok else "SOME_FAILED")
	quit()
