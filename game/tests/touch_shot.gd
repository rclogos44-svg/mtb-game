extends SceneTree
## Renders the phone layout:  xvfb-run godot --path game -s tests/touch_shot.gd -- OUT.png --touch
func _initialize():
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred(main)
func _run(main):
	for i in 120: await process_frame
	# a thumb on PEDAL and the other pushing the joystick up-left, as a player would
	var tc = main.get_node("TouchControls")
	var b: TouchScreenButton = tc.buttons["pedal"]
	var ft: Transform2D = root.get_final_transform()
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.pressed = true
	ev.position = ft * (b.position + b.texture_normal.get_size() * 0.5)
	Input.parse_input_event(ev)
	var sz: Vector2 = root.get_visible_rect().size
	var c := Vector2(260, sz.y - 250)
	var t2 := InputEventScreenTouch.new()
	t2.index = 1
	t2.pressed = true
	t2.position = ft * c
	Input.parse_input_event(t2)
	var d := InputEventScreenDrag.new()
	d.index = 1
	d.position = ft * (c + Vector2(-60, -60))
	Input.parse_input_event(d)
	for i in 150: await process_frame
	print("pedal pressed: ", Input.is_action_pressed("pedal"), " steer_left: ", Input.get_action_strength("steer_left"), " speed ", main.bike.speed_kmh(), " steer ", main.bike.steer_angle)
	root.get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0])
	quit()
