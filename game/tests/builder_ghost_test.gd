extends SceneTree
## The ghost rider: honest, quiet without a marker, restores time, debounced.
##   godot --headless --path game --fixed-fps 120 -s tests/builder_ghost_test.gd

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + detail)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


## A plot with a double, a drop deck and a hip on one straight line.
func make_plot(gap := 3.0) -> Dictionary:
	var plot := Node3D.new()
	plot.name = "Plot"
	plot.position = Vector3(0, 0, 4000)
	root.add_child(plot)
	var m := BuilderMap.new_plot(100.0, 200.0, 0.04)
	var t := BuilderTerrain.new()
	plot.add_child(t)
	t.bind(m)
	var lips: Array = []
	var lands: Array = []
	var specs := [
		{"type": "double", "pos": Vector3(50, 0, 30), "yaw": 0.0, "params": {"height": 1.4, "angle": 38.0, "gap": gap, "land_height": 1.3}},
		{"type": "drop_deck", "pos": Vector3(50, 0, 65), "yaw": 0.0, "params": {"height": 1.2, "length": 3.0}},
		{"type": "hip", "pos": Vector3(50, 0, 95), "yaw": 0.0, "params": {"height": 1.3, "angle": 38.0, "gap": 2.5, "turn": 20.0}},
	]
	for s in specs:
		s["id"] = m.next_id()
		var n := PieceFactory.build(s, m)
		plot.add_child(n)
		lips.append_array(n.get_meta("lips"))
		lands.append_array(n.get_meta("landings"))
	var y := m.height_at(50, 8)
	var from := Transform3D(Basis(Vector3.UP, PI), Vector3(50, y + 0.05, 8))   # facing +z (bike forward is -z)
	var path := {"pts": [Vector2(50, 8), Vector2(50, 100), Vector2(54, 140)], "width": 3.0}
	return {"plot": plot, "map": m, "lips": lips, "lands": lands, "from": from, "path": path}


func _run() -> void:
	await physics_frame
	var P := make_plot()
	var plot: Node3D = P["plot"]
	var g := BuilderGhost.new()
	plot.add_child(g)

	# ---- no marker
	g.start(null, {}, [], [])
	await physics_frame
	check("ghost without a marker does nothing", g.status == "no marker" and not g.running and g.bike == null)

	# ---- honesty
	g.start(P["from"], P["path"], P["lips"], P["lands"])
	var frames := 0
	while g.running and frames < 20000:
		await process_frame
		frames += 1
	var ghost_td: Array = g.touchdowns.duplicate()
	var restored := Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 120
	print("ghost: ", g.status, " ", ghost_td.map(func(t): return "%s %s %.0fkmh" % [t["kind"], t["pos"], t["lip_speed"]]))

	var pxf: Transform3D = plot.global_transform
	var path_g := PackedVector3Array()
	for q in BuilderPaths.sample(P["path"]):
		path_g.append(pxf * q)
	var lips_g: Array = P["lips"].map(func(l): return {"pos": pxf * Vector3(l["pos"]), "dir": l["dir"]})
	var xf: Transform3D = pxf * Transform3D(P["from"])
	var b := Main.make_bike(xf)
	b.autopilot = BuilderGhost.make_autopilot(path_g, lips_g, xf)
	root.add_child(b)
	b.global_transform = xf
	var real_td: Array = []
	var air_t := 0.0
	var t := 0.0
	while t < 60.0 and not b.bailed:
		await physics_frame
		t += 1.0 / 120.0
		var air := not (b.rear.contact or b.front.contact)
		if air:
			air_t += 1.0 / 120.0
		else:
			if air_t > 0.0:
				var w: Bike.Wheel = b.rear if b.rear.contact else b.front
				real_td.append({"pos": pxf.affine_inverse() * w.point, "air": air_t})
			air_t = 0.0
		if real_td.size() > 0 and Vector2(b.global_position.x - path_g[-1].x, b.global_position.z - path_g[-1].z).length() < 1.5:
			break
	var worst := 0.0
	for gt in ghost_td:
		if gt["kind"] == "crash" and gt["lip_speed"] == 0.0:
			continue
		var best := INF
		for rt in real_td:
			best = minf(best, Vector3(gt["pos"]).distance_to(rt["pos"]))
		worst = maxf(worst, best)
	check("ghost honesty", ghost_td.size() >= 3 and worst <= 0.3, "%d ghost touchdowns, worst %.3f m (real %d)" % [ghost_td.size(), worst, real_td.size()])
	b.queue_free()
	check("ghost restores time scale when stopped", restored and g.status in ["finished", "crashed"],
		"ts %.1f ticks %d status %s" % [Engine.time_scale, Engine.physics_ticks_per_second, g.status])
	g.start(P["from"], P["path"], P["lips"], P["lands"])
	for i in 10:
		await process_frame
	g.stop()
	check("ghost restores time scale on stop", Engine.time_scale == 1.0 and Engine.physics_ticks_per_second == 120 and not g.running)

	# ---- debounce
	var r0 := g.restarts
	g.request_restart()
	for i in 4:
		await process_frame
	g.request_restart()
	for i in 4:
		await process_frame
	g.request_restart()
	for i in 60:
		await process_frame
	check("restart is debounced", g.restarts - r0 == 1, "restarts %d" % (g.restarts - r0))
	g.stop()
	plot.queue_free()
	await physics_frame

	# ---- a double sized far too long gets cased
	var C := make_plot(9.0)
	var g2 := BuilderGhost.new()
	C["plot"].add_child(g2)
	g2.start(C["from"], C["path"], C["lips"], C["lands"])
	frames = 0
	while g2.running and frames < 20000:
		await process_frame
		frames += 1
	var first: Dictionary = g2.touchdowns[0] if g2.touchdowns.size() > 0 else {}
	check("ghost reports a cased double as short", first.get("kind", "") in ["short", "crash"] and first.get("lip_speed", 0.0) > 0.0,
		str(g2.touchdowns.map(func(x): return x["kind"])))
	g2.stop()
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)
