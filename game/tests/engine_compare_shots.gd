extends SceneTree
## Before/after pictures: the game's bike and rider vs the Claude Engine's.
##   xvfb-run ... -s tests/engine_compare_shots.gd -- OUTDIR
var out := ""
var steer := 0.0
func _initialize():
	out = OS.get_cmdline_user_args()[0]
	_run.call_deferred()
func snap(n):
	for i in 3: await process_frame
	root.get_viewport().get_texture().get_image().save_png(out.path_join(n + ".png"))
func _run():
	var main: Main = load("res://main.tscn").instantiate()
	root.add_child(main)
	main.process_mode = Node.PROCESS_MODE_PAUSABLE
	for i in 3: await physics_frame
	var ev: Node3D = main.bike.get_node("EngineVisual")
	main.bike.autopilot = func(_b, _t): return {"pedal": 1.0, "steer": steer}
	for shot in [["straight_side", 0.0, 1, 300], ["turn_chase", 0.12, 0, 150]]:
		steer = shot[1]
		main.cam.set("mode", shot[2])
		for i in shot[3]: await physics_frame
		paused = true
		ev.call("show_engine", false)
		await snap("before_" + shot[0])
		ev.call("show_engine", true)
		ev.call("_physics_process", 0.0)
		await snap("after_" + shot[0])
		ev.call("show_engine", false)
		paused = false
	quit()
