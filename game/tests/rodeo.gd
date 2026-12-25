extends SceneTree
## Exercise a diagonal launch in both directions on the first table.
var main: Main
var bike: Bike
var run_index := 0
const GOALS := [[1,1],[2,2],[2,1],[1,2]]
var side := 1.0
var turns := Vector2.ZERO
var lowest := 1.0
var phase := 0.0
var miss := 0.0
var ticks := 0

func _initialize():
	run.call_deferred()

func run():
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	bike = main.bike
	bike.autopilot = func(b,_t):
		var diagonal := 0.70 if b.air_time>0.02 and b.air_time<1.4 else 0.0
		var tap: bool = b.air_time<0.32
		return {"pedal":1.0,"steer":side*diagonal if tap or GOALS[run_index][0]==2 else 0.0,
			"tilt":diagonal if tap or GOALS[run_index][1]==2 else 0.0}

func _physics_process(_dt):
	if not bike: return false
	ticks += 1
	if bike._reset_pending: return false
	var visual = bike.get_node("Visual")
	if bike.rodeo_side!=0:
		turns = Vector2(bike.spin_turns,bike.flip_turns)
		lowest = minf(lowest,bike.global_basis.y.y)
		phase = maxf(phase,bike.rodeo_phase)
		miss = maxf(miss,maxf(visual.hand_miss,visual.foot_miss))
	if -bike.position.z>144 or ticks>8500 or bike.bailed:
		print("Turns ",turns," side ",side," inversion ",lowest," phase ",phase," miss ",miss," score ",visual.style.total," bail ",bike.bailed)
		var goal := Vector2(GOALS[run_index][0],GOALS[run_index][1])
		if turns.distance_to(goal)>0.01 or bike.bailed or lowest> -0.75 or phase<0.99 or miss>0.015 or visual.style.total<goal.x*250+goal.y*330 or ticks>8500:
			quit(1)
		elif run_index==GOALS.size()-1:
			quit()
		else:
			run_index += 1
			side *= -1.0
			turns = Vector2.ZERO
			lowest = 1
			phase = 0
			miss = 0
			main.get_node("RideSession").restart()
	return false
