class_name Main
extends Node3D
## One downhill park plus the standalone map editor.
const BikeScript := preload("res://scripts/bike.gd")
const VisualScript := preload("res://scripts/bike_visual.gd")
const CameraScript := preload("res://scripts/camera_rig.gd")
const HudScript := preload("res://scripts/hud.gd")

var bike: Bike
var cam: Node3D
var hud: CanvasLayer
var park: Node3D
var builder: Builder


func _ready() -> void:
	_bind_inputs()
	_environment()
	park = preload("res://scripts/dirt_park.gd").new()
	park.name = "Redpine"
	add_child(park)
	bike = make_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))
	add_child(bike)
	park.bike = bike
	bike.course = park
	cam = Node3D.new()
	cam.set_script(CameraScript)
	cam.name = "CameraRig"
	cam.set("target_path", bike.get_path())
	add_child(cam)
	var touch := is_touch()
	hud = CanvasLayer.new()
	hud.set_script(HudScript)
	hud.set("bike_path", bike.get_path())
	hud.set("compact", touch)
	add_child(hud)
	hud.map = park
	# the web page's "Build a map" button starts the game with --builder
	if OS.get_cmdline_args().has("--builder") or OS.get_cmdline_user_args().has("--builder"):
		(func():
			open_builder()
			builder.ui.show_maps()).call_deferred()
	if touch:
		var tc := CanvasLayer.new()
		tc.set_script(load("res://scripts/touch_controls.gd"))
		tc.name = "TouchControls"
		add_child(tc)
		# phones: lighter shadows so it keeps a steady frame rate
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	var session := preload("res://scripts/ride_session.gd").new()
	session.name = "RideSession"
	add_child(session)


## Phones and tablets (or --touch on the command line, for testing).
static func is_touch() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("web_android") \
		or OS.has_feature("web_ios") or OS.get_cmdline_user_args().has("--touch")


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("builder") and (builder == null or not builder.is_open):
		open_builder()
		builder.ui.show_maps()
		get_viewport().set_input_as_handled()
		return
	if e.is_action_pressed("goto_park"):
		if builder and builder.is_open:
			return
		bike.reset_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))


func _process(_dt: float) -> void:
	if builder and builder.is_open:
		return
	if hud.map == null:
		hud.map = park
	if bike.position.y < -330:
		bike.reset_bike()


## The map builder (B): opens your most recent map, or a new plot.
func get_builder() -> Builder:
	if builder == null:
		builder = Builder.new()
		builder.name = "Builder"
		builder.main = self
		add_child(builder)
	return builder


func open_builder(m: BuilderMap = null) -> void:
	var b := get_builder()
	if m == null:
		var maps := BuilderStorage.list()
		m = BuilderStorage.load(maps[0]["path"]) if not maps.is_empty() else null
	if m == null:
		m = BuilderMap.new_plot(100.0, 150.0, 0.04)
	b.open(m)


static func make_bike(xform: Transform3D) -> Bike:
	var b := RigidBody3D.new()
	b.set_script(BikeScript)
	b.name = "Bike"
	b.transform = xform
	# body collider: only touches the ground when you crash
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.35, 0.45, 0.85)
	col.shape = box
	col.position = Vector3(0, 1.0, -0.05)
	b.add_child(col)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.6
	pm.bounce = 0.05
	b.physics_material_override = pm
	var vis := Node3D.new()
	vis.name = "Visual"
	vis.set_script(VisualScript)
	var model: Node3D = load("res://assets/bike.glb").instantiate()
	model.name = "BikeModel"
	vis.add_child(model)
	var rider: Node3D = load("res://assets/rider.glb").instantiate()
	rider.name = "Rider"
	vis.add_child(rider)
	b.add_child(vis)
	return b


func _bind_inputs() -> void:
	var keys := {
		"pedal": [KEY_W], "brake": [KEY_S],
		"tilt_back": [KEY_DOWN], "tilt_forward": [KEY_UP],
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"hop": [KEY_SPACE], "pump": [KEY_SHIFT, KEY_E], "reset": [KEY_R], "camera": [KEY_C], "slowmo": [KEY_T],
		"stunt": [KEY_F], "cycle_move": [], "switch_line": [],
		"goto_park": [KEY_1, KEY_P], "builder": [KEY_B],
	}
	# the phone joystick pushed up: pedals on the ground, frontflip in the air (bike.gd)
	if not InputMap.has_action("stick_up"):
		InputMap.add_action("stick_up", 0.02)
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.15)
		for k in keys[action]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
	var axes := {"pedal": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "brake": [JOY_AXIS_TRIGGER_LEFT, 1.0],
		"steer_left": [JOY_AXIS_LEFT_X, -1.0], "steer_right": [JOY_AXIS_LEFT_X, 1.0],
		"tilt_back": [JOY_AXIS_RIGHT_Y, 1.0], "tilt_forward": [JOY_AXIS_RIGHT_Y, -1.0]}
	for action in axes:
		var j := InputEventJoypadMotion.new()
		j.axis = axes[action][0]
		j.axis_value = axes[action][1]
		InputMap.action_add_event(action, j)
	var buttons := {"hop": JOY_BUTTON_A, "pump": JOY_BUTTON_RIGHT_SHOULDER, "reset": JOY_BUTTON_Y, "camera": JOY_BUTTON_X, "slowmo": JOY_BUTTON_BACK}
	for action in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = buttons[action]
		InputMap.action_add_event(action, jb)


func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.18, 0.43, 0.72)
	sm.sky_horizon_color = Color(0.99, 0.88, 0.71)
	sm.ground_horizon_color = Color(0.55, 0.52, 0.47)
	sm.ground_bottom_color = Color(0.30, 0.27, 0.23)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_density = 0.0038
	env.fog_light_color = Color(0.72, 0.8, 0.88)
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-32, 54, 0)
	sun.light_energy = 1.65
	sun.light_color = Color("ffe0b7")
	sun.shadow_bias = 0.04
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35.0 if is_touch() else 60.0
	add_child(sun)
