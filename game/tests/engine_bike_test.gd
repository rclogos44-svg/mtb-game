extends SceneTree
## Branch engine-bike-compare: V swaps in the Claude Engine bike and rider,
## driven by the real bike, without touching physics or controls.
##   godot --headless --path game --fixed-fps 120 -s tests/engine_bike_test.gd
var fails := 0
func check(n: String, ok: bool, d := "") -> void:
	print(("PASS " if ok else "FAIL ") + n + "  " + d)
	if not ok: fails += 1
func _initialize(): _run.call_deferred()
func _run():
	var main: Main = load("res://main.tscn").instantiate()
	root.add_child(main)
	for i in 3: await physics_frame
	var ev: Node3D = main.bike.get_node("EngineVisual")
	check("game's own bike shows by default", not ev.visible and main.bike.get_node("Visual").visible)
	for down in [true, false]:
		var e := InputEventKey.new(); e.keycode = KEY_V; e.physical_keycode = KEY_V; e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	check("V shows the engine bike instead", ev.visible and not main.bike.get_node("Visual").visible)
	main.bike.autopilot = func(_b, t): return {"pedal": 1.0, "steer": 0.4 if t > 2.0 else 0.0}
	var worst := 0.0
	for i in 600:
		await physics_frame
		worst = maxf(worst, ev.rider.foot_error())
	check("it rolls with the real bike, feet on pedals", ev.rider.speed > 3.0 and ev.rider.crank_angle > 5.0 and worst < 0.01,
		"speed %.1f crank %.1f foot %.4f" % [ev.rider.speed, ev.rider.crank_angle, worst])
	check("and leans into the turn", absf(ev.rider.lean) > 0.05, "lean %.2f" % ev.rider.lean)
	# in the air: no lean from spinning (a 360 must not pin the lean at 45°)
	main.bike.reset_bike(Transform3D(Basis(), main.bike.global_position + Vector3(0, 30, 0)))
	await physics_frame
	await physics_frame
	main.bike.angular_velocity = Vector3(0, 6.0, 0)
	main.bike.linear_velocity = -main.bike.global_transform.basis.z * 10.0
	await physics_frame
	await physics_frame
	check("no lean from spinning in the air", absf(ev.rider.lean) < 1e-4, "lean %.2f" % ev.rider.lean)
	# a crash: the game's ragdoll is what the camera follows, so show it
	main.bike.reset_bike(Transform3D(Basis(), Vector3(0, 0.05, 0)))
	for i in 80: await physics_frame
	main.bike.bail("test")
	for i in 3: await physics_frame
	check("a crash shows the game's ragdoll, not a seated engine rider", main.bike.bailed and not ev.rider.visible
		and main.bike.get_node("Visual").visible, "bailed %s" % main.bike.bailed)
	print("RESULT: %s" % ("OK" if fails == 0 else "FAILED"))
	quit(1 if fails else 0)
