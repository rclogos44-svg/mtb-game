extends SceneTree
## Run at 120 Hz with --touch. Hold through a real landing on the first table.
var main: Main
var bike: Bike
var visual
var button: TouchScreenButton
var move := 0
var pressed := false
var duration := 0.0
var hand_error := 0.0
var foot_error := 0.0
var failed := false
var turns := 1
var ticks := 0

func _initialize():
	run.call_deferred()

func run():
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	bike = main.bike
	visual = bike.get_node("Visual")
	button = main.get_node("TouchControls").buttons.stunt
	bike.autopilot = func(_b,_t): return {"pedal":1.0}

func touch(down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 1
	ev.position = root.get_final_transform()*(button.position+button.texture_normal.get_size()*0.5)
	ev.pressed = down
	Input.parse_input_event(ev)

func _physics_process(dt: float) -> bool:
	if not bike: return false
	ticks += 1
	if ticks>14000 or bike.bailed:
		quit(1)
		return false
	if bike._reset_pending: return false
	var u := -bike.position.z
	var style = visual.style
	if u>112 and not pressed:
		style.selected = move
		touch(true)
		pressed = true
	if style.active==move:
		duration += dt
		turns = maxi(turns,style.turns_left)
		if move not in [3,5]: hand_error=maxf(hand_error,visual.hand_miss)
		if move not in [4,6,7]: foot_error=maxf(foot_error,visual.foot_miss)
		if bike.front.contact or bike.rear.contact: failed = true
	if u>144:
		touch(false)
		var ok: bool = duration>1.05 and style.active==-1 and style.total==style.VALUE[move]
		if move in [3,4]: ok = ok and turns>=2
		ok = ok and hand_error<0.015 and foot_error<0.015
		print("%s %s  %.2fs  turns %d  hands %.3f  feet %.3f  score %d" % ["PASS" if ok else "FAIL",style.MOVES[move],duration,turns,hand_error,foot_error,style.total])
		failed = failed or not ok
		move+=1
		if move==8:
			quit(1 if failed else 0)
			return false
		main.get_node("RideSession").restart()
		pressed = false
		duration = 0
		turns = 1
		hand_error = 0
		foot_error = 0
	return false
