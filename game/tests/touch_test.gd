extends SceneTree
## Phone controls: one joystick steers, pedals and throws flips.
##   godot --headless --path game --fixed-fps 120 -s tests/touch_test.gd -- --touch

var fails := 0
var main: Node
var tc: Node


func check(name: String, ok: bool, detail: String) -> void:
	print(("PASS " if ok else "FAIL ") + name + "  " + detail)
	if not ok:
		fails += 1


func _initialize() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func touch(pos: Vector2, pressed: bool, idx := 0) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.pressed = pressed
	ev.position = root.get_final_transform() * pos       # screen pixels, like a real finger
	Input.parse_input_event(ev)


func drag(pos: Vector2, idx := 0) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = root.get_final_transform() * pos
	Input.parse_input_event(ev)


func frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	await frames(5)
	tc = main.get_node("TouchControls")
	var bike: Bike = main.bike
	var sz: Vector2 = root.get_visible_rect().size
	var c := Vector2(sz.x * 0.2, sz.y * 0.7)        # where the left thumb lands
	var r: float = tc.STICK_RADIUS
	check("one joystick, no d-pad", tc.has_method("stick_vector") and not tc.buttons.has("left") and not tc.buttons.has("up"), "")
	check("pump button", tc.buttons.has("pump") and tc.buttons["pump"].action == "pump", "")

	touch(c, true)
	drag(c + Vector2(-r, 0))
	await frames(3)
	check("stick left steers left", Input.get_action_strength("steer_left") > 0.9 and Input.get_action_strength("steer_right") == 0.0,
		"steer_left %.2f" % Input.get_action_strength("steer_left"))
	drag(c + Vector2(r * 0.7, r * 0.7))
	await frames(3)
	check("stick down-right: steer right and lean back", Input.get_action_strength("steer_right") > 0.5 and Input.get_action_strength("tilt_back") > 0.5,
		"steer_right %.2f, tilt_back %.2f" % [Input.get_action_strength("steer_right"), Input.get_action_strength("tilt_back")])
	drag(c + Vector2(0, -r))
	await frames(3)
	check("stick up on the ground pedals", bike.in_pedal > 0.9 and bike.in_tilt == 0.0, "pedal %.2f, tilt %.2f" % [bike.in_pedal, bike.in_tilt])
	drag(c + Vector2(r * 0.05, 0))
	await frames(3)
	check("small wobbles in the middle do nothing", Input.get_action_strength("steer_right") == 0.0 and bike.in_pedal == 0.0, "")
	touch(c, false)
	await frames(3)
	check("letting go centres everything", Input.get_action_strength("steer_left") == 0.0 and Input.get_action_strength("tilt_back") == 0.0 and Input.get_action_strength("stick_up") == 0.0, "")

	# in the air: still holding up from the run-in doesn't throw a frontflip...
	bike.reset_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))
	await frames(30)
	touch(c, true)
	drag(c + Vector2(0, -r))
	await frames(5)
	bike.global_position.y += 6.0
	bike.linear_velocity = Vector3(0, 5, -8)
	await frames(10)
	check("held up through takeoff: no frontflip", bike.in_tilt == 0.0 and bike.in_pedal == 0.0, "tilt %.2f" % bike.in_tilt)
	# ...but let go and push up again and it does
	drag(c)
	await frames(2)
	drag(c + Vector2(0, -r))
	await frames(2)
	check("push up again in the air: frontflip", bike.in_tilt < -0.9, "tilt %.2f" % bike.in_tilt)
	drag(c + Vector2(0, r))
	await frames(2)
	check("pull down in the air: backflip", bike.in_tilt > 0.9, "tilt %.2f" % bike.in_tilt)
	touch(c, false)
	await frames(2)

	# a second finger on the right side (pedal) doesn't move the stick
	touch(c, true, 0)
	var pb: TouchScreenButton = tc.buttons["pedal"]
	var pp: Vector2 = pb.position + pb.texture_normal.get_size() * 0.5
	touch(pp, true, 1)
	await frames(2)
	check("other thumb works the buttons, stick stays centred", Input.is_action_pressed("pedal") and Input.get_action_strength("steer_left") == 0.0 and Input.get_action_strength("steer_right") == 0.0, "")
	touch(pp, false, 1)
	touch(c, false, 0)

	print("RESULT: %s (%d failed)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(1 if fails else 0)
