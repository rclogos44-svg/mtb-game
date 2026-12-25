extends SceneTree
## Exercise a diagonal launch in both directions on the first table.
var main: Main
var bike: Bike
var side := 1.0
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
		var diagonal := 0.70 if b.air_time>0.02 and b.air_time<0.32 else 0.0
		return {"pedal":1.0,"steer":side*diagonal,"tilt":diagonal}

func _physics_process(_dt):
	if not bike: return false
	ticks += 1
	if bike._reset_pending: return false
	var visual = bike.get_node("Visual")
	if bike.rodeo_side!=0:
		lowest = minf(lowest,bike.global_basis.y.y)
		phase = maxf(phase,bike.rodeo_phase)
		miss = maxf(miss,maxf(visual.hand_miss,visual.foot_miss))
	if -bike.position.z>144 or ticks>4000 or bike.bailed:
		print("Side ",side," inversion ",lowest," phase ",phase," miss ",miss," score ",visual.style.total," bail ",bike.bailed)
		if bike.bailed or lowest> -0.75 or phase<0.99 or miss>0.015 or visual.style.total<580 or ticks>4000:
			quit(1)
		elif side<0:
			quit()
		else:
			side = -1.0
			lowest = 1
			phase = 0
			miss = 0
			main.get_node("RideSession").restart()
	return false
