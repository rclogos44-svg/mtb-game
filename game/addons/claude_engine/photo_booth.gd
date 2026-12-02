extends Node3D
## Photo booth: renders a model from the front, the side and three-quarter
## view, plus an animation frame sheet, so Claude can look at its own work.
##
##   godot --path . res://addons/claude_engine/photo_booth.tscn -- --out shots [--model res://x.gd] [--frames 8]
##
## Without rendering (headless) it exits with code 2 and saves nothing. It
## also refuses to save an image that came out a single flat colour.

const SIZE := Vector2i(800, 600)
const CELL := Vector2i(320, 240)

var out_dir := "shots"
var model_path := "res://addons/claude_engine/bike_rider.gd"
var frames := 8
var model: Node3D
var vp: SubViewport
var cam: Camera3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		match args[i]:
			"--out":
				out_dir = args[i + 1] if i + 1 < args.size() else out_dir
			"--model":
				model_path = args[i + 1] if i + 1 < args.size() else model_path
			"--frames":
				frames = int(args[i + 1]) if i + 1 < args.size() else frames
	if DisplayServer.get_name() == "headless":
		_quit("photo booth: rendering unavailable (run it with a display, e.g. xvfb-run, not --headless)", 2)
		return
	_run.call_deferred()


func _quit(msg: String, code: int) -> void:
	if code != 0:
		push_error(msg)
	print(msg)
	get_tree().quit(code)


func _stage() -> void:
	vp = SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.82, 0.86, 0.9)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.78, 0.85)
	e.ambient_light_energy = 0.6
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	vp.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 12)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.55, 0.6, 0.5)
	floor.material_override = fm
	vp.add_child(floor)
	cam = Camera3D.new()
	cam.fov = 40.0
	vp.add_child(cam)
	cam.current = true
	var res: Resource = load(model_path)
	if res is PackedScene:
		model = (res as PackedScene).instantiate()
	elif res is GDScript:
		model = (res as GDScript).new()
	if model == null:
		return
	vp.add_child(model)


func _view(pos: Vector3, look: Vector3) -> void:
	cam.look_at_from_position(pos, look, Vector3.UP)


func _grab() -> Image:
	for i in 3:
		await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


## True when every sampled pixel is (almost) the same colour.
static func flat(img: Image) -> bool:
	var first := img.get_pixel(0, 0)
	for y in range(0, img.get_height(), 17):
		for x in range(0, img.get_width(), 13):
			var c := img.get_pixel(x, y)
			if absf(c.r - first.r) + absf(c.g - first.g) + absf(c.b - first.b) > 0.06:
				return false
	return true


func _save(img: Image, name: String) -> bool:
	if img == null or img.is_empty() or flat(img):
		_quit("photo booth: %s came out blank; nothing saved" % name, 3)
		return false
	var err := img.save_png(out_dir.path_join(name + ".png"))
	if err != OK:
		_quit("photo booth: couldn't save %s.png in %s (%s)" % [name, out_dir, error_string(err)], 5)
		return false
	return true


func _run() -> void:
	_stage()
	if model == null:
		_quit("photo booth: can't load model " + model_path, 4)
		return
	if out_dir.is_relative_path() and not out_dir.begins_with("res://") and not out_dir.begins_with("user://"):
		out_dir = ProjectSettings.globalize_path("res://").path_join(out_dir) if not out_dir.begins_with("/") else out_dir
	var derr := DirAccess.make_dir_recursive_absolute(out_dir)
	if derr != OK and not DirAccess.dir_exists_absolute(out_dir):
		_quit("photo booth: can't make the folder %s (%s)" % [out_dir, error_string(derr)], 5)
		return
	var c := Vector3(0, 0.75, -0.15)
	var views := {"front": Vector3(0, 1.0, -4.2), "side": Vector3(4.2, 0.95, -0.15), "three_quarter": Vector3(3.0, 1.6, -3.0)}
	for n in views:
		_view(c + views[n] - Vector3(0, 0.75, -0.15), c)
		if not _save(await _grab(), n):
			return
	# frame sheet: one loop of the model's motion (a full crank turn for the bike)
	if "speed" in model and float(model.get("speed")) == 0.0:
		model.set("speed", 6.0)
	var period := 1.0
	if model.has_method("loop_period"):
		period = float(model.call("loop_period"))
	var cols := 4
	var rows := int(ceil(frames / float(cols)))
	var sheet := Image.create(CELL.x * cols, CELL.y * rows, false, Image.FORMAT_RGBA8)
	_view(c + Vector3(3.2, 0.25, 0), c)
	for f in frames:
		var img: Image = await _grab()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(CELL.x, CELL.y, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i((f % cols) * CELL.x, (f / cols) * CELL.y))
		if model.has_method("step"):
			model.call("step", period / frames)
	if not _save(sheet, "pedal_sheet"):
		return
	_quit("photo booth: 4 images in " + out_dir, 0)
