extends SceneTree
## godot --headless --path game --fixed-fps 120 -s tests/session_test.gd -- --touch
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, title: String) -> void:
	print(("PASS " if ok else "FAIL ")+title)
	if not ok: failures += 1

func tap(button: TouchScreenButton) -> void:
	for down in [true,false]:
		var ev := InputEventScreenTouch.new()
		ev.index = 1
		ev.position = root.get_final_transform()*(button.position+button.texture_normal.get_size()*0.5)
		ev.pressed = down
		Input.parse_input_event(ev)
		for i in 3: await physics_frame

func run() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var session = main.get_node("RideSession")
	for i in 60: await physics_frame
	for key in session.dyes:
		check(not session.dyes[key].is_empty(),key+" has a material")
	await tap(session.tc.buttons.line)
	check(main.park.lane==2,"phone line selection")
	await tap(session.tc.buttons.cycle)
	check(session.style.selected==1,"phone trick picker")
	main.bike.linear_velocity = Vector3(0,0,-6)
	await physics_frame
	session.mark()
	check(not session.checkpoint.is_empty(),"marker saved")
	session.toggle()
	await process_frame
	check(session.panel.visible and paused,"pause menu")
	session.kit_tab.pressed.emit()
	await process_frame
	check(session.kit_grid.visible and not session.ride_grid.visible,"kit tab")
	session.details.pressed.emit()
	check(main.hud.telemetry,"telemetry toggle")
	session.kit_tab.pressed.emit()
	check(session.ride_grid.visible and not session.kit_grid.visible,"ride tab")
	session.toggle()
	session.retry()
	for i in 4: await physics_frame
	check(absf(main.bike.linear_velocity.z+6)<1.0,"marker entry speed")
	for i in 12: await physics_frame
	var pos: Vector3 = main.bike.position
	session.play()
	for i in 8: await process_frame
	check(session.replay and session.cursor>0,"replay advances")
	session.toggle()
	check(not paused and pos.distance_to(main.bike.position)<0.01,"replay returns to same spot")
	main.cam.mode = 3
	for i in 10: await process_frame
	check(not main.cam.cam.get_cull_mask_value(19),"helmet camera hides goggles")
	main.cam.mode = 0
	for move in session.style.MOVES.size():
		session.style.selected=move
		main.bike.reset_bike(Transform3D(Basis(),Vector3(0,8,0)))
		for i in 4: await physics_frame
		await tap(session.tc.buttons.stunt)
		for i in 120: await physics_frame
		check(session.style.MOVES[move] in session.style.combo,session.style.MOVES[move])
	print("Failures ",failures)
	quit(1 if failures else 0)
