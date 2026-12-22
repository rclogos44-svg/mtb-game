extends SceneTree
## godot --headless --path game --fixed-fps 120 -s tests/whip_transfer.gd -- --touch
## Hold a real touch through the first jump, then steer across without LINE.
var main: Main
var bike: Bike
var visual
var button: TouchScreenButton
var ticks := 0
var held := 0.0
var hand := 0.0
var foot := 0.0
var pressed := false
var released := false
var crossed := false
var pulled_back := false
var early := OS.get_environment("RELEASE")=="early"

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	bike = main.bike
	visual = bike.get_node("Visual")
	button = main.get_node("TouchControls").buttons.stunt
	bike.autopilot = func(_b,_t):
		var u := -bike.position.z
		return {"pedal":1.0,"steer":-1.0 if u>166 and u<187 else 0.0}

func touch(down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 1
	ev.position = root.get_final_transform()*(button.position+button.texture_normal.get_size()*0.5)
	ev.pressed = down
	Input.parse_input_event(ev)

func _physics_process(dt: float) -> bool:
	if not bike: return false
	var u := -bike.position.z
	ticks+=1
	if u>112 and not pressed:
		touch(true)
		pressed = true
	if visual.style.whipping():
		held += dt
		hand = maxf(hand,visual.hand_miss)
		foot = maxf(foot,visual.foot_miss)
	if not released and ((early and held>=0.58) or u>136):
		touch(false)
		released = true
	if u>165 and main.park.lane==2: crossed = true
	if crossed and main.park.lane!=2: pulled_back = true
	if u>259 or ticks>2900 or bike.bailed:
		var duration_ok := held>0.85 and held<1.10 if early else held>1.4
		var ok := duration_ok and crossed and not pulled_back and not bike.bailed and u>259
		print("Whip %.2fs, grip error %.4fm, pedal error %.4fm, transfer %s" % [held,hand,foot,crossed and not pulled_back])
		quit(0 if ok and hand<0.01 and foot<0.01 and visual.style.total==120 else 1)
	return false
