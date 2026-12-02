class_name Main
extends Node3D
## Test ground: a big flat baseplate with a few rollers and a small drop off to
## one side so the suspension has something to do. Builds the bike, camera and
## HUD and sets up keyboard + controller bindings.

const BikeScript := preload("res://scripts/bike.gd")
const VisualScript := preload("res://scripts/bike_visual.gd")
const CameraScript := preload("res://scripts/camera_rig.gd")
const HudScript := preload("res://scripts/hud.gd")

var bike: Bike
var cam: Node3D
var hud: CanvasLayer
var alpine: TrailMap
var dj: TrailMap
var builder: Builder


func _ready() -> void:
	_bind_inputs()
	_environment()
	_ground()
	_features()
	bike = make_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))
	add_child(bike)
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
	if e.is_action_pressed("engine_bike"):
		var ev := bike.get_node_or_null("EngineVisual")
		if ev:
			ev.call("show_engine", not ev.visible)
		get_viewport().set_input_as_handled()
		return
	if e.is_action_pressed("goto_slope"):
		open_slopestyle()
		get_viewport().set_input_as_handled()
		return
	if builder and builder.is_open:
		if not builder.as_level:
			return        # inside the builder, number keys mean spawn markers
		for a in ["goto_trail", "goto_park", "goto_dj", "goto_dj_mid", "goto_dj_flow", "goto_alpine", "goto_base"]:
			if e.is_action_pressed(a):
				builder.close()   # leaving the slopestyle for another area
				break
		if builder.is_open:
			return
	if e.is_action_pressed("goto_trail"):
		bike.reset_bike(Trail.start_xform())
	elif e.is_action_pressed("goto_park"):
		bike.reset_bike(get_node("BigLine").start_xform())
	elif e.is_action_pressed("goto_dj"):
		# keyboard: 5 is the Pro Line; the touch button cycles Pro, Mid, Flow
		var first := dj == null
		var park := get_dj()
		if e is InputEventKey:
			bike.reset_bike(park.line_start_xform("pro"))
			park._start_line = "pro"
		else:
			bike.reset_bike(park.line_start_xform(park._start_line) if first else park.next_start())
	elif e.is_action_pressed("goto_dj_mid"):
		get_dj()._start_line = "mid"
		bike.reset_bike(get_dj().line_start_xform("mid"))
	elif e.is_action_pressed("goto_dj_flow"):
		get_dj()._start_line = "flow"
		bike.reset_bike(get_dj().line_start_xform("flow"))
	elif e.is_action_pressed("goto_alpine"):
		bike.reset_bike(get_alpine().start_xform())
	elif e.is_action_pressed("goto_base"):
		bike.reset_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))


## The map builder (B): opens your most recent map, or a new plot.
func get_builder() -> Builder:
	if builder == null:
		builder = Builder.new()
		builder.name = "Builder"
		builder.main = self
		add_child(builder)
	return builder


## The Slopestyle (8): a map made with the builder, ridden as a level. Press
## Tab there to edit your own copy of it.
func open_slopestyle() -> void:
	var b := get_builder()
	if b.is_open and b.as_level:
		b.teleport_to_marker(1)
		return
	var m := BuilderStorage.from_text(FileAccess.get_file_as_string("res://assets/builder_maps/slopestyle.json"))
	if m == null:
		return
	b.open(m)
	b.as_level = true
	b.set_mode("ride")
	b.teleport_to_marker(1)


func open_builder(m: BuilderMap = null) -> void:
	var b := get_builder()
	if m == null:
		var maps := BuilderStorage.list()
		m = BuilderStorage.load(maps[0]["path"]) if not maps.is_empty() else null
	if m == null:
		m = BuilderMap.new_plot(100.0, 150.0, 0.04)
	b.open(m)


## The Alpine Ridge map is big, so it's only built the first time you go there.
func get_alpine() -> TrailMap:
	if alpine == null:
		alpine = TrailMap.new()
		alpine.name = "AlpineRidge"
		add_child(alpine)
		alpine.bike = bike
		hud.set("map", alpine)
	return alpine


## The dirt jump park, also built the first time you go there. Pressing 5
## again moves you to the next line's roll-in.
func get_dj() -> TrailMap:
	if dj == null:
		dj = TrailMap.new()
		dj.map_id = "dj_park"
		dj.name = "DirtJumpPark"
		add_child(dj)
		dj.bike = bike
	return dj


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
	var ev := Node3D.new()
	ev.name = "EngineVisual"
	ev.set_script(load("res://scripts/engine_visual.gd"))
	b.add_child(ev)
	return b


func _bind_inputs() -> void:
	var keys := {
		"pedal": [KEY_W], "brake": [KEY_S],
		"tilt_back": [KEY_DOWN], "tilt_forward": [KEY_UP],
		"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
		"hop": [KEY_SPACE], "reset": [KEY_R], "camera": [KEY_C], "slowmo": [KEY_T],
		"goto_trail": [KEY_2, KEY_G], "goto_base": [KEY_1],
		"goto_park": [KEY_3, KEY_P], "goto_alpine": [KEY_4], "goto_dj": [KEY_5], "goto_dj_mid": [KEY_6], "goto_dj_flow": [KEY_7],
		"builder": [KEY_B], "goto_slope": [KEY_8], "engine_bike": [KEY_V],
	}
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
	var buttons := {"hop": JOY_BUTTON_A, "reset": JOY_BUTTON_Y, "camera": JOY_BUTTON_X, "slowmo": JOY_BUTTON_BACK}
	for action in buttons:
		var jb := InputEventJoypadButton.new()
		jb.button_index = buttons[action]
		InputMap.action_add_event(action, jb)


func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.52, 0.80)
	sm.sky_horizon_color = Color(0.72, 0.80, 0.88)
	sm.ground_horizon_color = Color(0.55, 0.52, 0.47)
	sm.ground_bottom_color = Color(0.30, 0.27, 0.23)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_density = 0.002
	env.fog_light_color = Color(0.72, 0.8, 0.88)
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 35.0 if is_touch() else 60.0
	add_child(sun)


func _ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2200, 2, 2200)
	col.shape = box
	col.position = Vector3(0, -1, 0)
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2200, 2200)
	mi.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://scripts/ground.gdshader")
	mi.material_override = mat
	body.add_child(mi)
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
