extends CanvasLayer
## Live readout of the suspension so you can see what it is doing.

@export var bike_path: NodePath
## Phones: just speed and the two travel bars, in bigger type, no key hints.
@export var compact := false
var bike: Bike
var label: Label
var bars := {}
var telemetry := false
var rows: Array[Control] = []
var help: Label
var speedo: Control
var bail_label: Label
var map: Node            ## Active park progress
var timer_label: Label


func _ready() -> void:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("091f24df")
	sb.border_width_left = 4
	sb.border_color = Color("ffb357")
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(16, 16)
	add_child(panel)
	var vb := VBoxContainer.new()
	panel.add_child(vb)
	label = Label.new()
	label.add_theme_font_size_override("font_size", 28 if compact else 18)
	vb.add_child(label)
	for k in ["Fork", "Shock"]:
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = k
		l.custom_minimum_size = Vector2(52, 0)
		if compact:
			l.add_theme_font_size_override("font_size", 24)
			l.custom_minimum_size = Vector2(90, 0)
		row.add_child(l)
		var pb := ProgressBar.new()
		pb.custom_minimum_size = Vector2(240, 22) if compact else Vector2(180, 14)
		pb.show_percentage = false
		pb.max_value = 100
		row.add_child(pb)
		rows.append(row)
		vb.add_child(row)
		bars[k] = pb
	help = Label.new()
	help.text = "W pedal   S brake   A/D or Left/Right steer (spin in the air)   Down: wheelie / backflip   Up: frontflip   Space hop   Shift/E pump\nR reset   B map builder   1 start   2–4 line   F trick   Q next   M mark   V retry   L replay   Esc menu   C camera   T slow-mo   right-drag look   wheel zoom"
	help.add_theme_font_size_override("font_size", 13)
	help.modulate = Color(1, 1, 1, 0.8)
	help.anchor_top = 1.0
	help.anchor_bottom = 1.0
	help.position = Vector2(16, -60)
	add_child(help)
	help.visible = false
	if compact:
		panel.position = Vector2(40, 30)
	bail_label = Label.new()
	bail_label.text = "BAIL!"
	bail_label.add_theme_font_size_override("font_size", 72)
	bail_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.3))
	bail_label.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.06))
	bail_label.add_theme_constant_override("outline_size", 12)
	bail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bail_label.visible = false
	add_child(bail_label)
	timer_label = Label.new()
	timer_label.add_theme_font_size_override("font_size", 29 if compact else 26)
	timer_label.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.06))
	timer_label.add_theme_constant_override("outline_size", 5)
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(timer_label)
	speedo = Control.new()
	speedo.set_script(load("res://scripts/speedometer.gd"))
	speedo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speedo.size = Vector2(190, 190) if compact else Vector2(230, 230)
	add_child(speedo)
	bike = get_node_or_null(bike_path)


func _process(_dt: float) -> void:
	if bike == null or bike.shock == null:
		bike = get_node_or_null(bike_path)
		return
	var vs := get_viewport().get_visible_rect().size
	# desktop: bottom right; phone: left, under the panel and above the d-pad
	# (the thumbs own the bottom corners, the buttons the top right)
	speedo.visible = not compact
	speedo.position = Vector2(46.0, 196.0) if compact else vs - speedo.size - Vector2(24, 24)
	speedo.set_speed(bike.speed_kmh(), "gear %d" % (bike.gear + 1), _dt)
	bail_label.visible = bike.bailed
	var tt: String = map.timer_text() if map != null else ""
	timer_label.visible = tt != ""
	timer_label.text = tt
	timer_label.modulate = (Color("6cff92") if map.cue() else Color("ff7268")) if map and map.countdown>0 and map.countdown<=48 else Color.WHITE
	timer_label.size = Vector2(vs.x, 60)
	timer_label.position = Vector2(0, 110 if compact else 18)
	if bike.bailed:
		bail_label.size = Vector2(vs.x, 100)
		bail_label.position = Vector2(0, vs.y * 0.28)
		bail_label.text = "BAIL!" if bike.bail_time < 1.4 else "back in %d..." % int(ceil(Bike.BAIL_RESPAWN - bike.bail_time))
	help.visible = telemetry and not compact
	help.position.y = -60
	for row in rows: row.visible = telemetry
	if not telemetry:
		label.text = ("%02d KM/H    ·    G%d" % [roundi(bike.speed_kmh()),bike.gear+1] if compact else "REDPINE   /   FREERIDE")
		if Engine.time_scale<0.9: label.text += "   SLOW-MO"
		label.reset_size()
		label.get_parent().get_parent().reset_size()
		return
	var rt := bike.rear.travel * 1000.0
	var ft := bike.front.travel * 1000.0
	if compact:
		label.text = "%2d km/h" % int(round(bike.speed_kmh())) + ("   SLOW-MO" if Engine.time_scale < 0.9 else "")
		bars["Fork"].value = bike.front.s / bike.front.travel * 100.0
		bars["Shock"].value = bike.rear.s / bike.rear.travel * 100.0
		return
	label.text = "%4.1f km/h   cadence %3d rpm   gear %d/%d (%dt)\n" % [bike.speed_kmh(), int(bike.cadence_rpm), bike.gear + 1, Bike.CASSETTE.size(), bike.cog_teeth()] \
		+ "Fork   %5.1f / %d mm   %d psi\n" % [bike.fork_travel_mm(), int(ft), int(bike.fork.psi())] \
		+ "Shock  %4.1f / %d mm stroke   %d lb/in coil\n" % [bike.shock_stroke_mm(), int(bike.geo["shock_stroke"] * 1000), bike.shock.lbs_per_in()] \
		+ "Rear wheel %5.1f / %d mm   (max used %d)\n" % [bike.rear.s * 1000.0, int(rt), int(bike.rear.max_s * 1000.0)] \
		+ "Leverage %.2f" % bike.linkage.leverage_at(bike.rear.s) \
		+ ("   SLOW-MO" if Engine.time_scale < 0.9 else "")
	bars["Fork"].value = bike.front.s / bike.front.travel * 100.0
	bars["Shock"].value = bike.rear.s / bike.rear.travel * 100.0
