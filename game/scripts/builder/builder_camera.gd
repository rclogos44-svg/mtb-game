class_name BuilderCamera
extends Camera3D
## Fly camera for Build mode: WASD move, Q/E down/up, Shift faster,
## right-drag to look, wheel to move in and out, F focuses the selection.

var yaw := 0.0
var pitch := -0.6
var speed := 14.0
var active := false
var _focus_to := Vector3.INF


func _ready() -> void:
	fov = 62.0
	near = 0.1
	far = 1500.0
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_apply()


func look_from(pos: Vector3, at: Vector3) -> void:
	global_position = pos
	var d := (at - pos).normalized()
	yaw = atan2(-d.x, -d.z)
	pitch = asin(clampf(d.y, -1.0, 1.0))
	_apply()


## Glide so `p` sits in front of the camera.
func focus(p: Vector3) -> void:
	_focus_to = p - _forward() * 14.0 + Vector3(0, 2.0, 0)


func _forward() -> Vector3:
	return -global_transform.basis.z


func _apply() -> void:
	rotation = Vector3(pitch, yaw, 0.0)


func _unhandled_input(e: InputEvent) -> void:
	if not active:
		return
	if e is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= e.relative.x * 0.005
		pitch = clampf(pitch - e.relative.y * 0.005, -1.5, 1.2)
		_apply()
	elif e is InputEventMouseButton and e.pressed and not Input.is_key_pressed(KEY_CTRL):
		var step := 3.0 * (3.0 if Input.is_key_pressed(KEY_SHIFT) else 1.0)
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			global_position += _forward() * step
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			global_position -= _forward() * step


func _process(dt: float) -> void:
	if not active:
		return
	dt = dt / maxf(Engine.time_scale, 1e-3)       # the ghost speeds up time; the camera doesn't
	if Input.is_key_pressed(KEY_CTRL):
		return
	var mv := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		mv.z -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		mv.z += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		mv.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		mv.x += 1.0
	var vert := 0.0
	if Input.is_physical_key_pressed(KEY_E):
		vert += 1.0
	if Input.is_physical_key_pressed(KEY_Q):
		vert -= 1.0
	var fast := 3.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0
	if mv != Vector3.ZERO or vert != 0.0:
		_focus_to = Vector3.INF
		var b := Basis(Vector3.UP, yaw)
		global_position += (b * mv.normalized() + Vector3(0, vert, 0)) * speed * fast * dt
	elif _focus_to != Vector3.INF:
		global_position = global_position.lerp(_focus_to, minf(1.0, dt * 6.0))
		if global_position.distance_to(_focus_to) < 0.05:
			_focus_to = Vector3.INF
