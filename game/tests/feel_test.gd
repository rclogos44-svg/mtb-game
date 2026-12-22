extends SceneTree
## Riding-feel checks: air spin speed, sideways landings that slide, the
## landing assist, and pumping.
##   godot --headless --path game --fixed-fps 120 -s tests/feel_test.gd
## Ground used: flat open ground on the base at x -80 (no features there).

var bike: Bike
var fails := 0
var cmd := {}
var only := ""


func check(name: String, ok: bool, detail: String) -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + detail)
	if not ok:
		fails += 1


func pilot(_b, _t: float) -> Dictionary:
	return cmd


func _initialize() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	only = OS.get_environment("ONLY")
	_run.call_deferred(main)


func ticks(sec: float) -> int:
	return int(sec * Engine.physics_ticks_per_second)


func launch(pos: Vector3, vel: Vector3, yaw := 0.0) -> void:
	cmd = {}
	bike.reset_bike(Transform3D(Basis(Vector3.UP, yaw), pos))
	await physics_frame
	await physics_frame
	bike.linear_velocity = vel


func want(name: String) -> bool:
	return only == "" or name.contains(only)


func _run(main) -> void:
	await physics_frame
	bike = main.bike
	bike.autopilot = pilot

	# --- spin: straight off the lip it's full speed, started late it's slow
	if want("spin"):
		var peak := {}
		for start in [0.0, 0.5]:
			await launch(Vector3(-80, 6.0, 150), Vector3(0, 7.0, -10.0))
			var top := 0.0
			for i in ticks(1.3):
				var t := float(i) / Engine.physics_ticks_per_second
				cmd = {"steer": 1.0} if t >= start else {}
				await physics_frame
				if bike.rear.contact or bike.front.contact:
					break
				top = maxf(top, absf(bike.angular_velocity.y))
			peak[start] = top
		check("spin straight off the lip is full speed", peak[0.0] > 3.0, "%.2f rad/s" % peak[0.0])
		check("spin started late in the air is much slower", peak[0.5] < 0.45 * peak[0.0], "%.2f rad/s (vs %.2f)" % [peak[0.5], peak[0.0]])

	# --- sideways landing: slides like a drift and straightens out, no crash
	if want("slide"):
		for yaw_deg in [55.0, 70.0, 85.0]:
			# heading turned yaw_deg away from where it's travelling (-z)
			await launch(Vector3(-80, 1.6, 150), Vector3(0, 0, -9.0), deg_to_rad(yaw_deg))
			var skid := 0
			var landed := false
			for i in ticks(2.5):
				await physics_frame
				landed = landed or bike.rear.contact
				if bike.rear.skid or bike.front.skid:
					skid += 1
			var fwd := -bike.global_transform.basis.z
			var v := bike.linear_velocity
			var off := rad_to_deg(Vector2(fwd.x, fwd.z).angle_to(Vector2(v.x, v.z))) if v.length() > 1.0 else 0.0
			check("lands %.0f deg sideways: slides and rides away" % yaw_deg,
				landed and not bike.bailed and skid > ticks(0.1) and v.length() > 3.0 and absf(off) < 20.0,
				"bailed %s (%s), slid %.2f s, %.1f km/h after, heading %.0f deg off" % [bike.bailed, bike.bail_reason, float(skid) / Engine.physics_ticks_per_second, v.length() * 3.6, off])

	# --- breaking traction on the ground: full brake + hard steer at speed
	# locks the rear and swings it out (a skid turn); let go and it rides away
	if want("drift"):
		await launch(Vector3(-80, 0.05, 150), Vector3(0, 0, -11.0))
		for i in ticks(0.4): await physics_frame
		var skid := 0
		var top_slip := 0.0
		var yaw0 := bike.global_rotation.y
		for i in ticks(2.5):
			cmd = {"brake": 1.0, "steer": 1.0} if i < ticks(0.7) else {}
			await physics_frame
			top_slip = maxf(top_slip, absf(bike.slip_angle))
			if bike.rear.skid:
				skid += 1
		var up := bike.global_transform.basis.y.y
		check("skid turn: the back steps out and slides, then rides away",
			not bike.bailed and skid > ticks(0.2) and top_slip > deg_to_rad(18.0) and up > 0.9 and not bike.sliding,
			"bailed %s (%s), rear slid %.2f s, biggest slip %.0f deg, turned %.0f deg, %.1f km/h after" % [bike.bailed, bike.bail_reason,
			float(skid) / Engine.physics_ticks_per_second, rad_to_deg(top_slip), rad_to_deg(absf(wrapf(bike.global_rotation.y - yaw0, -PI, PI))), bike.linear_velocity.length() * 3.6])
		# a normal hard stop in a straight line stays a normal stop
		await launch(Vector3(-80, 0.05, 150), Vector3(0, 0, -11.0))
		for i in ticks(0.4): await physics_frame
		var top2 := 0.0
		for i in ticks(1.0):
			cmd = {"brake": 1.0}
			await physics_frame
			top2 = maxf(top2, absf(bike.slip_angle))
		check("braking straight doesn't skid sideways", top2 < deg_to_rad(5.0), "biggest slip %.1f deg" % rad_to_deg(top2))

	# --- landing assist: overshooting a straight landing is nudged back onto
	# the slope, only a little; over plain flat ground it does nothing
	if want("assist"):
		var ramp := _landing_ramp(Vector3(-110, 0, 120), 3.0, deg_to_rad(35.0))
		var td := {}
		for on in [false, true]:
			bike.landing_assist = on
			# aimed to come down ~1.5 m past the foot of the landing
			await launch(Vector3(-110, 5.2, 126.0), Vector3(0, 3.0, -9.0))
			var top_acc := 0.0
			var v_prev := bike.linear_velocity
			for i in ticks(3.0):
				await physics_frame
				if bike.rear.contact or bike.front.contact:
					break
				var a := (bike.linear_velocity - v_prev) * Engine.physics_ticks_per_second
				top_acc = maxf(top_acc, Vector2(a.x, a.z).length())
				v_prev = bike.linear_velocity
			td[on] = [bike.global_position.z, top_acc]
		var foot_z := 120.0 - 3.0 / tan(deg_to_rad(35.0))
		var shift: float = td[true][0] - td[false][0]
		check("landing assist pulls an overshoot back toward the landing, a little", shift > 0.25 and shift < 1.6,
			"touchdown %.2f m past the foot without, %.2f m with (moved %.2f m)" % [foot_z - td[false][0], foot_z - td[true][0], shift])
		check("landing assist is gentle", td[true][1] < 1.6, "biggest sideways push %.2f m/s^2" % td[true][1])
		ramp.queue_free()
		await physics_frame
		for on in [false, true]:
			bike.landing_assist = on
			await launch(Vector3(-110, 5.2, 126.0), Vector3(0, 3.0, -9.0))
			for i in ticks(3.0):
				await physics_frame
				if bike.rear.contact or bike.front.contact:
					break
			td[on] = bike.global_position.z
		check("landing assist does nothing over flat ground", absf(td[true] - td[false]) < 0.05, "moved %.3f m" % (td[true] - td[false]))
		bike.landing_assist = true

	# --- pumping: pushing into the backside of rollers gains speed; doing
	# nothing (or pushing at the wrong time) doesn't
	if want("pump"):
		var rollers := _rollers(Vector3(-140, 0, 150), 6, 0.45, 4.5)
		var end_v := {}
		for mode in ["coast", "pump", "wrong"]:
			await launch(Vector3(-140, 0.05, 152.0), Vector3(0, 0, -5.0))
			for i in ticks(5.0):
				var n := (bike.rear.normal + bike.front.normal).normalized()
				var fwd := -bike.global_transform.basis.z
				var falling := n.dot(fwd) > 0.03          # ground falls away ahead: backside
				var rising := n.dot(fwd) < -0.03
				match mode:
					"coast": cmd = {}
					"pump": cmd = {"pump": 1.0 if falling else 0.0}
					"wrong": cmd = {"pump": 1.0 if rising else 0.0}
				await physics_frame
				if bike.global_position.z < 150.0 - 6 * 4.5:
					break
			end_v[mode] = bike.linear_velocity.length()
		check("pumping the backsides gains speed", end_v["pump"] > end_v["coast"] + 1.0,
			"%.1f km/h pumping vs %.1f coasting" % [end_v["pump"] * 3.6, end_v["coast"] * 3.6])
		check("pumping at the wrong time loses speed", end_v["wrong"] < end_v["coast"],
			"%.1f km/h pumping the faces vs %.1f coasting" % [end_v["wrong"] * 3.6, end_v["coast"] * 3.6])
		check("no free speed from coasting rollers", end_v["coast"] < 5.0 + 0.3,
			"%.1f km/h in, %.1f out" % [5.0 * 3.6, end_v["coast"] * 3.6])
		rollers.queue_free()

	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)


## A deck at height h ending at z = z_top, then a straight landing slope down to the flat (bike rides -z).
func _landing_ramp(at: Vector3, h: float, ang: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	root.add_child(body)
	var run := h / tan(ang)
	var slope_len := h / sin(ang)
	var n := Vector3(0, cos(ang), -sin(ang))      # faces up and forward (-z): falls away ahead
	var mid := at + Vector3(0, h * 0.5, -run * 0.5)
	_box(body, Vector3(6, 1, slope_len), Transform3D(Basis(Vector3.RIGHT, -ang), mid - n * 0.5))
	_box(body, Vector3(6, h, 6), Transform3D(Basis(), at + Vector3(0, h * 0.5, 3.0)))
	return body


func _rollers(at: Vector3, count: int, h: float, wl: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	root.add_child(body)
	var pts := PackedVector3Array()
	var steps := count * 16
	for i in steps + 1:
		var z := -wl * count * float(i) / steps
		var y := h * 0.5 * (1.0 - cos(TAU * z / wl))
		pts.append(Vector3(0, y, z))
	var faces := PackedVector3Array()
	for i in steps:
		var a := pts[i]
		var b := pts[i + 1]
		for q in [[a + Vector3(-3, 0, 0), b + Vector3(-3, 0, 0), b + Vector3(3, 0, 0)], [a + Vector3(-3, 0, 0), b + Vector3(3, 0, 0), a + Vector3(3, 0, 0)]]:
			faces.append(q[0]); faces.append(q[2]); faces.append(q[1])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	body.global_position = at
	return body


func _box(body: StaticBody3D, size: Vector3, xf: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.transform = xf
	body.add_child(cs)
