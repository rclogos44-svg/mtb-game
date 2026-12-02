class_name BikeRider
extends Node3D
## A stylized bike and rider built from ModelBuilder parts and driven by
## BikeMotion: wheels roll with `speed`, cranks turn with the wheels (gear
## ratio from bike_rider.json), feet stay on the pedals (two-bone legs),
## hands on the grips, and the whole bike leans into turns (`yaw_rate`).
## Forward is -Z, up is +Y; origin on the ground under the bottom bracket.

const SPEC_PATH := "res://addons/claude_engine/bike_rider.json"

var speed := 0.0            ## m/s along -Z
var yaw_rate := 0.0         ## rad/s, + turns left
var wheel_angle := 0.0      ## 0..TAU
var crank_angle := 0.0      ## grows without wrapping, like a real crank count
var lean := 0.0             ## rad, + leans left
var wheel_radius := 0.34

var spec: Dictionary
var pts := {}
var _lean_node: Node3D
var _wheels: Array[Node3D] = []
var _cranks: Node3D
var _pedals := {}           ## side -> MeshInstance3D
var _legs := {}             ## side -> [thigh, shin, shoe]
var _arms := {}             ## side -> [upper, fore]
var _foot_err := 0.0


func _init() -> void:
	spec = JSON.parse_string(FileAccess.get_file_as_string(SPEC_PATH))
	wheel_radius = float(spec["wheel_radius"])
	for k in spec["points"]:
		var a: Array = spec["points"][k]
		pts[k] = Vector3(a[0], a[1], a[2])
	pts["grip_l"] = ModelBuilder.mirror(pts["grip_r"])
	pts["hip_l"] = ModelBuilder.mirror(pts["hip_r"])
	pts["shoulder_l"] = ModelBuilder.mirror(pts["shoulder_r"])
	pts["hip_c"] = Vector3(0, pts["hip_r"].y, pts["hip_r"].z)
	_build()
	step(0.0)


func col(part: String) -> Color:
	return Color(String(spec["colors"][part]))


func _build() -> void:
	_lean_node = Node3D.new()
	_lean_node.name = "Lean"
	add_child(_lean_node)
	var L := _lean_node
	for t in spec["tubes"]:
		var a: Vector3 = pts[t["from"]]
		var b: Vector3 = pts[t["to"]]
		var side := float(t.get("side", 0.0))
		if side > 0.0:
			for s in [1.0, -1.0]:
				var tb := ModelBuilder.tube(a + Vector3(side * s * (0.3 if t["from"] == "bb" or t["from"] == "seat_top" else 1.0), 0, 0),
					b + Vector3(side * s, 0, 0), float(t["r"]), col(t["part"]))
				tb.name = String(t["name"]).trim_suffix("R") + ("R" if s > 0.0 else "L")
				L.add_child(tb)
		else:
			var tb := ModelBuilder.tube(a, b, float(t["r"]), col(t["part"]))
			tb.name = t["name"]
			L.add_child(tb)
	var saddle := ModelBuilder.box(pts["saddle"] + Vector3(0, 0.02, 0), Vector3(0.14, 0.05, 0.26), col("metal"))
	saddle.name = "Saddle"
	L.add_child(saddle)
	for w in [["RearWheel", "rear_axle"], ["FrontWheel", "front_axle"]]:
		var n := Node3D.new()
		n.name = w[0]
		n.position = pts[w[1]]
		n.add_child(ModelBuilder.wheel(wheel_radius, col("tyre")))
		L.add_child(n)
		_wheels.append(n)
	_cranks = Node3D.new()
	_cranks.name = "Cranks"
	_cranks.position = pts["bb"]
	var cr := float(spec["crank"])
	_cranks.add_child(ModelBuilder.tube(Vector3(0.1, 0, 0), Vector3(0.1, cr, 0), 0.012, col("metal")))
	_cranks.add_child(ModelBuilder.tube(Vector3(-0.1, 0, 0), Vector3(-0.1, -cr, 0), 0.012, col("metal")))
	_cranks.add_child(ModelBuilder.tube(Vector3(-0.06, 0, 0), Vector3(0.06, 0, 0), 0.08, col("metal")))   # chainring
	L.add_child(_cranks)
	for s in [1.0, -1.0]:
		var tag := "R" if s > 0.0 else "L"
		var p := ModelBuilder.box(Vector3.ZERO, Vector3(0.09, 0.02, 0.09), col("metal"))
		p.name = "Pedal" + tag
		L.add_child(p)
		_pedals[s] = p
		var thigh := ModelBuilder.tube(Vector3.ZERO, Vector3.UP, 0.065, col("shorts"))
		thigh.name = "Thigh" + tag
		var shin := ModelBuilder.tube(Vector3.ZERO, Vector3.UP, 0.05, col("skin"))
		shin.name = "Shin" + tag
		var shoe := ModelBuilder.box(Vector3.ZERO, Vector3(0.1, 0.07, 0.27), col("shoe"))
		shoe.name = "Foot" + tag
		for n in [thigh, shin, shoe]:
			L.add_child(n)
		_legs[s] = [thigh, shin, shoe]
		var up := ModelBuilder.tube(Vector3.ZERO, Vector3.UP, 0.045, col("shirt"))
		up.name = "UpperArm" + tag
		var fo := ModelBuilder.tube(Vector3.ZERO, Vector3.UP, 0.038, col("skin"))
		fo.name = "Forearm" + tag
		var hand := ModelBuilder.ball(pts["grip_" + tag.to_lower()], 0.045, col("skin"))
		hand.name = "Hand" + tag
		for n in [up, fo, hand]:
			L.add_child(n)
		_arms[s] = [up, fo]
		ModelBuilder.attach_point(L, "grip_" + tag.to_lower(), pts["grip_" + tag.to_lower()])
	var hips := ModelBuilder.box(pts["hip_c"], Vector3(0.3, 0.16, 0.22), col("shorts"))
	hips.name = "Hips"
	L.add_child(hips)
	var head := ModelBuilder.ball(pts["head"], 0.11, col("skin"))
	head.name = "Head"
	L.add_child(head)
	var helmet := ModelBuilder.ball(pts["head"] + Vector3(0, 0.035, 0.01), 0.125, col("helmet"))
	helmet.scale = Vector3(1.0, 0.8, 1.15)
	helmet.name = "Helmet"
	L.add_child(helmet)
	ModelBuilder.attach_point(L, "bb", pts["bb"])
	ModelBuilder.attach_point(L, "saddle", pts["saddle"])


## Advance the animation by `delta` seconds at the current speed and turn.
func step(delta: float) -> void:
	var dturn := speed * delta / wheel_radius if wheel_radius > 0.0 and is_finite(speed * delta) else 0.0
	wheel_angle = BikeMotion.wheel_angle(wheel_angle, speed, wheel_radius, delta)
	crank_angle += dturn * float(spec["gear_ratio"])
	lean = BikeMotion.lean_angle(speed, yaw_rate)
	_lean_node.rotation.z = lean
	for w in _wheels:
		w.rotation.x = -wheel_angle
	_cranks.rotation.x = -crank_angle
	var cr := float(spec["crank"])
	_foot_err = 0.0
	for s in [1.0, -1.0]:
		var tag := "r" if s > 0.0 else "l"
		var pedal := BikeMotion.pedal_position(pts["bb"], cr, crank_angle, s)
		_pedals[s].position = pedal
		var hip: Vector3 = pts["hip_" + tag]
		var knee := BikeMotion.solve_knee(hip, pedal, float(spec["thigh"]), float(spec["shin"]), Vector3.FORWARD)
		var shin_len := float(spec["shin"])
		var foot := knee + (pedal - knee).normalized() * shin_len
		_foot_err = maxf(_foot_err, foot.distance_to(pedal))
		var leg: Array = _legs[s]
		ModelBuilder.place_tube(leg[0], hip, knee)
		ModelBuilder.place_tube(leg[1], knee, foot)
		leg[2].position = foot + Vector3(0, 0.03, -0.03)
		var grip: Vector3 = pts["grip_" + tag]
		var sh: Vector3 = pts["shoulder_" + tag]
		var elbow := BikeMotion.solve_knee(sh, grip, float(spec["upper_arm"]), float(spec["forearm"]), Vector3(s * 0.6, -0.2, 1.0))
		ModelBuilder.place_tube(_arms[s][0], sh, elbow)
		ModelBuilder.place_tube(_arms[s][1], elbow, grip)


## Seconds for one full crank turn at the current speed (a seamless loop).
func loop_period() -> float:
	var s := absf(speed) if absf(speed) > 0.01 else 6.0
	return TAU / float(spec["gear_ratio"]) * wheel_radius / s


## Largest distance between a foot and its pedal after the last step (m).
func foot_error() -> float:
	return _foot_err
