class_name BuilderUI
extends CanvasLayer
## The builder's panels: tool bar, tool options, props palette, inspector,
## ghost readout, map list, status line.

var builder: Builder
var palette_buttons := {}         ## type -> Button
var inspector_sliders := {}       ## param -> HSlider
var lip_speed: HSlider
var lip_test: CheckButton
var maps_panel: PanelContainer
var new_size_x: SpinBox
var new_size_z: SpinBox
var new_slope: SpinBox
var new_name: LineEdit
var create_button: Button

var _top: HBoxContainer
var _tool_buttons := {}
var _left: PanelContainer
var _panels := {}                 ## tool -> Control
var _right: PanelContainer
var _inspector: VBoxContainer
var _ghost_box: VBoxContainer
var _ghost_label: Label
var _marker_pick: OptionButton
var _status: Label
var _ride_bar: PanelContainer
var _ride_text: Label
var _map_list: ItemList
var _rename: LineEdit
var _toast: Label
var _toast_t := 0.0
var _insp_id := -2
var _drag_from := {}


func _ready() -> void:
	layer = 5
	_build_top()
	_build_left()
	_build_right()
	_build_status()
	_build_ride_bar()
	_build_maps()
	builder.selection_changed.connect(_refresh_inspector)
	builder.changed.connect(_on_changed)
	builder.mode_changed.connect(_on_mode)
	_on_mode()
	_set_tool(builder.tool)


static func _panel(alpha := 0.62) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.1, alpha)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(10)
	return sb


func _wrap(c: Control, alpha := 0.62) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel(alpha))
	p.add_child(c)
	return p


func _label(t: String, size := 14, col := Color(1, 1, 1, 0.9)) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size)
	l.modulate = col
	return l


func _button(t: String, cb: Callable, toggle := false) -> Button:
	var b := Button.new()
	b.text = t
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


# ------------------------------------------------------------------ top bar
func _build_top() -> void:
	_top = HBoxContainer.new()
	_top.add_theme_constant_override("separation", 6)
	var grp := ButtonGroup.new()
	for t in [["select", "Select"], ["sculpt", "Sculpt"], ["path", "Path"], ["piece", "Props"], ["marker", "Markers"]]:
		var b := _button(t[1], _set_tool.bind(t[0]), true)
		b.button_group = grp
		_tool_buttons[t[0]] = b
		_top.add_child(b)
	_top.add_child(VSeparator.new())
	_top.add_child(_button("Ride  (Tab)", func(): builder.set_mode("ride")))
	_top.add_child(VSeparator.new())
	_top.add_child(_button("Undo", func(): builder.undo.undo()))
	_top.add_child(_button("Redo", func(): builder.undo.redo()))
	_top.add_child(_button("Save", func(): _save_now()))
	_top.add_child(_button("Maps...", show_maps))
	_top.add_child(_button("Exit", func(): builder.close()))
	var w := _wrap(_top)
	w.position = Vector2(12, 10)
	add_child(w)
	_toast = _label("", 15, Color(1, 0.95, 0.6))
	_toast.position = Vector2(14, 58)
	add_child(_toast)


func _set_tool(t: String) -> void:
	builder.set_tool(t)
	if _tool_buttons.has(t):
		_tool_buttons[t].button_pressed = true
	for k in _panels:
		_panels[k].visible = k == t
	_left.visible = _panels.has(t)
	_update_status()


func _save_now() -> void:
	var p := builder.save()
	toast("Saved" if p != "" else "Couldn't save")


func toast(t: String) -> void:
	_toast.text = t
	_toast_t = 3.0


# ------------------------------------------------------------------ left: tool options
func _build_left() -> void:
	var stack := VBoxContainer.new()
	stack.custom_minimum_size = Vector2(250, 0)
	_left = _wrap(stack)
	_left.position = Vector2(12, 84)
	add_child(_left)

	# sculpt
	var sc := VBoxContainer.new()
	sc.add_child(_label("Terrain brush", 16))
	var grp := ButtonGroup.new()
	var grid := GridContainer.new()
	grid.columns = 3
	for t in [["raise", "Raise"], ["lower", "Lower"], ["smooth", "Smooth"], ["flatten", "Flatten"], ["slope", "Slope"], ["paint", "Paint"]]:
		var b := _button(t[1], func(): builder.brush["tool"] = t[0]; _update_status(), true)
		b.button_group = grp
		b.button_pressed = builder.brush["tool"] == t[0]
		grid.add_child(b)
	sc.add_child(grid)
	sc.add_child(_slider_row("Size (m)", 1.0, 30.0, 0.5, builder.brush["size"], func(v): builder.brush["size"] = v))
	sc.add_child(_slider_row("Strength", 0.05, 1.0, 0.05, builder.brush["strength"], func(v): builder.brush["strength"] = v))
	var paint := OptionButton.new()
	for k in ["Grass", "Dirt", "Rock", "Snow"]:
		paint.add_item(k)
	paint.select(builder.brush["kind"])
	paint.focus_mode = Control.FOCUS_NONE
	paint.item_selected.connect(func(i): builder.brush["kind"] = i)
	sc.add_child(_label("Paint", 13))
	sc.add_child(paint)
	_add_panel("sculpt", sc, stack)

	# path
	var pa := VBoxContainer.new()
	pa.add_child(_label("Trails", 16))
	pa.add_child(_label("Click to add points, Enter to finish,\nBackspace removes the last point.", 12, Color(1, 1, 1, 0.7)))
	pa.add_child(_slider_row("Width (m)", 1.5, 6.0, 0.1, builder.path_width, func(v):
		builder.path_width = v
		if builder.selected_path >= 0: builder.set_path_prop(builder.selected_path, "width", v)))
	var bank := CheckButton.new()
	bank.text = "Bank the corners"
	bank.button_pressed = builder.path_bank
	bank.focus_mode = Control.FOCUS_NONE
	bank.toggled.connect(func(on):
		builder.path_bank = on
		if builder.selected_path >= 0: builder.set_path_prop(builder.selected_path, "bank", on))
	pa.add_child(bank)
	pa.add_child(_slider_row("Max bank (°)", 0.0, 60.0, 1.0, builder.path_max_bank, func(v):
		builder.path_max_bank = v
		if builder.selected_path >= 0: builder.set_path_prop(builder.selected_path, "max_bank", v)))
	var row := HBoxContainer.new()
	row.add_child(_button("New", func(): builder.selected_path = -1; builder._draw_paths()))
	row.add_child(_button("Finish", func(): builder.selected_path = -1; builder._draw_paths()))
	row.add_child(_button("Delete", func(): builder.delete_path(builder.selected_path)))
	pa.add_child(row)
	_add_panel("path", pa, stack)

	# props
	var pr := VBoxContainer.new()
	pr.add_child(_label("Props: pick one, click the ground", 14))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(250, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pgrp := ButtonGroup.new()
	for g in PieceCatalog.GROUPS:
		list.add_child(_label(PieceCatalog.GROUP_LABELS[g], 13, Color(1.0, 0.85, 0.5)))
		var gg := GridContainer.new()
		gg.columns = 2
		for t in PieceCatalog.in_group(g):
			var b := _button(PieceCatalog.TYPES[t]["label"], func(): builder.piece_type = t; _update_status(), true)
			b.button_group = pgrp
			b.custom_minimum_size = Vector2(112, 0)
			b.button_pressed = t == builder.piece_type
			palette_buttons[t] = b
			gg.add_child(b)
		list.add_child(gg)
	scroll.add_child(list)
	pr.add_child(scroll)
	_add_panel("piece", pr, stack)

	# markers
	var mk := VBoxContainer.new()
	mk.add_child(_label("Spawn markers", 16))
	mk.add_child(_label("Click to place the next number (1-9).\nPress a number first to place that one.\nThe arrow points the way you'll ride.\nIn Ride mode, 1-9 take you there.", 12, Color(1, 1, 1, 0.7)))
	_add_panel("marker", mk, stack)


func _add_panel(tool: String, c: Control, stack: VBoxContainer) -> void:
	_panels[tool] = c
	stack.add_child(c)


func _slider_row(title: String, lo: float, hi: float, step: float, value: float, cb: Callable) -> VBoxContainer:
	var box := VBoxContainer.new()
	var head := HBoxContainer.new()
	var l := _label(title, 13)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var num := SpinBox.new()
	num.min_value = lo
	num.max_value = hi
	num.step = step
	num.value = value
	num.custom_minimum_size = Vector2(84, 0)
	head.add_child(num)
	box.add_child(head)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	box.add_child(s)
	s.value_changed.connect(func(v):
		num.set_value_no_signal(v)
		cb.call(v))
	num.value_changed.connect(func(v):
		s.set_value_no_signal(v)
		cb.call(v))
	box.set_meta("slider", s)
	s.set_meta("spin", num)
	return box


# ------------------------------------------------------------------ right: inspector + ghost
func _build_right() -> void:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(270, 0)
	_inspector = VBoxContainer.new()
	v.add_child(_inspector)
	v.add_child(HSeparator.new())
	_ghost_box = VBoxContainer.new()
	v.add_child(_ghost_box)
	_ghost_box.add_child(_label("Ghost rider", 16))
	_ghost_label = _label("", 13)
	_ghost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ghost_label.custom_minimum_size = Vector2(260, 0)
	_ghost_box.add_child(_ghost_label)
	var row := HBoxContainer.new()
	row.add_child(_label("Starts at marker", 13))
	_marker_pick = OptionButton.new()
	_marker_pick.focus_mode = Control.FOCUS_NONE
	_marker_pick.item_selected.connect(func(i):
		builder.active_marker = _marker_pick.get_item_id(i)
		builder._draw_markers()
		builder.ghost.request_restart())
	row.add_child(_marker_pick)
	row.add_child(_button("Re-run", func(): builder.ghost.request_restart()))
	_ghost_box.add_child(row)
	_ghost_box.add_child(_label("Lines: white = rear tyre, blue = front;\nbright in the air. Discs: green clean,\namber short/flat, red crash.", 11, Color(1, 1, 1, 0.65)))
	_right = _wrap(v)
	_right.anchor_left = 1.0
	_right.anchor_right = 1.0
	_right.offset_left = -296
	_right.offset_right = -12
	_right.offset_top = 10
	add_child(_right)
	_refresh_inspector()


func _refresh_inspector() -> void:
	for c in _inspector.get_children():
		c.queue_free()
	inspector_sliders.clear()
	lip_speed = null
	var id := builder.selected
	_insp_id = id
	var p := builder.piece(id) if id >= 0 else {}
	if p.is_empty():
		var hint := "Nothing selected."
		if builder.selected_marker > 0:
			hint = "Marker %d selected (Del removes it)." % builder.selected_marker
		elif builder.selected_path >= 0:
			hint = "Trail %d selected (Del removes it)." % (builder.selected_path + 1)
		_inspector.add_child(_label(hint, 13, Color(1, 1, 1, 0.7)))
		_make_lip_controls(false)
		return
	var type := String(p["type"])
	_inspector.add_child(_label(PieceCatalog.TYPES[type]["label"], 17, Color(1.0, 0.85, 0.5)))
	var spec: Dictionary = PieceCatalog.TYPES[type]["params"]
	for k in spec:
		var s: Array = spec[k]
		var unit := String(s[3])
		var step := 1.0 if unit == "°" or unit == "" else 0.05
		var title := "%s%s" % [k.capitalize(), (" (%s)" % unit) if unit != "" else ""]
		var row := _slider_row(title, float(s[1]), float(s[2]), step, PieceCatalog.param(p, k), func(v): _param_live(id, k, v))
		var sl: HSlider = row.get_meta("slider")
		sl.drag_started.connect(func(): _drag_from = {"k": k, "v": PieceCatalog.param(builder.piece(id), k)})
		sl.drag_ended.connect(func(_c): _param_drag_end(id, k, sl.value))
		inspector_sliders[k] = sl
		_inspector.add_child(row)
	var yaw_row := _slider_row("Rotation (°)", -180.0, 180.0, 1.0, wrapf(rad_to_deg(float(p["yaw"])), -180.0, 180.0), func(v):
		var q := builder.piece(id)
		if not q.is_empty(): builder.set_piece_xform(id, Vector3(q["pos"]), deg_to_rad(v)))
	_inspector.add_child(yaw_row)
	var row2 := HBoxContainer.new()
	row2.add_child(_button("Copy (Ctrl+D)", func(): builder.select(builder.duplicate_piece(id))))
	row2.add_child(_button("Delete", func(): builder.remove_piece(id)))
	row2.add_child(_button("Focus", func(): builder.fly.focus(builder.nodes[id].global_position) if builder.nodes.has(id) else null))
	_inspector.add_child(row2)
	_make_lip_controls(builder.nodes.has(id) and not builder.nodes[id].get_meta("lips", []).is_empty())


func _make_lip_controls(has_lip: bool) -> void:
	if lip_test == null:
		lip_test = CheckButton.new()
		lip_test.text = "Test this jump at lip speed"
		lip_test.focus_mode = Control.FOCUS_NONE
		lip_test.toggled.connect(func(_on): _apply_lip_test())
	if lip_test.get_parent():
		lip_test.get_parent().remove_child(lip_test)
	if not has_lip:
		if lip_test.button_pressed:
			lip_test.set_pressed_no_signal(false)
			_apply_lip_test()
		return
	_inspector.add_child(HSeparator.new())
	var row := _slider_row("Lip speed (km/h)", 10.0, 70.0, 1.0, float(builder.lip_test.get("kmh", 30.0)), func(_v): _apply_lip_test())
	lip_speed = row.get_meta("slider")
	_inspector.add_child(row)
	_inspector.add_child(lip_test)


func _apply_lip_test() -> void:
	if lip_test.button_pressed and builder.selected >= 0 and lip_speed:
		builder.lip_test = {"id": builder.selected, "kmh": lip_speed.value}
	else:
		builder.lip_test = {}
	builder.ghost.request_restart()


func _param_live(id: int, k: String, v: float) -> void:
	if _drag_from.is_empty():
		builder.set_piece_param(id, k, v)            # typed or clicked: one undo step
	else:
		builder._set_param(id, k, v, true)            # dragging: live, undo step at the end


func _param_drag_end(id: int, k: String, v: float) -> void:
	if _drag_from.is_empty():
		return
	var old: float = _drag_from["v"]
	_drag_from = {}
	builder._set_param(id, k, old, true)
	builder.set_piece_param(id, k, v)


func _on_changed() -> void:
	if builder.selected != _insp_id or (builder.selected >= 0 and not builder.nodes.has(builder.selected)):
		_refresh_inspector()
	elif _drag_from.is_empty() and builder.selected >= 0:
		# undo/redo changed the selected piece: show its values
		var p := builder.piece(builder.selected)
		for k in inspector_sliders:
			var sl: HSlider = inspector_sliders[k]
			var v := PieceCatalog.param(p, k)
			if absf(sl.value - v) > 1e-6:
				sl.set_value_no_signal(v)
				(sl.get_meta("spin") as SpinBox).set_value_no_signal(v)
	_marker_pick.clear()
	for mk in builder.map.markers:
		_marker_pick.add_item("%d" % mk["n"], int(mk["n"]))
		if int(mk["n"]) == builder.active_marker:
			_marker_pick.select(_marker_pick.item_count - 1)


# ------------------------------------------------------------------ status + ride bar
func _build_status() -> void:
	_status = _label("", 13, Color(1, 1, 1, 0.85))
	var w := _wrap(_status, 0.5)
	w.anchor_top = 1.0
	w.anchor_bottom = 1.0
	w.offset_top = -44
	w.offset_left = 12
	add_child(w)
	w.name = "StatusBar"


func _update_status() -> void:
	var hints := {
		"select": "Click a prop, marker or trail point to select · drag to move · R rotate (Shift 15°) · Ctrl+D copy · Del delete · F focus",
		"sculpt": "Drag on the ground to %s · size %.0f m" % [builder.brush["tool"], builder.brush["size"]],
		"path": "Click to add trail points · Enter finish · Backspace undo point",
		"piece": "Click the ground to place: %s (snaps onto trails)" % PieceCatalog.TYPES.get(builder.piece_type, {}).get("label", ""),
		"marker": "Click to place a spawn marker · 1-9 picks the number",
	}
	_status.text = "%s     |  WASD fly · Q/E down/up · right-drag look · wheel zoom · Ctrl+Z/Y undo/redo · Ctrl+S save · Tab ride · Esc exit" % hints.get(builder.tool, "")


func _build_ride_bar() -> void:
	var h := HBoxContainer.new()
	_ride_text = _label("", 14)
	h.add_child(_ride_text)
	h.add_child(_button("Build  (Tab)", func(): builder.set_mode("build")))
	_ride_bar = _wrap(h, 0.45)
	_ride_bar.anchor_left = 0.5
	_ride_bar.anchor_right = 0.5
	_ride_bar.offset_left = -260
	_ride_bar.offset_top = 10
	add_child(_ride_bar)


func _on_mode() -> void:
	var build := builder.is_open and builder.mode == "build"
	visible = builder.is_open
	var list_open := maps_panel != null and maps_panel.visible and build
	for c in get_children():
		if c is Control:
			(c as Control).visible = build
	_ride_bar.visible = builder.is_open and builder.mode == "ride" and not Main.is_touch()
	_ride_text.text = ("%s  ·  R back to the top  ·  Tab: edit your own copy  ·  " % builder.map.name) if builder.as_level \
		else "Riding your map  ·  1-9 spawn markers  ·  R last marker  ·  "
	_toast.visible = true
	if build:
		_set_tool(builder.tool)
	if maps_panel:
		maps_panel.visible = list_open
	if builder.main and builder.main.hud:
		builder.main.hud.visible = not build


func _process(delta: float) -> void:
	if _toast_t > 0.0:
		_toast_t -= delta / maxf(Engine.time_scale, 1e-3)
		if _toast_t <= 0.0:
			_toast.text = ""
	if builder.is_open and builder.mode == "build":
		var g := builder.ghost
		var counts := {"clean": 0, "short": 0, "crash": 0}
		for t in g.touchdowns:
			counts[t["kind"]] += 1
		var st := {"no marker": "Place a spawn marker for the ghost to start from.", "riding": "Riding...", "finished": "Finished.",
			"crashed": "Crashed.", "stopped": "Stopped.", "idle": "Waiting..."}
		var txt: String = st.get(g.status, g.status)
		if not builder.lip_test.is_empty():
			txt = "Testing the selected jump at %d km/h. " % roundi(builder.lip_test["kmh"]) + txt
		if not g.touchdowns.is_empty():
			txt += "\nLandings: %d clean, %d short, %d crash" % [counts["clean"], counts["short"], counts["crash"]]
		if not g.lip_speeds.is_empty():
			txt += "\nLip speeds: " + ", ".join(g.lip_speeds.map(func(l): return "%d" % roundi(l["kmh"]))) + " km/h"
		_ghost_label.text = txt


# ------------------------------------------------------------------ map list
func _build_maps() -> void:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(520, 0)
	v.add_child(_label("Your maps", 20))
	_map_list = ItemList.new()
	_map_list.custom_minimum_size = Vector2(500, 220)
	_map_list.item_activated.connect(func(_i): _open_selected())
	v.add_child(_map_list)
	var row := HBoxContainer.new()
	row.add_child(_button("Open", _open_selected))
	row.add_child(_button("Delete", _delete_selected))
	row.add_child(_button("Export current", func():
		var where := BuilderStorage.export_file(builder.map)
		toast("Exported: " + where)))
	row.add_child(_button("Import...", func():
		BuilderStorage.import_file(func(m: BuilderMap):
			if m:
				builder.open(m)
				builder.save()
				maps_panel.visible = false
				toast("Imported " + m.name)
			else:
				toast("That file isn't a map"))))
	v.add_child(row)
	var rn := HBoxContainer.new()
	_rename = LineEdit.new()
	_rename.placeholder_text = "Name of the current map"
	_rename.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rn.add_child(_rename)
	rn.add_child(_button("Rename current", func():
		if _rename.text.strip_edges() != "":
			builder.map.name = _rename.text.strip_edges()
			builder.save()
			_fill_maps()))
	v.add_child(rn)
	v.add_child(HSeparator.new())
	v.add_child(_label("New map", 16))
	var g := GridContainer.new()
	g.columns = 4
	g.add_child(_label("Name", 13))
	new_name = LineEdit.new()
	new_name.text = "New map"
	new_name.custom_minimum_size = Vector2(160, 0)
	g.add_child(new_name)
	g.add_child(_label("Slope (%)", 13))
	new_slope = _spin(0, 15, 1, 4)
	g.add_child(new_slope)
	g.add_child(_label("Width (m)", 13))
	new_size_x = _spin(50, 200, 10, 100)
	g.add_child(new_size_x)
	g.add_child(_label("Length (m)", 13))
	new_size_z = _spin(50, 300, 10, 150)
	g.add_child(new_size_z)
	v.add_child(g)
	var row3 := HBoxContainer.new()
	create_button = _button("Create", _create)
	row3.add_child(create_button)
	row3.add_child(_button("Close", func(): maps_panel.visible = false))
	v.add_child(row3)
	maps_panel = _wrap(v, 0.85)
	maps_panel.anchor_left = 0.5
	maps_panel.anchor_right = 0.5
	maps_panel.anchor_top = 0.5
	maps_panel.anchor_bottom = 0.5
	maps_panel.offset_left = -270
	maps_panel.offset_top = -250
	maps_panel.visible = false
	add_child(maps_panel)


func _spin(lo: float, hi: float, step: float, v: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = v
	return s


func show_maps() -> void:
	_fill_maps()
	_rename.text = builder.map.name if builder.map else ""
	maps_panel.visible = true


func _fill_maps() -> void:
	_map_list.clear()
	for e in BuilderStorage.list():
		var dt := Time.get_datetime_string_from_unix_time(int(e["modified"]), true)
		var i := _map_list.add_item("%s    %d x %d m    %s" % [e["name"], int(e["size"].x), int(e["size"].y), dt])
		_map_list.set_item_metadata(i, e["path"])


func _open_selected() -> void:
	var sel := _map_list.get_selected_items()
	if sel.is_empty():
		return
	var m := BuilderStorage.load(String(_map_list.get_item_metadata(sel[0])))
	if m:
		builder.save()
		builder.open(m)
		maps_panel.visible = false


func _delete_selected() -> void:
	var sel := _map_list.get_selected_items()
	if sel.is_empty():
		return
	var path := String(_map_list.get_item_metadata(sel[0]))
	BuilderStorage.delete(path)
	if builder.map and builder.map.file == path:
		builder.map.file = ""
	_fill_maps()


func _create() -> void:
	builder.save()
	var m := BuilderMap.new_plot(new_size_x.value, new_size_z.value, new_slope.value / 100.0)
	m.name = new_name.text.strip_edges() if new_name.text.strip_edges() != "" else "New map"
	builder.open(m)
	builder.save()
	maps_panel.visible = false
	toast("New map: " + m.name)
