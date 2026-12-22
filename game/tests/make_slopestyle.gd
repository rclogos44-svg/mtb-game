extends SceneTree
## Builds the Slopestyle map with the builder's pieces and tunes every gap
## with the ghost rider (the real bike, pedalling from the tower, popping
## every lip) until each jump and drop lands on the sweet spot.
##   godot --headless --path game --fixed-fps 120 -s tests/make_slopestyle.gd [-- check]
## Writes res://assets/builder_maps/slopestyle.json (and design/slopestyle_tune.json).

const OUT := "res://assets/builder_maps/slopestyle.json"
const SLOPE := 0.15
const SIZE := Vector2(200, 520)

## The line, top to bottom. Gaps are what the tuner moves.
var line: Array = [
	{"k": "tower", "height": 9.0, "width": 3.0},
	{"k": "run", "len": 10.0},
	{"k": "double", "name": "Opener", "fixed": true, "height": 6.0, "angle": 42.0, "gap": 12.0, "land_height": 7.5, "land_angle": 38.0, "deck": 6.0, "width": 3.5},
	{"k": "steepen", "len": 16.0, "drop": 2.5},
	{"k": "double", "name": "Big Step", "fixed": true, "height": 6.5, "angle": 43.0, "gap": 20.5, "land_height": 8.0, "land_angle": 38.0, "deck": 12.0, "width": 3.5},
	{"k": "run", "len": 16.0},
	{"k": "drop", "name": "Timber Drop", "height": 6.0, "length": 4.0, "gap": 10.62, "land_height": 3.6, "land_angle": 28.0, "deck": 3.0, "width": 3.0},
	{"k": "run", "len": 14.0},
	{"k": "double", "name": "Canyon", "height": 6.5, "angle": 44.0, "gap": 13.0, "land_height": 8.0, "land_angle": 38.0, "deck": 6.0, "width": 3.5},
	{"k": "run", "len": 12.0},
	{"k": "drop", "name": "Sky Deck", "height": 6.0, "length": 5.0, "gap": 12.46, "land_height": 3.6, "land_angle": 28.0, "deck": 3.0, "width": 3.0},
	{"k": "run", "len": 14.0},
	{"k": "berm", "name": "Big Berm", "radius": 15.0, "turn": 35.0, "bank": 50.0, "height": 2.6, "width": 2.0},
	{"k": "run", "len": 22.0},
	{"k": "wood_berm", "name": "Wall of Wood", "radius": 20.0, "turn": -70.0, "bank": 50.0, "height": 3.0, "width": 2.0},
	{"k": "run", "len": 14.0},
	{"k": "wood_berm", "name": "Timber Turn", "radius": 15.0, "turn": 35.0, "bank": 50.0, "height": 2.4, "width": 2.0},
	{"k": "run", "len": 34.0},
	{"k": "double", "name": "The Big One", "height": 7.0, "angle": 45.0, "gap": 20.33, "land_height": 9.0, "land_angle": 38.0, "deck": 9.0, "width": 4.0},
	{"k": "steepen", "len": 18.0, "drop": 3.0},
	{"k": "finish"},
]

var tune := {}      ## element index -> touchdown report


func _initialize() -> void:
	_run.call_deferred()


## Lay the line out from the top: pieces, the trail the ghost follows, marker 1.
func layout() -> BuilderMap:
	var m := BuilderMap.new_plot(SIZE.x, SIZE.y, SLOPE)
	m.name = "Slopestyle"
	var pos := Vector2(100, 8)
	var st := {"yaw": 0.0}      # (lambdas copy locals, so the heading lives in a dictionary)
	var pts: Array = []
	var flat := func(d: float) -> float:            # piece-local length -> plan length
		var g := SLOPE * cos(float(st["yaw"]))
		return d / sqrt(1.0 + g * g)
	var fwd := func() -> Vector2: return Vector2(sin(float(st["yaw"])), cos(float(st["yaw"])))
	var add := func(type: String, at: Vector2, params: Dictionary) -> void:
		m.pieces.append({"type": type, "pos": Vector3(at.x, 0, at.y), "yaw": float(st["yaw"]), "params": params, "id": m.next_id()})
	for i in line.size():
		var e: Dictionary = line[i]
		match e["k"]:
			"tower":
				add.call("tower", pos, {"height": e["height"], "width": e["width"]})
				# where its roll-in meets the ground (built once to measure)
				var t := PieceFactory.build(m.pieces[-1], m)
				var ex: Vector3 = t.get_meta("exit")
				var sh: Vector3 = t.get_meta("spawn_hint")
				t.free()
				m.markers.append({"n": 1, "pos": sh, "yaw": 0.0})
				pts.append(Vector2(sh.x, sh.z))
				pts.append(pos)
				pos = Vector2(ex.x, ex.z)
				pts.append(pos)
			"steepen":
				# the hill drops an extra `drop` m over the next `len` m (a steeper
				# run-up); everything further down sits that much lower
				var z0 := pos.y
				var z1 := z0 + float(e["len"])
				var dz: float = e["drop"]
				for iz in m.nz:
					var z := iz * BuilderMap.STEP
					var lower := dz * smoothstep(z0, z1, z)
					if lower <= 0.0:
						continue
					for ix in m.nx:
						m.heights[m.index(ix, iz)] -= lower
				var n2 := maxi(1, int(e["len"] / 5.0))
				for k in n2:
					pos += fwd.call() * e["len"] / n2
					pts.append(pos)
			"run":
				var n := maxi(1, int(e["len"] / 5.0))
				for k in n:
					pos += fwd.call() * e["len"] / n
					pts.append(pos)
			"double":
				var tk := PieceProfiles.takeoff(e["height"], e["angle"])
				var ld := PieceProfiles.landing(e["land_height"], e["land_angle"], 0.0, true)
				add.call("double", pos, {"height": e["height"], "angle": e["angle"], "gap": e["gap"],
					"land_height": e["land_height"], "land_angle": e["land_angle"], "deck": e.get("deck", 0.0), "straight": 1.0, "width": e["width"]})
				e["id"] = m.pieces[-1]["id"]
				pos += fwd.call() * flat.call(tk[-2].x + e["gap"] + ld[-1].x)
				pts.append(pos)
			"drop":
				var h: float = e["height"]
				var ru := PieceWood.drop_ramp_length(h)
				add.call("drop_deck", pos, {"height": h, "length": e["length"], "width": e["width"]})
				var lip: Vector2 = pos + fwd.call() * flat.call(ru + e["length"])
				pts.append(lip)
				var off: float = PieceProfiles.landing_back(e["land_height"], e.get("deck", 0.0))
				var at: Vector2 = lip + fwd.call() * flat.call(e["gap"] - off)
				add.call("landing", at, {"height": e["land_height"], "angle": e["land_angle"], "deck": e.get("deck", 0.0), "straight": 1.0, "width": e["width"] + 1.5})
				e["id"] = m.pieces[-1]["id"]
				var ld := PieceProfiles.landing(e["land_height"], e["land_angle"], 0.0, true)
				pos = at + fwd.call() * flat.call(off + ld[-1].x)
				pts.append(pos)
			"berm", "wood_berm":
				var R: float = e["radius"]
				var turn := deg_to_rad(e["turn"])
				var sgn := signf(turn)
				add.call(e["k"], pos, {"radius": R, "turn": e["turn"], "bank": e["bank"], "height": e["height"], "width": e["width"]})
				var yaw: float = st["yaw"]
				var right := Vector2(cos(yaw), -sin(yaw))
				var f: Vector2 = fwd.call()
				var steps := maxi(3, int(absf(turn) / deg_to_rad(10.0)))
				for k in range(1, steps + 1):
					var a := absf(turn) * k / steps
					pts.append(pos + right * sgn * R * (1.0 - cos(a)) + f * R * sin(a))
				pos = pts[-1]
				st["yaw"] = yaw + turn
			"finish":
				pos += fwd.call() * 6.0
				pts.append(pos)
				add.call("finish_arch", pos, {})
				pos += fwd.call() * 10.0
				pts.append(pos)
	m.paths.append({"pts": pts, "width": 5.0, "bank": false, "max_bank": 0.0})
	# trees along the edges of the course, away from the line
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for k in 70:
		var p := Vector2(rng.randf_range(4, SIZE.x - 4), rng.randf_range(4, SIZE.y - 4))
		var near := false
		for qi in range(1, pts.size()):     # distance to each stretch of the line, not just its points
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[qi - 1], pts[qi])) < 14.0:
				near = true
				break
		if not near:
			m.pieces.append({"type": "tree" if k % 4 != 3 else "rock", "pos": Vector3(p.x, 0, p.y), "yaw": rng.randf() * TAU,
				"params": {"variant": float(k % 3), "scale": rng.randf_range(0.8, 1.4)}, "id": m.next_id()})
	return m


## Ride it with the ghost; returns {"td": touchdowns, "lips": lip speeds, "status"}.
## A few ways of riding it: where you set off on the deck (m along the line)
## and how hard you pedal. A jump must land clean for all of them, not just
## the ghost's exact ride, so a real rider gets some slack.
## [start shift m, pedal, pop: metres before the lip it starts loading (6 full, 1.6 light)]
const VARIANTS := [[0.0, 1.0, 6.0], [-0.5, 1.0, 6.0], [0.0, 0.7, 6.0], [0.0, 1.0, 3.0]]


## Sloppy rides: one mistake at a time. Each lip is hit this much too fast
## (overshoot) or too slow (undershoot) with every other lip ridden right.
## These don't have to land clean, but must still finish the line.
const SLOPPY := [1.12, 0.88]


func ride(m: BuilderMap, shift := 0.0, pedal := 1.0, hop := 6.0, kick := 1.0, kick_at := -1) -> Dictionary:
	var plot := Node3D.new()
	plot.position = Vector3(0, 0, 4000)
	root.add_child(plot)
	var t := BuilderTerrain.new()
	plot.add_child(t)
	t.bind(m)
	var lips: Array = []
	var lands: Array = []
	var nodes := {}
	for p in m.pieces:
		var n := PieceFactory.build(p, m, t.ground_at)
		plot.add_child(n)
		nodes[int(p["id"])] = n
		lips.append_array(n.get_meta("lips", []))
		lands.append_array(n.get_meta("landings", []))
	var g := BuilderGhost.new()
	plot.add_child(g)
	var mk: Dictionary = m.markers[0]
	var yaw := float(mk["yaw"])
	var at := Vector3(mk["pos"]) + Vector3(sin(yaw), 0, cos(yaw)) * shift + Vector3(0, 0.05, 0)
	g.start(Transform3D(Basis(Vector3.UP, yaw + PI), at), m.paths[0], lips, lands, 0.0, pedal, hop)
	var f := 0
	var kicked := {}
	var reached := false
	var end_g: Vector3 = g._path_g[-1] if g._path_g.size() > 0 else Vector3.ZERO
	while g.running and f < 40000:
		await process_frame
		f += 1
		# NO_ASSIST=1 rides with the landing assist off (to compare)
		if g.bike and OS.get_environment("NO_ASSIST") != "":
			g.bike.landing_assist = false
		if g.bike and not g.bike.bailed and Vector2(g.bike.global_position.x - end_g.x, g.bike.global_position.z - end_g.z).length() < 3.0:
			reached = true
		if kick != 1.0 and g.bike:
			for li in g._lips_g.size():
				if kicked.has(li) or (kick_at >= 0 and li != kick_at):
					continue
				var l: Dictionary = g._lips_g[li]
				var dh := Vector3(l["dir"].x, 0, l["dir"].z).normalized()
				var r: Vector3 = Vector3(l["pos"]) - g.bike.global_position
				r.y = 0.0
				var along := r.dot(dh)
				if along > 0.0 and along < 4.0 and (r - dh * along).length() < 3.0:
					g.bike.linear_velocity *= kick
					kicked[li] = true
	var at_end := reached
	var stop_at: Vector3 = (g.bike.global_position - plot.global_position) if g.bike else Vector3.ZERO
	var out := {"reached_end": at_end, "stop_at": stop_at, "td": g.touchdowns.duplicate(true), "lips": g.lip_speeds.duplicate(true), "status": g.status, "nodes": {},
		"why": g.bike.bail_reason if g.bike else ""}
	if OS.get_environment("TRACE") != "" and g.bike:
		var rr: PackedVector3Array = g.traces["rear"]
		for i in range(maxi(0, rr.size() - 900), rr.size(), 30):
			print("  trace ", rr[i].snapped(Vector3.ONE * 0.01), " air ", g.traces["air"][i])
	for id in nodes:
		out["nodes"][id] = {"landings": nodes[id].get_meta("landings", [])}
	g.stop()
	plot.free()
	await process_frame
	return out


## Where a jump's touchdown fell on its landing: metres past the knuckle (NAN if none).
func past_for(r: Dictionary, id: int, gap := 30.0) -> Dictionary:
	if not r["nodes"].has(id):
		return {}
	var lands: Array = r["nodes"][id]["landings"]
	if lands.is_empty():
		return {}
	var L: Dictionary = lands[0]
	var dir: Vector3 = L["dir"]
	var fl := Vector3(dir.x, 0, dir.z).normalized()
	for td in r["td"]:
		var d: Vector3 = Vector3(td["pos"]) - Vector3(L["knuckle"])
		d.y = 0.0
		var past := d.dot(fl)
		# only touchdowns after the lip (the lip is `gap` before the knuckle)
		if past > -gap + 0.3 and past < float(L["end"]) + 40.0 and (d - fl * past).length() < 5.0:
			return {"past": past, "kind": td["kind"], "kmh": td["lip_speed"]}
	return {}


## Aim about 3 m past the knuckle: on the steep straight, clear of the roll-over.
## The clean part of a landing: from 1.5 m past the knuckle to 1 m before its end.
func window_for(e: Dictionary) -> Vector2:
	var p := PieceProfiles.landing(e["land_height"], e["land_angle"], 0.0, true)
	return Vector2(1.5, p[-1].x - 1.0)


## Aim before the middle of it: a short jump lands on the deck, so leave
## more room behind for overshooting.
func target_for(e: Dictionary) -> float:
	var w := window_for(e)
	return w.x + 0.35 * (w.y - w.x)


func _run() -> void:
	var check := OS.get_cmdline_user_args().has("check")
	if OS.get_cmdline_user_args().has("write"):
		# lay the line out with the gaps as they are and save it, without tuning
		var mw := layout()
		var fw := FileAccess.open(OUT, FileAccess.WRITE)
		fw.store_string(JSON.stringify(mw.to_dict()))
		fw.close()
		var rw := FileAccess.open("res://../design/slopestyle_tune.json", FileAccess.WRITE)
		if rw:
			rw.store_string(JSON.stringify(line.map(func(e): return e.duplicate()), "  "))
			rw.close()
		print("written")
		quit()
		return
	if OS.get_environment("SCAN") != "":
		# SCAN="Name:land_height:gap,gap,..." rides every variant at each gap
		var sp := OS.get_environment("SCAN").split(":")
		for e in line:
			if e.get("name", "") == sp[0]:
				e["land_height"] = float(sp[1])
				if sp.size() > 3:
					e["height"] = float(sp[3])
				for gs in sp[2].split(","):
					e["gap"] = float(gs)
					var ms := layout()
					var res := []
					for v in VARIANTS:
						var rs := await ride(ms, v[0], v[1], v[2])
						var ps := past_for(rs, int(e["id"]), float(e["gap"]))
						res.append(("%.1f %s" % [ps["past"], ps["kind"]] if not ps.is_empty() else "none") + " " + str(rs["lips"].map(func(x): return roundi(x["kmh"]))))
					print("SCAN %s land %.1f gap %.2f: %s" % [sp[0], float(sp[1]), float(gs), res])
		quit()
		return
	if OS.get_cmdline_user_args().has("diag"):
		var md := layout()
		for v in VARIANTS:
			var rd := await ride(md, v[0], v[1], v[2])
			print("diag %+.1f/%.2f %s %s lips %s" % [v[0], v[1], rd["status"], rd["why"], rd["lips"].map(func(x): return "%d@%s" % [roundi(x["kmh"]), Vector3(x["pos"]).snapped(Vector3.ONE)])])
			print("   td ", rd["td"].map(func(t): return "%s %s" % [t["kind"][0], Vector3(t["pos"]).snapped(Vector3.ONE * 0.1)]))
		quit()
		return
	if check:
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT))
		var m0 := BuilderMap.from_dict(d)
		var bad := 0
		# SLOPPY_ONLY="4:0.88,6:1.12" (jump number:speed) rides just those
		# mistakes and skips the clean rides
		var only := OS.get_environment("SLOPPY_ONLY")
		# VARIANT_ONLY=2 rides just that clean ride (index into VARIANTS) and no mistakes
		var vonly := OS.get_environment("VARIANT_ONLY")
		for v in (VARIANTS if only == "" else []):
			if vonly != "" and VARIANTS.find(v) != int(vonly):
				continue
			var r0 := await ride(m0, v[0], v[1], v[2])
			bad += 0 if r0["status"] == "finished" and r0["reached_end"] else 1
			print("ride: start %+.1f m, pedal %.2f, pop from %.1f m: %s %s  lips %s" % [v[0], v[1], v[2], r0["status"], r0["why"], r0["lips"].map(func(x): return roundi(x["kmh"]))])
			if r0["status"] == "crashed":
				print("  crashed at ", Vector3(r0["td"][-1]["pos"]).snapped(Vector3.ONE * 0.1), " after ", r0["td"].slice(-4).map(func(t): return "%s %s" % [t["kind"], Vector3(t["pos"]).snapped(Vector3.ONE * 0.1)]))
			for p in m0.pieces:
				if r0["nodes"][int(p["id"])]["landings"].is_empty():
					continue
				var pr := past_for(r0, int(p["id"]), float(p["params"].get("gap", 3.0)))
				print("  %-8s lands %s" % [p["type"], "%.2f m past the knuckle, %s" % [pr["past"], pr["kind"]] if not pr.is_empty() else "nowhere"])
				if pr.is_empty() or pr["kind"] != "clean":
					bad += 1
		var n_lips := 0
		for p in m0.pieces:
			if p["type"] in ["double", "drop_deck"]:
				n_lips += 1
		for li in (n_lips if vonly == "" else 0):
			for k in SLOPPY:
				if only != "" and not ("%d:%s" % [li + 1, str(k)]) in only.split(","):
					continue
				var rk := await ride(m0, 0.0, 1.0, 6.0, k, li)
				bad += 0 if rk["status"] == "finished" and rk["reached_end"] else 1
				print("sloppy: jump %d at %+d%% speed: %s%s %s  lips %s  touchdowns %s" % [li + 1, roundi((k - 1.0) * 100.0), rk["status"], "" if rk["reached_end"] else " (stopped at %s)" % rk["stop_at"].snapped(Vector3.ONE * 0.1), rk["why"],
					rk["lips"].map(func(x): return roundi(x["kmh"])), rk["td"].filter(func(t): return t["lip_speed"] > 0.0).map(func(t): return t["kind"])])
		print("RESULT: %s" % ("OK" if bad == 0 else "FAILED"))
		quit(0 if bad == 0 else 1)
		return
	for i in line.size():
		var e: Dictionary = line[i]
		if not e["k"] in ["double", "drop"] or e.get("fixed", false):
			continue         # "fixed": set by hand (each ride checked to land on the slope)
		var target := target_for(e)
		var win := window_for(e)
		var lo := -1.0          # a gap known to land too far down (needs to be longer)
		var hi := -1.0          # a gap known to land too close (needs to be shorter)
		for it in 14:
			var m := layout()
			var pasts: Array = []
			var all_clean := true
			var missing := false
			var kmh := 0.0
			for v in VARIANTS:
				var r := await ride(m, v[0], v[1], v[2])
				var p := past_for(r, int(e["id"]), float(e["gap"]))
				if p.is_empty():
					missing = true
					print("   %s: no touchdown on its landing with start %+.1f pedal %.2f pop %.1f (%s)" % [e["name"], v[0], v[1], v[2], r["status"]])
					break
				pasts.append(p["past"])
				kmh = maxf(kmh, p["kmh"])
				all_clean = all_clean and p["kind"] == "clean" and p["past"] >= win.x and p["past"] <= win.y
			if missing:
				break
			var mean := 0.0
			for q in pasts:
				mean += q
			mean /= pasts.size()
			print("%-12s gap %5.2f  lands %s m past the knuckle (window %.1f-%.1f, aim %.1f)  lip up to %.0f km/h%s" % [e["name"], e["gap"],
				", ".join(pasts.map(func(q): return "%.1f" % q)), win.x, win.y, target, kmh, "  OK" if all_clean else ""])
			if all_clean:
				break
			if mean > target:
				lo = e["gap"]
			else:
				hi = e["gap"]
			if lo > 0.0 and hi > 0.0:
				e["gap"] = (lo + hi) * 0.5            # bracketed: bisect
			else:
				e["gap"] = clampf(e["gap"] + (mean - target) * 0.5, e["gap"] * 0.7, e["gap"] * 1.3)   # small steps: no runaway
	var mf := layout()
	var rf := await ride(mf)
	print("final: ", rf["status"], " ", rf["td"].map(func(x): return "%s@%.0fkmh" % [x["kind"], x["lip_speed"]]))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/builder_maps"))
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(mf.to_dict()))
	f.close()
	var rep := FileAccess.open("res://../design/slopestyle_tune.json", FileAccess.WRITE)
	if rep:
		rep.store_string(JSON.stringify(line.map(func(e): return e.duplicate()), "  "))
		rep.close()
	quit()
