extends SceneTree
## Berms must work: the ghost (the real bike) rides a lone berm at several
## speeds and comes out the other side heading the new way, without crashing.
##   godot --headless --path game --fixed-fps 120 -s tests/berm_ride_test.gd

var fails := 0


func check(n: String, ok: bool, d := "") -> void:
	print(("PASS " if ok else "FAIL ") + n + "  " + d)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func ride(type: String, turn: float, kmh: float, R := 12.0, height := 2.0, pedal := 0.35) -> Dictionary:
	var plot := Node3D.new()
	plot.position = Vector3(0, 0, 4000)
	root.add_child(plot)
	var m := BuilderMap.new_plot(140.0, 160.0, 0.08)
	var start := Vector2(50, 50)
	var sgn := signf(turn)
	var a1 := deg_to_rad(absf(turn))
	var pts: Array = [Vector2(50, 15), Vector2(50, 30), Vector2(50, 45), start]
	for k in range(1, 13):
		var a := a1 * k / 12.0
		pts.append(start + Vector2(sgn * R * (1.0 - cos(a)), R * sin(a)))
	var exit_dir := Vector2(sgn * sin(a1), cos(a1))
	var end: Vector2 = pts[-1]
	for k in range(1, 6):
		pts.append(end + exit_dir * 5.0 * k)
	var path := {"pts": pts, "width": 4.0, "bank": false, "max_bank": 0.0}
	m.paths.append(path)
	m.pieces.append({"type": type, "pos": Vector3(start.x, 0, start.y), "yaw": 0.0,
		"params": {"radius": R, "turn": turn, "height": height}, "id": m.next_id()})
	var t := BuilderTerrain.new()
	plot.add_child(t)
	t.bind(m)
	for p in m.pieces:
		plot.add_child(PieceFactory.build(p, m, t.ground_at))
	var g := BuilderGhost.new()
	plot.add_child(g)
	var from := Vector3(50, t.ground_at(50, 22) + 0.05, 22)
	g.start(Transform3D(Basis(Vector3.UP, PI), from), path, [], [], kmh / 3.6, pedal)
	var f := 0
	var air := 0.0
	var longest := 0.0
	while g.running and f < 20000:
		await physics_frame
		f += 1
		if f > 120 and g.bike and not (g.bike.rear.contact or g.bike.front.contact):   # after it has settled
			air += 1.0 / 120.0
			longest = maxf(longest, air)
		else:
			air = 0.0
	var out := {"status": g.status, "why": g.bike.bail_reason if g.bike else "", "air": longest}
	if g.bike:
		var hv := g.bike.linear_velocity
		var head := Vector2(hv.x, hv.z).normalized()
		out["heading_err"] = rad_to_deg(head.angle_to(exit_dir)) if hv.length() > 0.5 else 999.0
		var pos: Vector3 = plot.to_local(g.bike.global_position)
		out["off_end"] = Vector2(pos.x, pos.z).distance_to(pts[-1])
		out["kmh"] = hv.length() * 3.6
	g.stop()
	plot.free()
	await process_frame
	return out


func _run() -> void:
	for type in ["berm", "wood_berm"]:
		for turn in [90.0, -90.0]:
			for kmh in [20.0, 30.0, 40.0]:
				var r := await ride(type, turn, kmh)
				var ok: bool = r["status"] == "finished" and absf(float(r.get("heading_err", 999.0))) < 25.0 and float(r.get("off_end", 99.0)) < 3.0
				check("%s turning %+d° at %d km/h comes out the right way" % [type, turn, kmh], ok,
					"%s %s heading off %.0f° end off %.1f m out at %.0f km/h" % [r["status"], r["why"], float(r.get("heading_err", 999.0)),
						float(r.get("off_end", 99.0)), float(r.get("kmh", 0.0))])
	# a short, fast berm (like the slopestyle's): no launching off the wall as it builds or dies
	for type in ["berm", "wood_berm"]:
		for turn in [35.0, -35.0]:
			var r := await ride(type, turn, 45.0, 15.0, 2.6, 1.0)
			var ok: bool = r["status"] == "finished" and float(r.get("air", 99.0)) < 0.06
			check("%s turning %+d° at 45 km/h stays on the ground" % [type, turn], ok,
				"%s %s longest air %.2f s" % [r["status"], r["why"], float(r.get("air", 99.0))])
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)
