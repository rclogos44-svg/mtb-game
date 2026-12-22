extends Main
## Legacy terrain used only by the suspension and handling regressions.
## Keep this geometry out of the playable scene and exported game.
var alpine: TrailMap
var dj: TrailMap


func _ready() -> void:
	_bind_inputs()
	_ground()
	_features()
	bike = make_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))
	add_child(bike)


func _process(_dt: float) -> void:
	pass


func get_alpine() -> TrailMap:
	if alpine == null:
		alpine = TrailMap.new()
		alpine.name = "AlpineRidge"
		add_child(alpine)
		alpine.bike = bike
	return alpine


func get_dj() -> TrailMap:
	if dj == null:
		dj = TrailMap.new()
		dj.map_id = "dj_park"
		dj.name = "DirtJumpPark"
		add_child(dj)
		dj.bike = bike
	return dj


func _ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2200, 2, 2200)
	col.shape = box
	col.position = Vector3(0, -1, 0)
	body.add_child(col)
	add_child(body)


func _dirt() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.46, 0.33, 0.22)
	m.roughness = 0.95
	return m


func _features() -> void:
	# a line of rollers straight ahead of the spawn, off to the right: smooth
	# pump-track humps (a cosine profile, no edges where they meet the ground)
	var rollers := CSGPolygon3D.new()
	var pts := PackedVector2Array()
	var n_rollers := 5
	var length := 4.6
	var height := 0.40
	var steps := 40 * n_rollers
	for k in steps + 1:
		var u := float(k) / steps * n_rollers * length
		pts.append(Vector2(u, height * 0.5 * (1.0 - cos(TAU * u / length))))
	pts.append(Vector2(n_rollers * length, -0.05))
	pts.append(Vector2(0.0, -0.05))
	rollers.polygon = pts
	rollers.depth = 3.5
	rollers.smooth_faces = true
	rollers.use_collision = true
	rollers.material = _dirt()
	rollers.rotation_degrees = Vector3(0, 90, 0)          # profile runs toward -Z
	rollers.position = Vector3(6.75, 0.0, -18.0 + length * 0.5)  # crests at z = -18, -22.6, ...
	add_child(rollers)
	# the trail: climb, rock garden descent, tabletop jump (see trail.gd)
	var trail := Node3D.new()
	trail.set_script(load("res://scripts/trail.gd"))
	trail.name = "Trail"
	add_child(trail)
	# the big slope line from the blueprint, behind the rollers (see big_line.gd)
	var big := Node3D.new()
	big.set_script(load("res://scripts/big_line.gd"))
	big.name = "BigLine"
	add_child(big)
	# kicker up onto a platform with a 0.7 m drop off the end
	var deck := CSGBox3D.new()
	deck.size = Vector3(3.5, 0.7, 6.0)
	deck.position = Vector3(-5.0, 0.35, -30.0)
	deck.use_collision = true
	deck.material = _dirt()
	add_child(deck)
	var ramp := CSGPolygon3D.new()
	ramp.polygon = PackedVector2Array([Vector2(0, 0), Vector2(4.0, 0), Vector2(4.0, 0.7)])
	ramp.depth = 3.5
	ramp.use_collision = true
	ramp.material = _dirt()
	# polygon is in XY, extruded along -Z: turn it so it climbs toward -Z
	ramp.rotation_degrees = Vector3(0, 90, 0)
	ramp.position = Vector3(-3.25, 0, -23.0)   # extrudes toward -X, under the deck
	add_child(ramp)
