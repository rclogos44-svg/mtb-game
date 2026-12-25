extends CanvasLayer
## Ride controls, local kit choices, checkpoint and instant replay.
const PALETTE := ["Default","Carbon","Chalk","Ember","Moss","Ice","Gold","Violet"]
const COLORS := ["ffffff","191c22","eee8d8","ef532a","588554","60cace","ffbe35","9658ba"]
const ITEMS := ["Frame","Fork","Rims","Bars","Hoodie","Sweats","Helmet","Goggles","Gloves"]
const RATE := 24
const MAX_FRAMES := 180*RATE
var main
var bike: Bike
var park
var vis
var style
var tc
var panel: PanelContainer
var menu: Button
var info: Label
var angle: Button
var lines: Array[Button] = []
var kit_grid: GridContainer
var ride_grid: GridContainer
var kit_tab: Button
var details: Button
var trick_button: Button
var guide_button: Button
var result: Label
var score: Label
var dyes := {}
var options := {}
var cfg := ConfigFile.new()
var checkpoint := {}
var frames := []
var replay := false
var cursor := 0.0
var view := 0
var elapsed := 0.0
var saved := []
var nodes := []
var dust := CPUParticles3D.new()
var rewind: Button
var last_u := 0.0

func _ready() -> void:
	main = get_parent()
	bike = main.bike
	park = main.park
	tc = main.get_node_or_null("TouchControls")
	vis = bike.get_node("Visual")
	style = vis.style
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	nodes = [vis,vis.model]+vis.parts.values()
	_kit()
	_ui()
	_particles()
	bike.unbailed_signal.connect(_restore)

func _particles() -> void:
	bike.add_child(dust)
	dust.position = Vector3(0,0.14,0.5)
	dust.local_coords = false
	dust.amount = 18 if tc else 36
	dust.lifetime = 0.48
	dust.direction = Vector3(0,0.4,1)
	dust.initial_velocity_min = 0.8
	dust.initial_velocity_max = 2.1
	dust.gravity = Vector3.UP*0.5
	dust.scale_amount_min = 0.07
	dust.scale_amount_max = 0.27
	var tint := Gradient.new()
	tint.colors = PackedColorArray([Color(0.76,0.54,0.33,0.42),Color(0.7,0.47,0.29,0)])
	dust.color_ramp = tint
	var sphere := SphereMesh.new()
	sphere.radial_segments = 6
	sphere.rings = 3
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sphere.material = m
	dust.mesh = sphere
	dust.emitting = false

func _kit() -> void:
	cfg.load("user://redpine_kit.cfg")
	for key in ITEMS:
		dyes[key] = []
	for obj in vis.find_children("*","MeshInstance3D",true,false):
		if obj.name in ["Helmet","Goggles"]:
			obj.layers = 1<<18
		if not obj.mesh: continue
		for i in obj.mesh.get_surface_count():
			var mat = obj.mesh.surface_get_material(i)
			if not mat is StandardMaterial3D: continue
			var key := ""
			var name_in_mesh: String = mat.resource_name
			match name_in_mesh:
				"FrameLight","FrameDark": key = "Frame"
				"ForkGrey","Spring": key = "Fork"
				"SidewallGrey": key = "Rims"
				"HelmetPaint": key = "Helmet"
				"Jersey","JerseyAccent": key = "Hoodie"
				"Pants": key = "Sweats"
				"Glove","GloveAccent": key = "Gloves"
			if obj.name=="ForkUpper" and name_in_mesh in ["Rubber","MatteBlack"]: key = "Bars"
			if obj.name=="FoldedHood": key = "Hoodie"
			if obj.name=="Goggles" and i in [0,7,9,11]: key = "Goggles"
			if key!="":
				var copy = mat.duplicate()
				obj.set_surface_override_material(i,copy)
				dyes[key].append([copy,mat.albedo_color,mat.vertex_color_use_as_albedo])
	for key in ITEMS:
		_dye(key,clampi(int(cfg.get_value("kit",key,0)),0,COLORS.size()-1))

func _dye(key: String,idx: int) -> void:
	for entry in dyes[key]:
		entry[0].vertex_color_use_as_albedo = entry[2] and idx==0
		entry[0].albedo_color = entry[1] if idx==0 else Color(COLORS[idx])
	cfg.set_value("kit",key,idx)
	if options.has(key): options[key].text = key+"   /   "+PALETTE[idx]

func _button(parent: Node,title: String,callback: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(148,65)
	b.add_theme_font_size_override("font_size",22)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("19383eef")
	bg.set_corner_radius_all(9)
	b.add_theme_stylebox_override("normal",bg)
	for state in ["hover","pressed"]:
		var highlight := bg.duplicate() as StyleBoxFlat
		highlight.bg_color = Color("2b5157") if state=="hover" else Color("98512b")
		b.add_theme_stylebox_override(state,highlight)
	b.add_theme_color_override("font_color",Color("fcf5df"))
	b.pressed.connect(callback)
	parent.add_child(b)
	return b

func _label(parent: Node,size: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_constant_override("outline_size",3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l

func _ui() -> void:
	menu = _button(self,"MENU",toggle)
	angle = _button(self,"ANGLE",func(): view=(view+1)%3)
	angle.visible = false
	rewind = _button(self,"FROM START",func(): cursor=0)
	rewind.visible = false
	result = _label(self,24)
	score = _label(self,21)
	result.modulate = Color("ffca81")
	var shade := ColorRect.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color("03151999")
	add_child(shade)
	panel = PanelContainer.new()
	add_child(panel)
	panel.visibility_changed.connect(func(): shade.visible = panel.visible)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("0a2024fa")
	bg.set_corner_radius_all(18)
	bg.content_margin_left = 24
	bg.content_margin_right = 24
	bg.content_margin_top = 18
	bg.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel",bg)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",10)
	panel.add_child(col)
	var title := _label(col,32)
	title.text = "REDPINE    /    FREERIDE"
	title.modulate = Color("ffb357")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",9)
	col.add_child(grid)
	ride_grid = grid
	for i in 3:
		lines.append(_button(grid,park.NAMES[i],_choose.bind(i)))
	trick_button = _button(grid,"",_next)
	guide_button = _button(grid,"",func(): park.guide = not park.guide; _refresh())
	_button(grid,"INSTANT REPLAY",play)
	_button(grid,"SET MARKER",mark)
	_button(grid,"RETRY MARKER",retry)
	_button(grid,"FROM START",restart)
	kit_grid = GridContainer.new()
	kit_grid.columns = 3
	kit_grid.add_theme_constant_override("h_separation",10)
	kit_grid.add_theme_constant_override("v_separation",9)
	col.add_child(kit_grid)
	kit_grid.hide()
	for key in ITEMS:
		options[key] = _button(kit_grid,"",_cycle.bind(key))
		_dye(key,int(cfg.get_value("kit",key,0)))
	for b in grid.get_children()+kit_grid.get_children(): b.custom_minimum_size.x = 320
	info = _label(col,20)
	info.text = "GREEN   Tap HOP within 30 m        RED   Roll through"
	var actions := HBoxContainer.new()
	col.add_child(actions)
	actions.add_theme_constant_override("separation",10)
	kit_tab = _button(actions,"CUSTOMIZE",_switch_tab)
	details = _button(actions,"",func(): main.hud.telemetry = not main.hud.telemetry; _refresh())
	var resume := _button(actions,"RESUME  →",toggle)
	var accent := StyleBoxFlat.new()
	accent.bg_color = Color("ffb357")
	accent.set_corner_radius_all(9)
	resume.add_theme_stylebox_override("normal",accent)
	resume.add_theme_color_override("font_color",Color("0a2024"))
	for action in actions.get_children(): action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.visible = false
	_refresh()
	get_viewport().size_changed.connect(_layout)
	_layout()

func _layout() -> void:
	var sz := get_viewport().get_visible_rect().size
	menu.position = Vector2(sz.x-(510 if tc or replay else 176),24)
	angle.position = Vector2(sz.x-180,24)
	rewind.position = Vector2(sz.x-343,24)
	result.size = Vector2(sz.x,44)
	result.position.y = 172 if tc else 102
	score.size = Vector2(sz.x,38)
	score.position.y = 68 if tc else 66
	panel.reset_size()
	panel.position = (sz-panel.size)*0.5

func _cycle(key: String) -> void:
	_dye(key,(int(cfg.get_value("kit",key))+1)%COLORS.size())
	cfg.save("user://redpine_kit.cfg")

func _choose(n: int) -> void:
	park.select_line(n)
	info.text = park.message
	_refresh()

func _next() -> void:
	style.selected = (style.selected+1)%style.MOVES.size()
	_refresh()

func _switch_tab() -> void:
	kit_grid.visible = not kit_grid.visible
	ride_grid.visible = not kit_grid.visible
	_refresh()
	_layout()

func _refresh() -> void:
	for i in lines.size():
		lines[i].text = ("●   " if i==park.lane else "")+park.NAMES[i]
		lines[i].modulate = Color("ffbf78") if i==park.lane else Color.WHITE
	kit_tab.text = "RIDE SETUP" if kit_grid.visible else "CUSTOMIZE"
	details.text = "TELEMETRY   "+("ON" if main.hud.telemetry else "OFF")
	trick_button.text = "TRICK   /   "+style.MOVES[style.selected]
	guide_button.text = "LINE GUIDE   /   "+("ON" if park.guide else "OFF")

func _busy() -> bool:
	return main.builder != null and main.builder.is_open

func toggle() -> void:
	if _busy(): return
	if replay: _stop_replay()
	panel.visible = not panel.visible
	get_tree().paused = panel.visible
	if tc:
		tc.visible = not panel.visible
		tc.release_controls()
	if panel.visible:
		kit_grid.hide()
		ride_grid.show()
		info.text = "GREEN   Tap HOP within 30 m        RED   Roll through"
		_refresh()
		_layout()
	menu.text = "CLOSE" if panel.visible else "MENU"

func mark() -> void:
	if bike.bailed or not (bike.front.contact and bike.rear.contact):
		info.text = "Set a marker with both wheels on the ground."
		park.say(info.text)
		return
	checkpoint = {"pose":bike.global_transform,"v":bike.linear_velocity,"lane":park.lane,
		"gear":bike.gear,"rpm":Vector2(bike.front.omega,bike.rear.omega),"score":style.total}
	bike.spawn_xform = bike.global_transform
	info.text = "Marker saved with entry speed."
	park.say(info.text)

func _restore() -> void:
	if _busy() or checkpoint.is_empty(): return
	if bike.spawn_xform.origin.distance_to(checkpoint.pose.origin)>0.1: return
	bike.restart_motion = checkpoint

func retry() -> void:
	if checkpoint.is_empty():
		park.say("SET A MARKER FIRST")
		info.text = park.message
		return
	bike.reset_bike(checkpoint.pose)
	bike.restart_motion = checkpoint
	if panel.visible: toggle()

func restart() -> void:
	checkpoint.clear()
	style.total = 0
	bike.restart_motion = {}
	bike.reset_bike(Transform3D(Basis(),Vector3(0,0.05,0)))
	if panel.visible: toggle()

func _input(e: InputEvent) -> void:
	if _busy() or not e is InputEventKey or not e.pressed or e.echo: return
	if e.physical_keycode==KEY_ESCAPE:
		toggle()
		return
	if panel.visible or replay: return
	match e.physical_keycode:
		KEY_2,KEY_3,KEY_4: park.select_line(e.physical_keycode-KEY_2)
		KEY_M: mark()
		KEY_V: retry()
		KEY_L: play()
		KEY_F: style.request()
		KEY_Q: _next()
		KEY_1,KEY_P: restart()

func _physics_process(dt: float) -> void:
	if get_tree().paused or _busy(): return
	if tc:
		if Input.is_action_just_pressed("stunt"): style.request()
		if Input.is_action_just_pressed("cycle_move"): _next()
		if Input.is_action_just_pressed("switch_line"): park.select_line((park.lane+1)%3)
	dust.emitting = bike.rear.contact and bike.linear_velocity.length()>5 and (bike.in_brake>0.2 or bike.sliding or style.impact>0.52)
	if bike._reset_pending:
		park.queued = -1
		if not checkpoint.is_empty() and bike.spawn_xform.origin.distance_to(checkpoint.pose.origin)<0.1:
			bike.restart_motion = checkpoint
		else: style.total = 0
	if bike.bailed: return
	elapsed += dt
	if elapsed>=1.0/RATE:
		elapsed -= 1.0/RATE
		if absf(bike.position.z-last_u)>8: frames.clear()
		last_u = bike.position.z
		frames.append(_capture())
		if frames.size()>MAX_FRAMES: frames.pop_front()

func _capture() -> Array:
	var pose := [vis.global_transform]
	for i in range(1,nodes.size()): pose.append(nodes[i].transform)
	for i in vis.skel.get_bone_count(): pose.append(vis.skel.get_bone_pose(i))
	return pose

func _apply(pose: Array) -> void:
	vis.global_transform = pose[0]
	for i in range(1,nodes.size()): nodes[i].transform = pose[i]
	for i in vis.skel.get_bone_count(): vis.skel.set_bone_pose(i,pose[nodes.size()+i])
	vis.reset_physics_interpolation()

func play() -> void:
	if frames.size()<4 or bike.bailed:
		info.text = "Ride a few seconds first."
		return
	saved = _capture()
	saved.append(main.cam.cam.global_transform)
	panel.visible = false
	replay = true
	cursor = maxf(0,frames.size()-15*RATE)
	get_tree().paused = true
	if tc:
		tc.release_controls()
		tc.visible = false
	main.hud.visible = false
	dust.visible = false
	main.cam.cam.set_cull_mask_value(19,true)
	menu.text = "END REPLAY"
	angle.visible = true
	rewind.visible = true
	_layout()

func _stop_replay() -> void:
	replay = false
	menu.text = "MENU"
	_apply(saved)
	main.cam.cam.global_transform = saved[-1]
	main.hud.visible = true
	dust.visible = true
	angle.visible = false
	rewind.visible = false
	_layout()
	panel.visible = true

func _process(dt: float) -> void:
	visible = not _busy()
	if not visible: return
	if replay:
		cursor += dt*RATE*0.75/Engine.time_scale
		if int(cursor)>=frames.size():
			toggle()
			return
		_apply(frames[int(cursor)])
		var target: Vector3 = vis.global_position+Vector3.UP
		var offset: Vector3 = [Vector3(4,0.65,1),Vector3(-2,2,4),Vector3(0,6,-3)][view]
		main.cam.cam.global_position = target+offset
		main.cam.cam.look_at(target)
		result.text = "REPLAY    /    0.75×"
		score.text = ""
		return
	var move: int = style.active if style.active>=0 else style.selected
	score.text = "%d PTS    ·    %s" % [style.total,style.MOVES[move].to_upper()]
	result.text = style.last_result if style.hold>0 else " + ".join(style.combo)
	if bike.rodeo_side!=0.0:
		result.text = "%d°    ·    %.1f× BACKFLIP" % [roundi(12*bike.spin_turns)*30,bike.flip_turns]
