extends SceneTree
## godot --headless --path game --fixed-fps 120 -s tests/redpine.gd
## Ride the actual game scene from rest, without hopping or steering.
var main: Main
var bike: Bike
var airborne := false
var start := 0.0
var landed := 0
var ticks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	bike = main.bike
	bike.autopilot = func(_bike, _time): return {"pedal": 1.0}
	if not bike.landing_assist or not bike.find_child("Goggles", true, false):
		push_error("Missing landing assist or goggles")
		quit(1)


func _physics_process(_dt: float) -> bool:
	if not bike:
		return false
	ticks += 1
	var u := -bike.position.z
	var air := not (bike.rear.contact or bike.front.contact)
	if air and not airborne:
		start = u
	if not air and airborne and u-start > 8.0:
		var face: Vector2 = main.park.faces[landed]
		print("Jump %d: %.1f m flight, %.2f m into %.1f m landing" % [landed+1,u-start,u-face.x,face.y-face.x])
		if u < face.x+0.5 or u > face.y-1.0:
			push_error("Missed the straight landing")
			quit(1)
			return false
		landed += 1
	airborne = air
	if bike.bailed or ticks > 4500:
		push_error("Run failed after %d jumps: %s" % [landed,bike.bail_reason])
		quit(1)
	elif u > main.park.faces[-1].y+12:
		quit(0 if landed == 5 else 1)
	return false
