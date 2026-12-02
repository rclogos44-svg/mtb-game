extends Node3D
## Comparison only (branch engine-bike-compare): the Claude Engine's stylized
## bike and rider, driven by the real bike's speed and turn rate. V switches
## between it and the game's own bike and rider. Physics and controls are
## unchanged.

var bike: Bike
var rider: BikeRider


func _ready() -> void:
	bike = get_parent() as Bike
	rider = BikeRider.new()
	rider.name = "EngineBikeRider"
	add_child(rider)
	visible = false


func _physics_process(dt: float) -> void:
	if bike == null or not visible:
		return
	# a crash: the game's ragdoll takes over (it's what the camera follows)
	var own := bike.get_node_or_null("Visual") as Node3D
	rider.visible = not bike.bailed
	if own:
		own.visible = bike.bailed
	if bike.bailed:
		return
	var fwd := -bike.global_transform.basis.z
	rider.speed = bike.linear_velocity.dot(fwd)
	# lean into turns only with a wheel on the ground (spins in the air aren't turns)
	rider.yaw_rate = bike.angular_velocity.y if (bike.rear.contact or bike.front.contact) else 0.0
	# the physics bike already rolls as it turns; take that roll out so the
	# engine's own lean (from speed and turn rate) is the lean you see
	var roll := asin(clampf(bike.global_transform.basis.x.y, -1.0, 1.0))
	rotation.z = -roll
	rider.step(dt)


func show_engine(on: bool) -> void:
	visible = on
	var own := bike.get_node_or_null("Visual") as Node3D
	if own:
		own.visible = not on or bike.bailed
