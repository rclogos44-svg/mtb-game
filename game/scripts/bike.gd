class_name Bike
extends RigidBody3D
## Bike + rider as one rigid body riding on two simulated wheels.
##
## Each wheel finds the ground with a ray, works out how far its suspension
## must compress to sit on it (using a torus-shaped tyre, so leaning is right),
## and pushes back with the real spring + damper force:
##   rear  : coil shock driven through the linkage (leverage from geometry.json)
##   front : air fork along the steering axis
## Tyre grip uses a friction circle, so braking, pedalling and cornering share
## the same limit. Pedalling torque, cadence and crank angle are tracked so the
## rider's legs can follow the real cranks.

const GEO_PATH := "res://assets/geometry.json"
const TYRE_TUBE := 0.0275          # tyre cross-section radius (m)
const TYRE_RATE := 120000.0       # tyre vertical stiffness (N/m), ~120 N/mm for a 2.4" tyre
const TYRE_DAMP := 1200.0       # tyre casing soaks up a lot; no trampoline
const REAR_UNSPRUNG := 4.5        # kg at the axle: wheel, tyre, cassette, part of the swingarm
const FRONT_UNSPRUNG := 3.5       # kg: wheel, tyre, fork lowers
const WHEEL_SUBSTEPS := 8
const RIDER_LEG_DAMPING := 3200.0
const BAIL_RESPAWN := 3.0         # s before you're put back after a crash
const SPIN_OUT := 13.2            # m/s (~47 km/h): faster than this you can't pedal
const BOTTOM_OUT_DAMP := 9000.0   # N per m/s at full travel
const PUMP_GAIN := 0.35           # instinctive pump on big landings: this share of gravity down the slope
const PUMP_PUSH := 1.2           # a full leg-and-arm push presses about this much extra body weight onto the tyres
const PUMP_STROKE := 0.4         # s to straighten the legs (one push), and again to bend them back
const WHEELIE_LIFT := 1150.0     # N m pull to get the front up
const WHEELIE_HOLD := 330.0       # N m lean-back while riding it (fades as it comes up)
const WHEELIE_BRAKE := 1400.0     # N m nose-down from the rear brake
const FLIP_TORQUE := 250.0        # N m the rider can throw into a flip
const SPIN_TORQUE := 170.0        # N m for spins
const SPIN_COMMIT := 0.22         # s after leaving the ground a spin still counts as "thrown off the lip"
const LATE_SPIN_SHARE := 0.3      # a spin started later in the air only gets this much of the torque...
const LATE_SPIN_RATE := 1.1       # ...and tops out at this many rad/s (nothing to push against)
const MAX_FLIP_RATE := 4.5
const ASSIST_MAX := 1.0           # m/s^2: most the landing assist ever nudges the flight (about drag's size)
const ASSIST_REACH := 4.0         # m along the flight line it looks for a better spot to land
const ASSIST_FLAT := deg_to_rad(8.0)    # ground falling away less than this is "flat": a bad place to land a jump
const ASSIST_SLOPE := deg_to_rad(15.0)  # ...and more than this is a landing worth aiming for
const SLIDE_START := deg_to_rad(14.0)  # tyres pointing this far off the way you're going: they've let go
const SLIDE_END := deg_to_rad(4.0)     # ...and bite again once lined back up within this
const SLIDE_GRIP := 0.6           # share of full grip a sliding tyre still gives (it scrubs, it doesn't stop you dead)
const SKID_TURN_SLIP := deg_to_rad(32.0)  # how far a skid turn swings the back out
const SLIDE_STRAIGHTEN := 2.6     # 1/s: how fast the rider steers the bike back in line with the slide        # rad/s: a flip takes about 1.4 s
## 12-speed 10-51 cassette, smallest gear last
const CASSETTE := [51, 45, 39, 33, 28, 24, 21, 18, 16, 14, 12, 10]  # N per m/s: the rider's legs and arms on a landing
const TYRE_RELAX_LEN := 0.25      # m
const MAX_LEAN := 0.21            # rad (12 deg): the bike only tips a little into turns
const BANK_FOLLOW := 0.9         # how square to a berm's surface the bike sits
const LEAN_SHARE := 0.3           # of the lean the turn would physically ask for
const STEER_LAT_G_TAP := 0.35     # g of cornering when the key has just been pressed
const STEER_LAT_G_HELD := 0.85    # g once it has been held for STEER_BUILD_TIME
const STEER_BUILD_TIME := 0.35    # s
const LEAN_RATE := 3.0            # rad/s the rider can roll the bike
const MAX_LEAN_TORQUE := 5200.0   # N m
const MAX_ROLL_RATE_GROUND := 3.0 # rad/s
const YAW_ASSIST := 120.0         # N m per rad/s of turn-rate error
const YAW_ASSIST_MAX := 560.0     # N m
const BERM_G_MAX := 1.3           # extra g a steep berm can add to a held turn
const GRAV := 9.81
## Ray angles round the tyre from straight down (+ = ahead of the axle).
const WHEEL_RAY_ANGLES := [-0.9, -0.6, -0.35, -0.15, 0.0, 0.15, 0.35, 0.6, 0.9]

@export_group("Rider")
@export var rider_mass := 75.0
@export var bike_mass := 15.0
@export_group("Suspension")
@export_range(0.1, 0.4) var rear_sag := 0.24
@export_range(0.1, 0.35) var fork_sag := 0.17
@export_range(0.05, 1.0) var compression_damping := 0.40   ## fraction of critical (low speed)
@export_range(0.1, 1.5) var rebound_damping := 0.95
@export_group("Tyres and drive")
@export var tyre_grip := 1.05
@export var max_drive_force := 330.0
@export var max_power := 1000.0
@export var brake_force := 1150.0
@export_group("Handling")
@export var lean_stiffness := 9000.0
@export var lean_damping := 1100.0
@export var rider_pitch_damping := 160.0
@export_group("Air")
@export var air_roll_stiffness := 450.0
@export var air_roll_damping := 90.0
@export var air_yaw_damping := 30.0
@export var air_pitch_stiffness := 220.0
@export var air_pitch_damping := 40.0
@export var one_wheel_recovery := 900.0
## A rider can't spin the bike faster than this about its roll / yaw axes (rad/s).
@export var max_twist_rate := 3.8

var geo: Dictionary
var linkage: RearLinkage
var shock: Suspension.CoilSpring
var shock_damper := Suspension.Damper.new()
var fork: Suspension.AirSpring
var fork_damper := Suspension.Damper.new()

var wheel_r := 0.335
var rear := Wheel.new()
var front := Wheel.new()

# rest geometry in the bike's local space (Godot axes: forward = -Z)
var rear_axle_local: Vector3
var front_axle_local: Vector3
var steer_axis_local: Vector3
var steer_origin_local: Vector3
var rear_static_load := 0.0
var front_static_load := 0.0

# controls
var in_pedal := 0.0
var in_brake := 0.0
var in_steer := 0.0
var in_hop := false
var in_tilt := 0.0         ## +1 = lean back / nose up (wheelie, backflip), -1 = forward
var gear := 0              ## index into CASSETTE
var wheelie := false       ## front up on purpose
var bailed := false        ## crashed: rider off, waiting to respawn
var bail_time := 0.0
var bail_reason := ""
var frame_contact_time := 0.0
signal bailed_signal(velocity: Vector3)
signal unbailed_signal
## Set to a Callable(bike, time) -> Dictionary to drive the bike without input (tests).
var course: Node
var restart_motion := {}
var autopilot: Callable
var landing_assist := true  ## gently steer the flight toward the landing slope
var in_pump := 0.0          ## 0..1: rider pushing the bike down into the ground
var pump_ext := 0.0
var _stick_up_pedal := false  ## the phone stick's "up" is still pedalling from before takeoff         ## 0 = legs bent, 1 = straightened by a pump
var bank_lean := 0.0       ## lean (rad) from the ground tilting across the bike (berms)
var last_lat_g := 0.0      ## cornering the steering is asking for (g), for tests

var steer_angle := 0.0
## What the rider's hands do with the bars (drawn): the path angle plus what
## the tyre's slip and the rider's steering input add on top of it.
var bar_angle := 0.0
var steer_hold := 0.0      ## 0..1, how long the current turn has been held
var steer_smooth := 0.0    ## eased steering input
var steer_hold_dir := 0.0
var crank_angle := 0.0
var cadence_rpm := 0.0
var hop_charge := 0.0
var lean_target := 0.0     ## rad, + = leaning left
var weight_back := 0.0      ## 0..1, rider shifting back under braking
var sim_time := 0.0
var air_time := 0.0          ## s since both wheels left the ground
var spin_thrown := false
var rodeo_side := 0.0
var rodeo_phase := 0.0
var _rodeo_start := Basis.IDENTITY
var _rodeo_finish := Basis.IDENTITY
var _rodeo_duration := 0.0
var spin_turns := 0.0
var flip_turns := 0.0
var _spin_goal := 1
var _flip_goal := 1
var _axis_bank := 0.0
var assist_accel := Vector3.ZERO   ## the landing assist's current nudge (m/s^2)
var _assist_timer := 0.0
var _land_n := Vector3.ZERO       ## ground normal where the flight is predicted to come down
var _land_at := -1.0              ## sim_time of that touchdown
var sliding := false         ## crossed up on the ground: tyres skating sideways (a drift)
var skid_turn := false       ## full brake + hard steer at speed: rear locked, back swung out
var slip_angle := 0.0        ## rad between where the bike points and where it's going (on the ground)     ## the rider started this spin off the lip (full speed)
var absorb_time := 0.0       ## s left of the rider soaking up a landing
var upside_down_time := 0.0
var spawn_xform: Transform3D
var _reset_pending := false


class Wheel:
	var s := 0.0              ## suspension travel (m)
	var s_vel := 0.0          ## m/s, + = compressing
	var travel := 0.1
	var contact := false
	var point := Vector3.ZERO
	var normal := Vector3.UP
	var load := 0.0           ## ground normal force (N)
	var axle := Vector3.ZERO  ## global axle position
	var spin := 0.0           ## rad
	var omega := 0.0          ## rad/s
	var skid := false
	var max_s := 0.0          ## deepest travel used (for the HUD)
	var brake_fx := 0.0       ## brake force applied this step (N)
	var fy := 0.0             ## cornering force, lagged by the relaxation length (N)
	var ov_prev := 0.0        ## ground height (as axle travel) last tick
	var had_ground := false


static func uv3(p) -> Vector3:
	return Vector3(0.0, p[1], -p[0])


func _ready() -> void:
	geo = JSON.parse_string(FileAccess.get_file_as_string(GEO_PATH))
	wheel_r = geo["wheel_radius"]
	linkage = RearLinkage.new(geo)
	rear_axle_local = uv3(geo["rear_axle"])
	front_axle_local = uv3(geo["front_axle"])
	steer_axis_local = Vector3(0.0, geo["steer_axis"][1], -geo["steer_axis"][0]).normalized()
	steer_origin_local = uv3(geo["head_tube_bottom"])
	rear.travel = linkage.max_travel
	front.travel = geo["fork_travel"]

	mass = rider_mass + bike_mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 1.0, 0.0)
	inertia = Vector3(14.0, 9.0, 11.0)        # pitch, yaw, roll (kg m^2)
	can_sleep = false
	contact_monitor = true          # the frame touching anything = a crash
	max_contacts_reported = 4
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.05
	_setup_suspension()
	spawn_xform = global_transform


## Sets air pressures for the rider's weight (sag) and damping as a fraction of
## critical, the way you would set up a real bike.
func _setup_suspension() -> void:
	var com_u := -center_of_mass.z
	var ru: float = geo["rear_axle"][0]
	var fu: float = geo["front_axle"][0]
	var front_frac := (com_u - ru) / (fu - ru)
	front_static_load = mass * GRAV * front_frac
	rear_static_load = mass * GRAV * (1.0 - front_frac)

	# rear: 210 x 55 coil shock; spring rate picked for the sag, like choosing a spring
	var stroke: float = geo["shock_stroke"]
	shock = Suspension.CoilSpring.new(stroke)
	var s_sag := rear_sag * rear.travel
	var lr := linkage.leverage_at(s_sag)
	shock.rate = rear_static_load * lr / linkage.stroke_at(s_sag)
	var kw := shock.rate_at(linkage.stroke_at(s_sag)) / (lr * lr)
	var c_crit := 2.0 * sqrt(kw * rear_static_load / GRAV)       # at the wheel
	shock_damper.lsc = compression_damping * c_crit * lr * lr  # at the shaft
	shock_damper.lsr = rebound_damping * c_crit * lr * lr
	shock_damper.hsc = shock_damper.lsc * 0.65
	shock_damper.hsr = shock_damper.lsr * 0.85
	shock_damper.knee = 0.10

	# front: 160 mm air fork, ~32 mm air piston, force along the steering axis
	var cos_a := steer_axis_local.dot(Vector3.UP)
	fork = Suspension.AirSpring.new(front.travel, 0.30, 0.21, 0.0008)   # two volume tokens: ramps up hard near the end
	var f_sag := fork_sag * front.travel
	fork.p0a = front_static_load * cos_a / fork.shape(f_sag)
	var kf := fork.rate(f_sag)
	var cf := 2.0 * sqrt(kf * front_static_load / GRAV)
	fork_damper.lsc = compression_damping * cf
	fork_damper.lsr = rebound_damping * cf
	fork_damper.hsc = fork_damper.lsc * 0.65
	fork_damper.hsr = fork_damper.lsr * 0.85
	fork_damper.knee = 0.25


# ------------------------------------------------------------------ forces
func _wheel_force(w: Wheel, is_rear: bool, s: float, s_vel: float) -> float:
	## Force along the suspension axis at the wheel.
	var f := 0.0
	if is_rear:
		var lr := linkage.leverage_at(s)
		f = (shock.force(linkage.stroke_at(s)) + shock_damper.force(s_vel / lr)) / lr
	else:
		f = fork.force(s) + fork_damper.force(s_vel)
	# hydraulic bottom-out over the last 20% of travel: damps hard both ways,
	# so a big hit is soaked up instead of being stored in the bumper and
	# fired back (modern dampers have exactly this)
	var deep := clampf((s / w.travel - 0.8) / 0.2, 0.0, 1.0)
	f += deep * deep * BOTTOM_OUT_DAMP * s_vel
	return f


func _free_extension_speed(w: Wheel, is_rear: bool) -> float:
	## How fast an unloaded wheel can drop out, limited by rebound damping.
	if is_rear:
		var lr := linkage.leverage_at(w.s)
		var f_shaft := shock.force(linkage.stroke_at(w.s))
		return shock_damper.rebound_speed(f_shaft) * lr
	return fork_damper.rebound_speed(fork.force(w.s))


func _physics_process(dt: float) -> void:
	sim_time += dt
	_read_input()
	if course: course.ride(self,dt)
	var xf := global_transform
	var up_b := xf.basis.y
	var right_b := xf.basis.x
	var fwd_b := -xf.basis.z
	var com_g := xf * center_of_mass

	# steering: lock shrinks with speed
	var speed := linear_velocity.length()
	# full steering asks for a firm but realistic turn: about STEER_LAT_G of
	# sideways acceleration at any speed (tan(steer) = a * wheelbase / v^2)
	var wb: float = geo["wheelbase"]
	# turning builds up the longer the key is held: a tap gives a gentle line,
	# holding tightens it to a sharp turn. Reversing starts the build again.
	# steering input eases in and out (~0.15 s) instead of jumping
	steer_smooth = move_toward(steer_smooth, in_steer, 7.0 * dt)
	var dir := signf(steer_smooth) if absf(steer_smooth) > 0.02 else 0.0
	if dir == 0.0 or dir != steer_hold_dir:
		steer_hold = 0.0
	steer_hold_dir = dir
	if dir != 0.0:
		steer_hold = minf(steer_hold + dt / STEER_BUILD_TIME, 1.0)
	var ramp := steer_hold * steer_hold * (3.0 - 2.0 * steer_hold)          # smoothstep
	var lat_g := lerpf(STEER_LAT_G_TAP, STEER_LAT_G_HELD, ramp) * absf(steer_smooth)
	# berms: ground banked up on the outside of the turn holds the bike in, so
	# the same steer asks for a much tighter turn (what a berm is for)
	lat_g += berm_support(dir, right_b) * absf(steer_smooth) * (0.5 + 0.5 * ramp)
	var max_steer := minf(0.70, atan(lat_g * GRAV * wb / maxf(speed * speed, 0.01)))
	last_lat_g = lat_g
	if wheelie and not front.contact:
		max_steer *= 0.3          # bars up in the air: the hips do the steering (_wheelie_steer)
	steer_angle = move_toward(steer_angle, dir * max_steer, 3.5 * dt)
	# bars: a rider turns the bars well past the path angle (tyre slip, and at
	# low speed the bars swing a lot); never more than ~40 deg
	var bar_want := steer_angle * 1.8 + dir * absf(in_steer) * 0.10 * (0.4 + 0.6 * ramp)
	bar_angle = move_toward(bar_angle, clampf(bar_want, -0.72, 0.72), 3.0 * dt)
	var axis_g := (xf.basis * steer_axis_local).normalized()
	var steer_rot := Basis(axis_g, steer_angle)

	_wheel_step(rear, xf * rear_axle_local, up_b, right_b, true, dt, com_g, fwd_b)
	var so_g := xf * steer_origin_local
	var fa_g := so_g + steer_rot * (xf * front_axle_local - so_g)
	_wheel_step(front, fa_g, axis_g, steer_rot * right_b, false, dt, com_g, fwd_b)

	# rider weight shift: hips go back when braking
	weight_back = move_toward(weight_back, in_brake * clampf(linear_velocity.length() / 3.0, 0.0, 1.0), 3.0 * dt)
	# (centre of mass kept fixed: moving it at runtime destabilises the solver)
	var grounded := rear.contact or front.contact
	var both := rear.contact and front.contact
	# Landings: a rider soaks up much of a landing with their legs (bending
	# knees and elbows), so the suspension only sees part of it. For a moment
	# after touchdown, the legs take a share of the downward speed.
	if not grounded:
		air_time += dt
		absorb_time = 0.0
	else:
		spin_thrown = false
		rodeo_side = 0.0
		rodeo_phase = 0.0
		spin_turns = 0.0
		flip_turns = 0.0
		if air_time > 0.12:
			absorb_time = 0.6
			# landed way off the ground's angle: that's a crash, not a landing
			# judge it against the ground's slope: sideways (roll) or flipped
			# over is a crash; nose-first or tail-first (pitch) you ride out
			var n_land := (rear.normal if rear.contact else front.normal)
			if n_land.dot(Vector3.UP) < 0.5:
				n_land = Vector3.UP                                     # hit a steep face: use plain up
			var roll_off := asin(clampf(absf(n_land.dot(right_b)), 0.0, 1.0))
			var pitch_off := acos(clampf(up_b.dot(n_land), -1.0, 1.0))
			if air_time > 0.3 and (roll_off > deg_to_rad(55.0) or pitch_off > deg_to_rad(100.0)):
				bail("bad landing")
		air_time = 0.0
	_slide_state(grounded, up_b, fwd_b)
	if absorb_time > 0.0:
		absorb_time -= dt
		# only the speed INTO the ground: on a sloped landing the speed along
		# the slope is kept (that's the point of landing on a slope)
		var gn := Vector3.ZERO
		for w in [rear, front]:
			if w.contact:
				gn += w.normal
		gn = gn.normalized() if gn.length() > 0.1 else Vector3.UP
		var v_in := -linear_velocity.dot(gn)
		if v_in > 0.0:
			apply_central_force(gn * minf(v_in * RIDER_LEG_DAMPING, 1.4 * mass * GRAV))
		else:
			# ...and as the suspension pushes back, the legs stay soft and keep
			# the weight on the bike instead of letting it spring off the ground
			apply_central_force(gn * maxf(v_in * RIDER_LEG_DAMPING * 0.8, -0.9 * mass * GRAV))
	if bailed:
		# rider's gone: the bike just tumbles on its tyres and frame
		_crash_check(up_b, dt)
		return
	if both and not wheelie:
		_pump(fwd_b)
	_pump_input(grounded, dt)
	if grounded:
		# on one wheel the lone tyre can't hold a full lean, so ease off
		# on one wheel the lone tyre can't hold a full lean, so ease off - unless
		# the bike is already well over, where the rider keeps full control
		var leaned := absf(up_b.cross(Vector3.UP).dot(fwd_b)) > sin(deg_to_rad(15.0))
		_lean_assist(up_b, fwd_b, 1.0 if (both or leaned or wheelie) else 0.35)
		if sliding:
			_straighten(up_b)
		elif both:
			_yaw_assist(up_b, fwd_b)
		wheelie = _wheelie(fwd_b, right_b)
		if wheelie and not front.contact:
			_wheelie_steer(up_b, fwd_b)
		if not both and not wheelie:
			_one_wheel_balance(fwd_b, right_b)
		# the rider's arms and legs soak up fast pitching (braking dive, landings)
		apply_torque(right_b * (-angular_velocity.dot(right_b) * rider_pitch_damping))
	else:
		wheelie = false
		_air_control(up_b, fwd_b, right_b)
		_landing_assist(dt)
	# aerodynamic drag: rider + bike CdA ~0.55 m^2 sitting up and pedalling,
	# ~0.40 tucked low when coasting at speed (as on a fast run-in)
	var v := linear_velocity
	var tuck := clampf((v.length() - 8.0) / 4.0, 0.0, 1.0) * (1.0 - pedal_effort())
	var cda := lerpf(0.55, 0.36, tuck)
	apply_central_force(-0.5 * 1.2 * cda * v.length() * v)
	_hop(grounded, up_b, fwd_b, com_g, dt)
	_cranks(dt)
	_crash_check(up_b, dt)


func _wheel_step(w: Wheel, axle_ext: Vector3, sus_axis: Vector3, wheel_axis: Vector3,
		is_rear: bool, dt: float, com_g: Vector3, fwd_b: Vector3) -> void:
	# Probe the ground with a fan of rays round the lower half of the tyre, so
	# a bump is felt by the leading edge of the tyre (as on a real wheel), not
	# only once it is under the axle. For each hit, work out how far the axle
	# must rise along the suspension axis for the tyre to just touch that point.
	var space := get_world_3d().direct_space_state
	var down := -global_transform.basis.y
	var wfwd := down.cross(wheel_axis).normalized()          # wheel's forward, in its plane
	var top := axle_ext + sus_axis * (w.travel + 0.06)        # rays start above full travel
	var overlap := -1.0
	var n := Vector3.UP
	var a_dot_n := 1.0
	var n_ip := Vector3.ZERO
	for ang in WHEEL_RAY_ANGLES:
		var dir := (down * cos(ang) + wfwd * sin(ang)).normalized()
		var q := PhysicsRayQueryParameters3D.create(top, axle_ext + dir * (wheel_r + 0.35))
		q.exclude = [get_rid()]
		q.collision_mask = collision_mask          # other bikes (the builder's ghost) are on other layers
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var hp: Vector3 = hit["position"]
		var hn: Vector3 = hit["normal"]
		var adn := sus_axis.dot(hn)
		if adn < 0.25:
			continue                                   # a wall: the frame collider handles that
		# tyre (a torus) against the tangent plane at this hit: exact on flat
		# ground at any lean, and on curved bumps it's touched by the leading edge
		var nip := hn - wheel_axis * hn.dot(wheel_axis)
		var h_req := (wheel_r - TYRE_TUBE) * clampf(nip.length(), 0.0, 1.0) + TYRE_TUBE
		var h_ext := (axle_ext - hp).dot(hn)
		var t := (h_req - h_ext) / adn                  # axle rise needed to sit on it
		# ...but a plane is only right where the surface carries on: off the
		# back of a rock its steep face would "extend" under the wheel and fling
		# the bike. So also take the rise that just clears the hit point itself
		# (point on the tyre's circle) and use whichever is smaller.
		var c := hp - axle_ext
		c -= wheel_axis * c.dot(wheel_axis)
		var a_ip := sus_axis - wheel_axis * sus_axis.dot(wheel_axis)
		var aa := a_ip.length_squared()
		var ca := c.dot(a_ip)
		var disc := ca * ca - aa * (c.length_squared() - wheel_r * wheel_r)
		if disc < 0.0:
			continue                                   # this point never touches the tyre
		t = minf(t, (ca + sqrt(disc)) / aa)
		if t > overlap:
			overlap = t
			n = hn
			n_ip = nip
			a_dot_n = adn

	# The wheel is a real unsprung mass between the tyre (a stiff spring on the
	# ground) and the suspension. Integrated in small substeps, so over a crest
	# it drops out under the spring (held back by rebound damping) and on the
	# way back it meets the ground through the tyre instead of snapping onto it.
	var m_u := REAR_UNSPRUNG if is_rear else FRONT_UNSPRUNG
	var has_ground := overlap > -0.5
	var ov_prev := w.ov_prev if w.had_ground else overlap
	w.had_ground = has_ground
	w.ov_prev = overlap
	var hs := dt / WHEEL_SUBSTEPS
	var f_body := 0.0
	var f_tyre_sum := 0.0
	var s := w.s
	var sv := w.s_vel
	for k in WHEEL_SUBSTEPS:
		var ov := lerpf(ov_prev, overlap, float(k + 1) / WHEEL_SUBSTEPS)
		var f_sus := _wheel_force(w, is_rear, s, sv)
		var f_t := 0.0
		if has_ground:
			var pen := ov - s
			if pen > 0.0:
				var pen_rate := (overlap - ov_prev) / dt - sv
				f_t = maxf(TYRE_RATE * minf(pen, 0.04) + TYRE_DAMP * pen_rate, 0.0)
		# damping is applied implicitly (linearised), so even the hard
		# bottom-out damping on a 4 kg wheel can't overshoot and blow up
		var c_est := maxf((_wheel_force(w, is_rear, s, sv + 0.01) - f_sus) / 0.01, 0.0)
		var c_tyre := TYRE_DAMP if f_t > 0.0 else 0.0
		sv += (f_t - f_sus) / m_u * hs / (1.0 + (c_est + c_tyre) * hs / m_u)
		s += sv * hs
		var f_b := f_sus
		if s >= w.travel:
			# bottomed out: the wheel rides on the frame, the tyre takes the hit
			s = w.travel
			if sv > 0.0:
				f_b += sv * m_u / hs
				sv = 0.0
			f_b = maxf(f_b, f_t)
		elif s <= 0.0:
			s = 0.0
			sv = maxf(sv, 0.0)
		f_body += f_b
		f_tyre_sum += f_t
	w.s = s
	w.s_vel = sv
	f_body /= WHEEL_SUBSTEPS
	var f_tyre := f_tyre_sum / WHEEL_SUBSTEPS
	w.contact = f_tyre > 1.0
	w.max_s = maxf(w.max_s, w.s)
	w.axle = axle_ext + sus_axis * w.s
	w.skid = false
	if not w.contact:
		w.load = 0.0
		w.brake_fx = 0.0
		w.fy = 0.0
		w.omega *= 0.995
		w.spin += w.omega * dt
		# the suspension still pushes on the frame while the wheel hangs
		apply_force(sus_axis * minf(f_body, 4000.0), w.axle - global_position)
		return

	var N := clampf(f_tyre / a_dot_n, 0.0, 14000.0)
	var N_body := clampf(f_body / a_dot_n, 0.0, 14000.0)
	w.load = N
	w.normal = n
	var nipn := n_ip.normalized() if n_ip.length() > 0.01 else n
	w.point = w.axle - nipn * (wheel_r - TYRE_TUBE) - n * TYRE_TUBE

	# tyre forces in the contact patch frame
	var fwd := n.cross(wheel_axis).normalized()
	var side := fwd.cross(n)
	var vel := linear_velocity + angular_velocity.cross(w.point - com_g)
	var v_long := vel.dot(fwd)
	var v_lat := vel.dot(side)
	var m_eff := N / GRAV
	var lim := tyre_grip * N
	# cornering force from slip angle (~0.12 of load per degree, saturating at
	# the grip limit near 8-9 degrees); low speeds use a floor so it stays stable
	var slip := v_lat / maxf(absf(v_long), 1.5)
	var lat_lim := lim * (SLIDE_GRIP if sliding else 1.0)
	var fy_target := -clampf(slip * 7.0, -1.0, 1.0) * lat_lim
	# a tyre builds cornering force over ~25 cm of rolling (relaxation length),
	# so landings and sudden loads don't snap the bike round
	var relax := clampf((absf(v_long) + 1.0) * dt / TYRE_RELAX_LEN, 0.0, 1.0)
	w.fy = lerpf(w.fy, fy_target, relax)
	var fy := clampf(w.fy, -lat_lim, lat_lim)
	if sliding and absf(slip) > 0.3:
		w.skid = true
	var fx := -signf(v_long) * minf(0.012 * N, absf(v_long) * m_eff / dt)       # rolling resistance
	if is_rear and in_pedal > 0.0:
		fx += minf(max_drive_force, max_power / maxf(absf(v_long), 0.6)) * pedal_effort()
	if in_brake > 0.0:
		var share := 0.55 if not is_rear else 0.45
		var fb := brake_force * share * 2.0 * in_brake
		if not is_rear:
			# a rider modulates the front brake just short of going over the bars:
			# endo when deceleration exceeds g * (COM ahead-distance / COM height)
			var to_com := com_g - w.point
			var h := maxf(to_com.dot(n), 0.3)
			var d := maxf(-to_com.dot(fwd_b), 0.05)
			var limit := mass * GRAV * d / h * 0.62 - absf(rear.brake_fx)
			fb = clampf(fb, 0.0, maxf(limit, 0.0))
		if is_rear and skid_turn:
			# locked up on purpose: the tyre drags at sliding grip
			fb = lat_lim
			w.skid = true
		# ...and holds each brake short of a skid, leaving the grip the corner needs
		var corner_need := maxf(absf(fy), minf(m_eff * absf(angular_velocity.dot(n) * v_long), lim))
		if not (is_rear and skid_turn):
			fb = minf(fb, 0.85 * sqrt(maxf(lim * lim - corner_need * corner_need, 0.0)))
		var applied := minf(fb, absf(v_long) * m_eff / dt * 0.9)
		fx -= signf(v_long) * applied
		w.brake_fx = applied
	else:
		w.brake_fx = 0.0
	var tot := sqrt(fx * fx + fy * fy)
	if tot > lim:
		fx *= lim / tot
		fy *= lim / tot
		w.skid = true
	apply_force(n * N_body + side * fy, w.point - global_position)
	# brake / drive forces act in line with the bike's centre plane: a real
	# tyre's steering geometry cancels the yaw a leaned contact patch would add
	var lat_off := (w.point - com_g).dot(side)
	apply_force(fwd * fx, w.point - side * lat_off - global_position)

	var locked := in_brake > 0.9 and w.skid
	w.omega = 0.0 if locked else v_long / wheel_r
	w.spin += w.omega * dt


## In the air the rider keeps the bike level and stops it twisting, unless
## they're throwing a trick: up/down pitch it into a backflip/frontflip,
## left/right spin it (a 360). Let go mid-trick and it keeps rotating.
func _air_control(up_b: Vector3, fwd_b: Vector3, right_b: Vector3) -> void:
	# A deliberate diagonal off the lip starts a combined spin and flip.
	# Keep single-axis tricks and late corrections on the usual controls.
	if rodeo_side==0 and air_time<=SPIN_COMMIT and in_tilt>0.42 and absf(in_steer)>0.42:
		var available := _land_at-sim_time
		if available>=1.24:
			rodeo_side = signf(in_steer)
			_rodeo_start = global_basis.orthonormalized()
			_rodeo_finish = _rodeo_start
			_rodeo_duration = clampf(available-0.27,1.12,2.35)
			_spin_goal = 1
			_flip_goal = 1
			_axis_bank = 0.0
	if rodeo_side!=0: return
	var level_err := up_b.cross(Vector3.UP).dot(fwd_b)
	var w := angular_velocity
	var flipping := absf(in_tilt) > 0.1
	var spinning := absf(in_steer) > 0.1
	# keep the wheels level side to side, but not while upside down in a flip
	if up_b.dot(Vector3.UP) > 0.3:
		apply_torque(fwd_b * (air_roll_stiffness * level_err - air_roll_damping * w.dot(fwd_b)))
	var v := linear_velocity
	var hv := Vector3(v.x, 0.0, v.z)
	var hf := Vector3(fwd_b.x, 0.0, fwd_b.z)
	# A real spin is thrown with the hips and shoulders as the bike leaves the
	# lip: started there it goes round at full speed. Started later in the air
	# there's nothing to push against, so it only turns slowly.
	if spinning and air_time < SPIN_COMMIT:
		spin_thrown = true
	if spinning:
		var yaw_rate := w.dot(up_b)
		var dir := signf(in_steer)
		if spin_thrown:
			apply_torque(up_b * (SPIN_TORQUE * dir * absf(in_steer)))
		elif yaw_rate * dir < LATE_SPIN_RATE:
			apply_torque(up_b * (SPIN_TORQUE * LATE_SPIN_SHARE * dir * absf(in_steer)))
		else:
			apply_torque(up_b * (-60.0 * (yaw_rate - dir * LATE_SPIN_RATE)))
	elif hv.length() > 2.0 and hf.length() > 0.3 and hf.normalized().dot(hv.normalized()) > cos(deg_to_rad(50.0)):
		# spin let go and coming round to the direction of travel: the rider
		# spots the landing and stops it lined up
		var yaw_err := hf.normalized().cross(hv.normalized()).y
		apply_torque(Vector3.UP * (560.0 * yaw_err - 160.0 * w.y))
	else:
		apply_torque(up_b * (-air_yaw_damping * w.dot(up_b)))
	if flipping:
		apply_torque(right_b * (FLIP_TORQUE * in_tilt))
		return
	# Let go of a flip: if the bike is wheels-down-ish the rider stops the
	# rotation and lines it up with the flight path (judged in the bike's own
	# heading, so a 360 backflip that's still part way round its spin stops
	# too, instead of carrying on into a second flip). Let go while upside down
	# and it carries on round, to be caught the same way as it comes upright.
	var aim := v.normalized()
	if hf.length() > 0.3 and hv.length() > 1.0:
		aim = (hf.normalized() * hv.length() + Vector3.UP * v.y).normalized()
	# in the last half second the rider spots the landing and matches the
	# bike to its slope (wheels square to the ground), instead of following
	# the flight path nose-first into a straight landing
	var to_land := _land_at - sim_time
	if landing_assist and _land_at > 0.0 and to_land < 0.5 and to_land > -0.1 and _land_n.y > 0.5 and hv.length() > 1.0:
		var hd := hv.normalized()
		var slope_dir := (hd - _land_n * hd.dot(_land_n)).normalized()
		aim = aim.slerp(slope_dir, clampf(1.0 - to_land / 0.5, 0.0, 1.0)).normalized()
	if v.length() > 2.0 and up_b.dot(Vector3.UP) > 0.3:
		var ang := atan2(fwd_b.cross(aim).dot(right_b), fwd_b.dot(aim))
		var rate := w.dot(right_b)
		var spot := 1.0 if absf(rate) < 2.0 else 3.0
		apply_torque(right_b * (air_pitch_stiffness * clampf(ang, -1.2, 1.2) - air_pitch_damping * spot * 2.5 * rate))


## Pumping: on the down side of a landing or roller the rider pushes the bike
## into the slope (and unweights it going up), which is how a real rider gains
## speed without pedalling. Modelled as a share of gravity's pull down the slope.
func _pump(fwd_b: Vector3) -> void:
	var v := linear_velocity
	var speed := v.length()
	if speed < 2.0 or speed > 14.0:
		return
	var n := (rear.normal + front.normal).normalized()
	var down_slope := -(Vector3.DOWN - n * Vector3.DOWN.dot(n)).dot(v.normalized())
	# down_slope < 0 means the ground falls away ahead (sin of the slope).
	# Up to 8 m/s any downslope (rollers, pump track). Faster, only steep faces
	# (a jump's landing, past ~20 deg): a dirt jumper pumps every landing to
	# carry speed into the next lip, but it shouldn't push you down a trail.
	# rollers and pump tracks are now pumped by the player (_pump_input); a
	# rider still pumps a big jump's landing by instinct
	var k := clampf((-down_slope - 0.30) / 0.15, 0.0, 1.0) * clampf((14.0 - speed) / 3.0, 0.0, 1.0)
	if speed <= 8.0:
		k = 0.0
	if down_slope < -0.05 and k > 0.0:
		apply_central_force(v.normalized() * mass * GRAV * PUMP_GAIN * -down_slope * k)


## Pumping, done by the rider like the real thing: straighten your legs and
## arms to push the bike down the back side of a roller or landing, then let
## them bend to soak up the next face. Pushing presses the tyres harder into
## the ground; on a back side the ground's push then has a forward part, so you
## speed up. Bending (unweighting) on a face takes the push off the tyres where
## it would slow you. Push on a face instead and you slow down. The legs only
## have one stroke: hold it too long and the push runs out.
func _pump_input(grounded: bool, dt: float) -> void:
	var rate := dt / PUMP_STROKE
	var dn := 0.0
	if in_pump > 0.1:
		if pump_ext < 1.0:
			dn = PUMP_PUSH * in_pump
		pump_ext = minf(pump_ext + rate, 1.0)
	elif pump_ext > 0.0:
		dn = -PUMP_PUSH * 0.6
		pump_ext = maxf(pump_ext - rate, 0.0)
	if not grounded or dn == 0.0:
		return
	var v := linear_velocity
	if v.length() < 1.0:
		return
	var n := Vector3.ZERO
	for w in [rear, front]:
		if w.contact:
			n += w.normal
	n = n.normalized()
	var hv := Vector3(v.x, 0.0, v.z)
	if hv.length() < 0.5:
		return
	# the extra (or missing) push of the ground, n * dn * weight: on a back side
	# the ground's normal tilts the way you're going, so part of it pushes you
	# along; on a face it tilts back at you
	var tilt := n.dot(hv.normalized())
	var along := (v - n * v.dot(n)).normalized()
	apply_central_force(along * (tilt * dn * mass * GRAV))


## Wheelies and manuals: holding up shifts the rider back and lifts the front
## to a pitch just short of the balance point; pedalling holds it there (a
## wheelie), coasting gives a lower manual that fades as speed drops. Down, or
## letting go, sets the front back down. Returns true while the front is up on purpose.
func _wheelie(fwd_b: Vector3, right_b: Vector3) -> bool:
	if not rear.contact or in_tilt <= 0.1:
		return false
	var speed := linear_velocity.dot(fwd_b)
	if speed < 1.0:
		return false
	var pitch := asin(clampf(fwd_b.dot(rear.normal), -1.0, 1.0))      # nose up relative to the ground
	var rate := angular_velocity.dot(right_b)
	var tilt := clampf(in_tilt, 0.0, 1.0)
	var tq := 0.0
	if front.contact or pitch < 0.15:
		# getting the front up: a sharp pull back (plus a pedal stroke)
		tq = WHEELIE_LIFT * tilt * (0.55 + 0.45 * pedal_effort())
	else:
		# riding it: holding back keeps leaning the rider back. Past the
		# balance point (~35 deg) gravity takes over and you loop out, unless
		# you ease off (let go of back) or dab the rear brake.
		tq = WHEELIE_HOLD * tilt * clampf(1.0 - pitch / 1.0, 0.25, 1.0) + 120.0 * pedal_effort()
	if not front.contact:
		tq -= WHEELIE_BRAKE * in_brake                                   # rear brake snaps the front down
	tq -= 110.0 * rate
	apply_torque(right_b * tq)
	return true


## Turning on the back wheel: with the front in the air the bars do nothing,
## so the rider steers with hips and shoulders: a smooth, gentle yaw (a wide
## arc, not the snap of a normal turn), with the side-to-side roll held still
## so it doesn't wobble.
func _wheelie_steer(up_b: Vector3, fwd_b: Vector3) -> void:
	var v_f := linear_velocity.dot(fwd_b)
	var want := steer_smooth * clampf(1.2 * 3.0 / maxf(absf(v_f), 3.0), 0.3, 1.1)   # rad/s, ~0.35 g
	var have := angular_velocity.dot(Vector3.UP)
	apply_torque(Vector3.UP * clampf(260.0 * (want - have), -320.0, 320.0))
	var hfwd := Vector3(fwd_b.x, 0.0, fwd_b.z).normalized()
	apply_torque(hfwd * (-260.0 * angular_velocity.dot(hfwd)))


## On one wheel the rider stops a wheelie or a nose-wheelie from going over:
## past ~12 degrees off the ground's slope they push the bike back toward level.
func _one_wheel_balance(fwd_b: Vector3, right_b: Vector3) -> void:
	var w := rear if rear.contact else front
	var tilt := fwd_b.dot(w.normal)            # + nose up relative to the ground under the wheel
	var lim := sin(deg_to_rad(12.0))
	var excess := 0.0
	if rear.contact and tilt > lim:
		excess = tilt - lim
	elif front.contact and tilt < -lim:
		excess = tilt + lim
	if excess != 0.0:
		var pitch_rate := angular_velocity.dot(right_b)
		apply_torque(right_b * (-one_wheel_recovery * excess - 60.0 * pitch_rate))


## Extra cornering (in g) the ground's banking gives a turn in direction dir
## (+1 left): a surface tilted up on the outside of the turn. Flat ground or
## off-camber gives none.
func berm_support(dir: float, right_b: Vector3) -> float:
	if dir == 0.0 or not (rear.contact or front.contact):
		return 0.0
	var n := Vector3.ZERO
	for w in [rear, front]:
		if w.contact:
			n += w.normal
	n = n.normalized()
	var right_flat := Vector3(right_b.x, 0.0, right_b.z).normalized()
	# turning left (dir +1) the outside is on the right: the ground normal leans left
	var tilt := -n.dot(right_flat) * dir
	if tilt <= 0.02:
		return 0.0
	var b := asin(clampf(tilt, 0.0, 0.8))
	var mu := 0.85
	return clampf((sin(b) + mu * cos(b)) / maxf(cos(b) - mu * sin(b), 0.25) - mu, 0.0, BERM_G_MAX)


## Landing assist: a very gentle, hidden help. While flying, it predicts where
## the wheels come down; if that's flat (the flat past a landing, or a deck or
## table top) and a proper landing slope is a few metres along the line, it
## nudges the flight toward it, by no more than
## ASSIST_MAX (about as much as air drag), so it never feels like a tractor beam.
func _landing_assist(dt: float) -> void:
	if not landing_assist or air_time < 0.1:
		assist_accel = Vector3.ZERO
		_land_at = -1.0
		return
	_assist_timer -= dt
	if _assist_timer <= 0.0:
		_assist_timer = 0.1
		assist_accel = _plan_landing()
	if assist_accel != Vector3.ZERO:
		apply_central_force(assist_accel * mass)


func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b)
	q.exclude = [get_rid()]
	q.collision_mask = collision_mask
	return get_world_3d().direct_space_state.intersect_ray(q)


func _plan_landing() -> Vector3:
	var v := linear_velocity
	var hv := Vector3(v.x, 0.0, v.z)
	if hv.length() < 3.0:
		return Vector3.ZERO
	var h := hv.normalized()
	# where the wheels come down (the tyres hang ~0.8 m under the centre of mass)
	var p := global_transform * center_of_mass + Vector3.DOWN * 0.8
	var t := 0.0
	var step := 0.04
	var hit := {}
	var vel := v
	while t < 3.0:
		var nv := vel + Vector3.DOWN * GRAV * step
		var np := p + (vel + nv) * 0.5 * step
		hit = _ray(p, np)
		if not hit.is_empty():
			break
		p = np
		vel = nv
		t += step
	if hit.is_empty():
		_land_at = -1.0
		return Vector3.ZERO
	_land_n = hit["normal"]
	_land_at = sim_time + t
	if t < 0.2:
		return Vector3.ZERO
	var pos: Vector3 = hit["position"]
	# how steeply the ground falls away along the line (a landing: 15-45 deg)
	var fall_away := func(n: Vector3) -> float:
		return asin(clampf(n.dot(h), -1.0, 1.0))
	var here: float = fall_away.call(hit["normal"])
	# coming down on the very bottom edge of a landing is as harsh as the flat
	# beyond it: the ground a metre on has to be landing too
	var on := _ray(pos + h * 1.0 + Vector3.UP * 4.0, pos + h * 1.0 + Vector3.DOWN * 4.0)
	if not on.is_empty():
		here = minf(here, fall_away.call(on["normal"]))
	if here > ASSIST_FLAT:
		return Vector3.ZERO                       # coming down on a landing: leave it alone
	# the nearest proper landing slope along the line, a metre onto it
	var best_d := 0.0
	var steep := {}
	var d := -ASSIST_REACH
	while d <= ASSIST_REACH + 0.01:
		var c := pos + h * d
		var g := _ray(c + Vector3.UP * 6.0, c + Vector3.DOWN * 6.0)
		steep[snappedf(d, 0.5)] = not g.is_empty() and g["normal"].y > 0.5 and fall_away.call(g["normal"]) > ASSIST_SLOPE
		if steep[snappedf(d, 0.5)] and (best_d == 0.0 or absf(d) < absf(best_d)):
			best_d = d
		d += 0.5
	if best_d == 0.0:
		return Vector3.ZERO                       # nothing to aim for (plain flat ground)
	var deeper := snappedf(best_d + signf(best_d), 0.5)
	if steep.get(deeper, false):
		best_d = deeper
	var a := clampf(2.0 * best_d / (t * t), -ASSIST_MAX, ASSIST_MAX)
	return h * a


## Drifting: land crossed up, or kick the back out, and the tyres skate
## sideways instead of gripping (or throwing you off). They still scrub
## (SLIDE_GRIP), and the rider steers the bike back in line with the way it's
## going, so you slide, straighten and ride away, like Descenders.
func _slide_state(grounded: bool, up_b: Vector3, fwd_b: Vector3) -> void:
	if not grounded:
		sliding = false
		skid_turn = false
		slip_angle = 0.0
		return
	var n := Vector3.ZERO
	for w in [rear, front]:
		if w.contact:
			n += w.normal
	n = n.normalized() if n.length() > 0.1 else up_b
	var v := linear_velocity - n * linear_velocity.dot(n)
	if v.length() < 2.5:
		sliding = false
		slip_angle = 0.0
		return
	var f := (fwd_b - n * fwd_b.dot(n)).normalized()
	slip_angle = atan2(f.cross(v).dot(n), f.dot(v))
	if absf(slip_angle) > PI * 0.5:
		slip_angle = 0.0          # rolling backwards: not a drift
		sliding = false
		return
	# a skid turn: grab a handful of rear brake and throw the bars over at speed
	skid_turn = in_brake > 0.9 and absf(steer_smooth) > 0.5 and linear_velocity.dot(fwd_b) > 6.0 and rear.contact
	if skid_turn:
		sliding = true
	elif not sliding and absf(slip_angle) > SLIDE_START:
		sliding = true
	elif sliding and absf(slip_angle) < SLIDE_END:
		sliding = false


func _straighten(up_b: Vector3) -> void:
	# slip_angle < 0 when the back has swung out to the right (turning left)
	var target := -signf(steer_smooth) * SKID_TURN_SLIP if skid_turn else 0.0
	var want := (slip_angle - target) * SLIDE_STRAIGHTEN
	var have := angular_velocity.dot(up_b)
	apply_torque(up_b * clampf(YAW_ASSIST * 1.5 * (want - have), -YAW_ASSIST_MAX, YAW_ASSIST_MAX))


## Turn-in: the rider points the bike where the bars say (kinematic bicycle
## yaw rate v * tan(steer) / wheelbase) straight away, instead of waiting for
## the tyres to build slip and the bike to lean first. The tyres and lean
## catch up underneath, so it still carves and leans like a bike.
func _yaw_assist(up_b: Vector3, fwd_b: Vector3) -> void:
	var v_f := linear_velocity.dot(fwd_b)
	if absf(v_f) < 1.0:
		return
	var wb: float = geo["wheelbase"]
	var want := v_f * tan(steer_angle) / wb
	var have := angular_velocity.dot(up_b)
	apply_torque(up_b * clampf(YAW_ASSIST * (want - have), -YAW_ASSIST_MAX, YAW_ASSIST_MAX))


func _lean_assist(up_b: Vector3, fwd_b: Vector3, strength := 1.0) -> void:
	## Holds the bike at the lean a real rider would use for the current turn.
	# lean for the turn being steered (bicycle geometry), not for whatever yaw a
	# bump just caused: tan(lean) = v^2 tan(steer) / (g * wheelbase)
	var v := linear_velocity
	var v_f := v.dot(fwd_b)
	var wb: float = geo["wheelbase"]
	var a_lat := v_f * v_f * tan(steer_angle) / wb
	# lean only a little: a fraction of the balance lean, capped at 12 deg;
	# the rider holds the bike up against the rest (stiff lean control)
	var want := clampf(LEAN_SHARE * atan(a_lat / GRAV), -MAX_LEAN, MAX_LEAN)
	# on a berm (or any ground tilted across the bike) the bike sits square to
	# the surface, i.e. leaned with the berm, plus the small turn lean on top
	var hf := Vector3(fwd_b.x, 0.0, fwd_b.z).normalized()
	var n := Vector3.ZERO
	# both tyres on the same tilted surface (not a kerb, rail or rock edge under one of them)
	if rear.contact and front.contact and rear.normal.dot(front.normal) > cos(deg_to_rad(12.0)):
		n = rear.normal + front.normal
	var raw := 0.0
	if n.length() > 0.1:
		var np := (n - hf * n.dot(hf)).normalized()
		raw = -atan2(Vector3.UP.cross(np).dot(hf), np.y)
	var dt := get_physics_process_delta_time()
	bank_lean = lerpf(bank_lean, clampf(raw * BANK_FOLLOW, -0.8, 0.8), 1.0 - exp(-8.0 * dt))
	want = clampf(want + bank_lean, -0.95, 0.95)
	# a rider rolls the bike from one lean to the other over ~half a second;
	# flipping the target instantly would yank the tyres out from under it
	lean_target = move_toward(lean_target, want, LEAN_RATE * get_physics_process_delta_time())
	var hfwd := Vector3(fwd_b.x, 0.0, fwd_b.z).normalized()
	var target_up := Vector3.UP.rotated(hfwd, -lean_target)
	var err := up_b.cross(target_up).dot(fwd_b)
	var roll_rate := angular_velocity.dot(fwd_b)
	var tq := strength * (lean_stiffness * err - lean_damping * roll_rate)
	apply_torque(fwd_b * clampf(tq, -MAX_LEAN_TORQUE, MAX_LEAN_TORQUE))


func _hop(grounded: bool, up_b: Vector3, fwd_b: Vector3, com_g: Vector3, dt: float) -> void:
	## Hold to load the suspension (rider pushes down), release to pop.
	if in_hop and grounded:
		hop_charge = minf(hop_charge + dt * 2.2, 1.0)
		apply_central_force(Vector3.DOWN * mass * GRAV * 0.6 * hop_charge)
	elif hop_charge > 0.0:
		if grounded:
			# off a steep dirt jump lip a rider springs upward, not backward along the
			# tilted bike (which would throw away forward speed): above ~33 deg of
			# pitch the pop turns toward straight up
			var pitch := asin(clampf(fwd_b.y, -1.0, 1.0))
			var steep := clampf((pitch - deg_to_rad(33.0)) / deg_to_rad(7.0), 0.0, 1.0)
			var pop_dir := up_b.lerp(Vector3.UP, steep).normalized()
			var j := pop_dir * mass * (1.2 + 1.5 * hop_charge)
			apply_impulse(j, com_g - global_position - fwd_b * 0.05)
		hop_charge = 0.0


## The rider shifts like a real one: up a gear when spinning past ~95 rpm,
## down when bogging under ~60.
func _shift() -> void:
	if not rear.contact:
		return
	var ring := float(geo["chainring_teeth"])
	var rpm_at := func(i: int) -> float: return absf(rear.omega) * float(CASSETTE[i]) / ring * 60.0 / TAU
	if gear < CASSETTE.size() - 1 and rpm_at.call(gear) > 95.0:
		gear += 1
	elif gear > 0 and rpm_at.call(gear) < 60.0 and rpm_at.call(gear - 1) < 95.0:
		gear -= 1


func cog_teeth() -> int:
	return CASSETTE[gear]


## How hard the rider can actually pedal: full up to about 43 km/h, fading
## out by SPIN_OUT (in the biggest gear his legs can't spin any faster), so
## past that holding pedal does nothing and he tucks and coasts instead.
func pedal_effort() -> float:
	var v := linear_velocity.length()
	return in_pedal * (1.0 - clampf((v - SPIN_OUT + 1.2) / 1.2, 0.0, 1.0))


func _cranks(dt: float) -> void:
	_shift()
	var ratio := float(cog_teeth()) / float(geo["chainring_teeth"])
	if pedal_effort() > 0.05 and rear.contact and rear.omega > 0.0:
		var w := rear.omega * ratio
		crank_angle += w * dt
		cadence_rpm = w * 60.0 / TAU
	else:
		cadence_rpm = 0.0
		# coast with level pedals, right foot forward or back
		var target := roundf(crank_angle / PI) * PI
		crank_angle = move_toward(crank_angle, target, 5.0 * dt)


func _crash_check(up_b: Vector3, dt: float) -> void:
	if bailed:
		bail_time += dt
		if bail_time > BAIL_RESPAWN:
			reset_bike()
		return
	# the frame (not the tyres) on the ground or a jump's face: a brief
	# scrape (a nose-heavy landing, a deep compression) is ridden out; staying
	# down, or touching while the bike is on its side or upside down, is a crash
	if get_contact_count() > 0:
		frame_contact_time += dt
		var on_side := absf(global_transform.basis.x.dot(Vector3.UP)) > sin(deg_to_rad(50.0))
		# bottoming out on a hard landing, upright on both wheels, just scrapes
		# the frame (bash guard, skid plate) and rides on, like a real bike
		var scrape_ok := 0.6 if (rear.contact and front.contact and up_b.dot(Vector3.UP) > 0.6) else 0.15
		if frame_contact_time > scrape_ok or on_side or up_b.dot(Vector3.UP) < 0.3:
			bail("hit the frame")
			return
	else:
		frame_contact_time = 0.0
	if up_b.dot(Vector3.UP) < 0.25:
		upside_down_time += dt
		if upside_down_time > 0.35 and (rear.contact or front.contact or get_contact_count() > 0):
			bail("upside down")
	else:
		upside_down_time = 0.0


## Crash: the rider comes off (the Visual turns him into a ragdoll), the bike
## carries on tumbling, and after a few seconds you're back at the last start.
func bail(why := "") -> void:
	if bailed or sim_time < 0.5:
		return
	bailed = true
	bail_time = 0.0
	bail_reason = why
	hop_charge = 0.0
	wheelie = false
	bailed_signal.emit(linear_velocity)


## Where the camera should look: the rider while he's tumbling, else the bike.
func focus_point() -> Vector3:
	var vis := get_node_or_null("Visual")
	if bailed and vis and vis.has_method("ragdoll_focus"):
		var p: Variant = vis.ragdoll_focus()
		if p != null:
			return p
	return global_transform * center_of_mass


func reset_bike(xform := Transform3D()) -> void:
	if xform == Transform3D():
		xform = spawn_xform
	spawn_xform = xform
	_reset_pending = true


# Start both axes together. Keep the first quarter of the move identical
# whether tapped or held, then smoothly add turns without stopping upright.
func _turn_path(p: float, count: int, lead: float) -> float:
	var t := clampf((p-0.25)/0.75,0,1)
	var extra := (count-1)*t*t*(3.0-2.0*t)
	return p-sin(TAU*p)*0.68/TAU + lead*pow(sin(PI*p),2) + extra

func _rodeo_rate(bas: Basis, dt: float) -> Vector3:
	var prev := rodeo_phase
	rodeo_phase = minf(1.0,prev+dt/_rodeo_duration)
	var p := rodeo_phase
	# Reserve the catch before deciding whether each held axis can go again.
	if prev<0.25 and p>=0.25 and _rodeo_duration>=1.49:
		if in_steer*rodeo_side>0.42: _spin_goal = 2
		if in_tilt>0.42: _flip_goal = 2
	spin_turns = _turn_path(p,_spin_goal,0.083)
	flip_turns = _turn_path(p,_flip_goal,-0.015)
	var forward := Vector3(linear_velocity.x,0,linear_velocity.z).normalized()
	if forward.is_zero_approx(): forward = Vector3.FORWARD
	var slope := forward.slide(_land_n).normalized() if _land_n.y>0.5 else forward
	_rodeo_finish = _rodeo_finish.slerp(Basis.looking_at(slope,Vector3.UP),1.0-exp(-dt*15.0))
	var base := _rodeo_start.slerp(_rodeo_finish,smoothstep(0.0,1.0,p))
	# Spin around world up even at inversion. Pitch around the turned
	# bike's axle. Biasing the stick changes the tilt of that axle.
	var bias := clampf(in_steer*rodeo_side-in_tilt,-1.0,1.0)
	_axis_bank = lerpf(_axis_bank,0.09+0.46*bias,1.0-exp(-dt*9.0))
	var bank := rodeo_side*_axis_bank*pow(sin(PI*p),2)
	var yaw := Basis(Vector3.UP,rodeo_side*TAU*spin_turns)
	var goal := yaw*base*Basis(Vector3.FORWARD,bank)*Basis(Vector3.RIGHT,TAU*flip_turns)
	var delta := (goal*bas.inverse()).get_rotation_quaternion()
	if delta.w<0: delta = -delta
	return (delta.get_axis()*delta.get_angle()/dt).limit_length(18.0) if delta.w<1.0 else Vector3.ZERO


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	# cap roll and yaw spin (pitch stays free for flips)
	var bas := state.transform.basis
	var wl := bas.inverse() * state.angular_velocity
	var lim := max_twist_rate
	# on the ground a rider can't flick the bike from lean to lean faster than ~1.8 rad/s
	var roll_lim := MAX_ROLL_RATE_GROUND if (rear.contact or front.contact) else lim
	if absf(wl.y) > lim or absf(wl.z) > roll_lim or absf(wl.x) > MAX_FLIP_RATE:
		wl.x = clampf(wl.x, -MAX_FLIP_RATE, MAX_FLIP_RATE)
		wl.y = clampf(wl.y, -lim, lim)
		wl.z = clampf(wl.z, -roll_lim, roll_lim)
		state.angular_velocity = bas * wl
	if rodeo_side!=0 and not bailed and not (rear.contact or front.contact):
		state.angular_velocity = _rodeo_rate(bas,state.step)
	if _reset_pending:
		state.transform = spawn_xform
		state.linear_velocity = Vector3.ZERO
		state.angular_velocity = Vector3.ZERO
		for w in [rear, front]:
			w.s = 0.0
			w.s_vel = 0.0
			w.omega = 0.0
			w.had_ground = false
		steer_angle = 0.0
		bar_angle = 0.0
		steer_hold = 0.0
		lean_target = 0.0
		bank_lean = 0.0
		air_time = 0.0
		absorb_time = 0.0
		spin_thrown = false
		rodeo_side = 0.0
		rodeo_phase = 0.0
		spin_turns = 0.0
		flip_turns = 0.0
		pump_ext = 0.0
		sliding = false
		assist_accel = Vector3.ZERO
		gear = 0
		wheelie = false
		upside_down_time = 0.0
		sim_time = 0.0
		if bailed:
			bailed = false
			unbailed_signal.emit()
		_reset_pending = false
		if course:
			course.queued = -1
			if not restart_motion.is_empty():
				state.linear_velocity = restart_motion.v
				gear = restart_motion.gear
				front.omega = restart_motion.rpm.x
				rear.omega = restart_motion.rpm.y
				course.lane = restart_motion.lane
				get_node("Visual").style.total = restart_motion.score
				restart_motion = {}


func _read_input() -> void:
	if bailed:
		in_pedal = 0.0
		in_brake = 0.0
		in_steer = 0.0
		in_hop = false
		in_tilt = 0.0
		in_pump = 0.0
		if not autopilot.is_valid() and Input.is_action_just_pressed("reset"):
			reset_bike()
		return
	if autopilot.is_valid():
		var c: Dictionary = autopilot.call(self, sim_time)
		in_pedal = c.get("pedal", 0.0)
		in_brake = c.get("brake", 0.0)
		in_steer = c.get("steer", 0.0)
		in_hop = c.get("hop", false)
		in_tilt = c.get("tilt", 0.0)
		in_pump = c.get("pump", 0.0)
		return
	in_pedal = Input.get_action_strength("pedal")
	in_brake = Input.get_action_strength("brake")
	in_steer = Input.get_action_strength("steer_left") - Input.get_action_strength("steer_right")
	in_hop = Input.is_action_pressed("hop")
	in_pump = Input.get_action_strength("pump")
	in_tilt = Input.get_action_strength("tilt_back") - Input.get_action_strength("tilt_forward")
	# phone joystick up: pedal on the ground, lean forward (frontflip) in the
	# air. Still holding it from the run-in keeps it pedalling, so it doesn't
	# throw a frontflip off the lip; let it come back and push again to flip.
	var up := Input.get_action_strength("stick_up") if InputMap.has_action("stick_up") else 0.0
	var on_ground := rear.contact or front.contact
	if up < 0.3:
		_stick_up_pedal = false
	elif on_ground:
		_stick_up_pedal = true
	if _stick_up_pedal:
		if on_ground:
			in_pedal = maxf(in_pedal, up)
	else:
		in_tilt -= up
	if Input.is_action_just_pressed("reset"):
		reset_bike()


# ------------------------------------------------------------------ readouts
func speed_kmh() -> float:
	return linear_velocity.length() * 3.6


func shock_stroke_mm() -> float:
	return linkage.stroke_at(rear.s) * 1000.0


func fork_travel_mm() -> float:
	return front.s * 1000.0
