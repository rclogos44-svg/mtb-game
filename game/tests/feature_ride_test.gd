extends SceneTree
## Ride-on features must not throw you before their lip: the ghost (the real
## bike) rides a lone wooden drop deck fast and must leave the ground only
## at the deck's edge.
##   godot --headless --path game --fixed-fps 120 -s tests/feature_ride_test.gd

var fails := 0


func check(n: String, ok: bool, d := "") -> void:
	print(("PASS " if ok else "FAIL ") + n + "  " + d)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


## First take-off along +z after the start (plot z), and the lip's z.
func ride_deck(h: float, kmh: float) -> Dictionary:
	var plot := Node3D.new()
	plot.position = Vector3(0, 0, 4000)
	root.add_child(plot)
	var m := BuilderMap.new_plot(100.0, 160.0, 0.12)
	var path := {"pts": [Vector2(50, 10), Vector2(50, 140)], "width": 4.0, "bank": false, "max_bank": 0.0}
	m.paths.append(path)
	m.pieces.append({"type": "drop_deck", "pos": Vector3(50, 0, 40), "yaw": 0.0, "params": {"height": h, "length": 5.0, "width": 3.0}, "id": m.next_id()})
	var t := BuilderTerrain.new()
	plot.add_child(t)
	t.bind(m)
	var lip_z := 0.0
	for p in m.pieces:
		var n := PieceFactory.build(p, m, t.ground_at)
		plot.add_child(n)
		lip_z = Vector3(n.get_meta("lips")[0]["pos"]).z
	var g := BuilderGhost.new()
	plot.add_child(g)
	g.start(Transform3D(Basis(Vector3.UP, PI), Vector3(50, t.ground_at(50, 14) + 0.05, 14)), path, [], [], kmh / 3.6, 0.0)
	var f := 0
	var first := INF
	var air := 0.0
	var air_from := 0.0
	while g.running and f < 6000:
		await physics_frame
		f += 1
		if f > 120 and g.bike and not (g.bike.rear.contact or g.bike.front.contact):
			if air == 0.0:
				air_from = plot.to_local(g.bike.global_position).z
			air += 1.0 / 120.0
			if air >= 0.1:                # really off the ground, not a suspension flicker
				first = air_from
				break
		else:
			air = 0.0
	g.stop()
	plot.free()
	await process_frame
	return {"first": first, "lip": lip_z}


func _run() -> void:
	for h in [3.5, 4.5]:
		for kmh in [35.0, 45.0, 52.0]:
			var r := await ride_deck(h, kmh)
			check("%.1f m drop deck at %d km/h: only leaves the ground at its edge" % [h, kmh],
				float(r["first"]) > float(r["lip"]) - 1.5, "first air at z %.1f, lip at z %.1f" % [r["first"], r["lip"]])
	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)
