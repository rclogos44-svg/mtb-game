extends SceneTree
## LANE=0,1,2 godot --headless --fixed-fps 120 -s tests/redpine.gd
## Set SKIP=1 to prove that coasting cases the first marked gap.
var bike: Bike
var park
var previous := false
var start := 0.0
var last := -1
var ticks := 0
var hits := 0
var failed := false
var skip := OS.get_environment("SKIP")=="1"
var main: Main

func _initialize():
	run.call_deferred()

func run():
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	park = main.park
	park.lane = int(OS.get_environment("LANE"))
	bike = main.bike
	bike.autopilot = func(_b,_t):
		var d = park.countdown
		return {"pedal":1.0,"hop":d>17 and d<19 and park.cue() and not skip}

func _physics_process(_dt):
	if not bike: return false
	ticks += 1
	var u := -bike.position.z
	var i: int = park.index_at(u)
	var air := not (bike.front.contact or bike.rear.contact)
	if air and not previous:
		start = u
	if not air and previous and u-start>12 and i!=last and absf(start-park.lip(i))<3:
		var kind = park.ROUTES[park.lane][i]
		var spec = park.SPECS[kind]
		var dist: float = u-park.lip(i)-spec[2]
		var x: float = bike.position.x-park.lane_x(u,park.lane)
		var ok := dist>0.5 and dist<10 and absf(x)<3.5
		if skip and spec[5]: ok = dist<0.5
		if not ok: failed = true
		print("%s %02d %s  %.2f m onto face, offset %.2f" % ["PASS" if ok else "FAIL",i+1,kind,dist,x])
		last = i
		hits += 1
	previous = air
	if skip and bike.bailed:
		print("Gap check ", bike.bail_reason)
		quit(0 if bike.bail_reason=="short on POP gap" and not failed else 1)
		return false
	if bike.bailed or ticks>22000 or u>park.FINISH:
		print("Finish ",hits," / 14 in ",ticks/120.0," s. ",bike.bail_reason)
		quit(1 if failed or hits!=14 or u<=park.FINISH else 0)
	return false
