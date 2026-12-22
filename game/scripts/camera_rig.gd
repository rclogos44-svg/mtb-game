extends Node3D
## Follow camera. C cycles: chase (behind), side (watch the suspension work),
## orbit (right-drag / right stick to look around). Mouse wheel zooms.

@export var target_path: NodePath

enum Mode { CHASE, SIDE, ORBIT, HELMET }
var mode := Mode.CHASE
var cam: Camera3D
var target: Node3D
var yaw := 0.0
var pitch := -0.18
var dist := 4.3
var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _heading := Vector3.FORWARD
var _last_center := Vector3.ZERO
var _occl := 100.0          ## how far out the camera can sit before the ground's in the way


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.near = 0.05
	add_child(cam)
	cam.current = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	target = get_node_or_null(target_path)
	if target:
		_pos = target.global_position + Vector3(0, 1.6, 3.4)
		_look = target.global_position


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= e.relative.x * 0.006
		pitch = clampf(pitch - e.relative.y * 0.005, -1.2, 0.5)
		if mode == Mode.CHASE:
			mode = Mode.ORBIT
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = maxf(1.4, dist * 0.9)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = minf(12.0, dist * 1.1)
	if e.is_action_pressed("camera"):
		mode = (mode + 1) % 4 as Mode
		yaw = 0.0
	if e.is_action_pressed("slowmo"):
		Engine.time_scale = 0.25 if Engine.time_scale > 0.5 else 1.0


func _process(dt: float) -> void:
	if target == null:
		target = get_node_or_null(target_path)
		if target == null:
			return
	var first: bool = mode == Mode.HELMET and target is Bike and not target.bailed
	var speed: float = target.linear_velocity.length() if target is Bike else 0.0
	cam.fov = lerpf(cam.fov,(78.0 if first else 60.0)+minf(12.0,speed*0.56),1.0-exp(-4*dt))
	cam.set_cull_mask_value(19,not first)
	if first:
		var vis = target.get_node_or_null("Visual")
		if vis and vis.skel and vis.head_bone >= 0:
			var head: Vector3 = vis.skel.global_transform*vis.skel.get_bone_global_pose(vis.head_bone).origin
			cam.global_transform = Transform3D(target.global_basis*Basis(Vector3.RIGHT,-0.23),head+target.global_basis*Vector3(0,0.10,-0.145))
			return
	var t := target.global_transform
	var fwd := -t.basis.z
	fwd.y = 0.0
	# in the air follow the direction of travel, not where the bike points,
	# so a 360 spins in front of the camera instead of swinging it round
	if target is Bike and not (target.rear.contact or target.front.contact):
		var hv: Vector3 = target.linear_velocity
		hv.y = 0.0
		if hv.length() > 1.5:
			fwd = hv
	if fwd.length() > 0.1:
		# ease toward the new heading (lerp + normalise: slerp between two almost
		# equal directions builds a slightly non-unit axis and errors every frame)
		var nh := _heading.lerp(fwd.normalized(), 1.0 - exp(-3.0 * dt))
		if nh.length() > 0.01:
			_heading = nh.normalized()
	# follow the centre of mass, not the bike's origin (under the bottom
	# bracket): in a flip the origin swings round a 1 m circle, the centre of
	# mass just flies a smooth arc, so the camera stays steady
	var center := t.origin + Vector3(0, 0.85, 0)
	if target.has_method("focus_point"):
		center = target.focus_point() + Vector3(0, -0.15, 0)
	elif target is RigidBody3D:
		center = t * (target as RigidBody3D).center_of_mass + Vector3(0, -0.15, 0)
	# teleported (a reset, or off to another map): cut straight there
	if center.distance_to(_last_center) > 25.0:
		if fwd.length() > 0.1:
			_heading = fwd.normalized()
		_look = center
		_pos = center - _heading * dist + Vector3.UP * 1.5
		_occl = 100.0
	_last_center = center
	var desired: Vector3
	match mode:
		Mode.CHASE:
			var back := -_heading.rotated(Vector3.UP, yaw)
			desired = center + back * dist * cos(pitch) + Vector3.UP * (0.55 + dist * -sin(pitch))
		Mode.SIDE:
			var side := _heading.cross(Vector3.UP).normalized()
			desired = center + side * 2.4 * dist / 3.4 + Vector3.UP * 0.05 - _heading * 0.15
		Mode.ORBIT:
			var dir := Vector3.BACK.rotated(Vector3.RIGHT, pitch).rotated(Vector3.UP, yaw)
			desired = center + dir * dist
	var k := 1.0 - exp(-(10.0 if mode == Mode.SIDE else 6.0) * dt)
	_pos = _pos.lerp(desired, k)
	_look = _look.lerp(center, 1.0 - exp(-14.0 * dt))
	_pos.y = maxf(_pos.y, center.y - 1.2)      # (the ground check below keeps it out of hills)
	# don't let the ground get between the camera and the rider. Trees, rocks
	# and the rider's own limbs are ignored (ducking in and out behind every
	# trunk made the view jump about), and the camera eases in and back out
	# rather than snapping.
	var want_d := center.distance_to(_pos)
	var space := get_world_3d().direct_space_state
	if space and want_d > 0.01:
		var q := PhysicsRayQueryParameters3D.create(center, _pos)
		var ex: Array[RID] = []
		if target is CollisionObject3D:
			ex.append((target as CollisionObject3D).get_rid())
		for n in get_tree().get_nodes_in_group("camera_ignore"):
			if n is CollisionObject3D:
				ex.append((n as CollisionObject3D).get_rid())
		q.exclude = ex
		q.collision_mask = 1
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			want_d = maxf(center.distance_to(hit.position) - 0.3, 0.8)
	_occl = want_d if want_d < _occl else lerpf(_occl, want_d, 1.0 - exp(-3.0 * dt))
	cam.global_position = center + (_pos - center).normalized() * minf(_occl, center.distance_to(_pos))
	cam.look_at(_look, Vector3.UP)
