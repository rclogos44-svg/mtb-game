extends RefCounted
## Cosmetic tricks use bike-local transforms and limb targets. The rigid
## body's spin, tilt, wheels and assist stay in the physics solver.
enum { WHIP, TABLE, TUCK, SUPERMAN, CAN }
const MOVES := ["Turndown whip","Tabletop","Tuck no-hander","Superman","Can-can"]
const VALUE := [120,180,180,280,220]
var selected := 0
var active := -1
var progress := 0.0
var amount := 0.0
var pending := 0.0
var total := 0
var combo: Array[String] = []
var points := 0
var airtime := 0.0
var spin := 0.0
var flip := 0.0
var last_result := ""
var hold := 0.0
var settle := 0.0
var lean := 0.0
var impact := 0.0
var spin_bar := 0.0
var last_time := -1.0
# The first half sets up the move, the second half brings it home.
# Stagger the shoulders, frame and legs instead of moving them as one unit.
const ENTRY := [0.47,0.41,0.44,0.46,0.44]
const EXIT := [0.41,0.37,0.40,0.42,0.40]
var phase_time := 0.0
var returning := false
var side := 1.0
var kick := 0.0
var dip := 0.0
var lead := 0.0
var follow := 0.0
var shift := 0.0
var drive := 0.0
var pull := 0.0
var reach_out := 0.0
var extension := 0.0
var pelvis := Vector3.ZERO
var torso := Vector3.ZERO
var gaze := Vector3.ZERO
var hip_shift := Vector3.ZERO
var landing_age := 1.0
var landing_load := 0.0

func _advance(dt: float,left: float,held: bool) -> void:
	phase_time += dt
	var enter: float = ENTRY[active]
	var exit_time: float = EXIT[active]
	# Compress both phases together for late inputs. Hold at full extension
	# until release or the last safe moment to catch the bike.
	if not returning:
		var budget := maxf(0.08,left-0.11)
		var need := (1-2*progress)*enter+exit_time
		progress = minf(0.5,progress+dt*0.5/enter*maxf(1,need/budget))
		returning = progress>=0.5 and (not held or left<=exit_time+0.12)
	if returning:
		progress = minf(1,progress+dt*maxf(0.5/exit_time,(1-progress)/maxf(0.06,left-0.10)))

func _envelope(begin: float,peak: float,release: float,end: float) -> float:
	return smoothstep(begin,peak,progress)*(1.0-smoothstep(release,end,progress))

func _pose() -> void:
	pelvis = Vector3.ZERO
	torso = Vector3.ZERO
	gaze = Vector3.ZERO
	hip_shift = Vector3.ZERO
	amount = 0
	reach_out = 0
	extension = 0
	if active<0: return
	amount = _envelope(0,0.49,0.5,1)
	lead = _envelope(0,0.29,0.66,1)
	kick = _envelope(0.08,0.46,0.56,0.96)
	follow = _envelope(0.17,0.5,0.51,0.86)
	shift = lead-follow
	# Continue extending into a long hold without looping the entry.
	var press := smoothstep(0.36,0.96,phase_time)*follow
	dip = follow*0.89+0.11*press
	match active:
		WHIP:
			# The hips throw the frame, then the spine winds against it.
			# On release the knees pull in before the wheels line up.
			var coil := _envelope(0,0.10,0.11,0.26)
			drive = _envelope(0.05,0.27,0.53,0.82)
			pull = _envelope(0.51,0.70,0.73,0.98)
			var hips_yaw := 1.12*drive-0.37*coil-0.28*pull
			var shoulders := 0.72*drive-0.54*follow-0.19*pull
			hip_shift = Vector3(side*(0.15*drive-0.10*coil-0.234*dip-0.15*pull),
				-0.18*lead+0.105*follow-0.038*pull,-0.21*kick-0.04*drive)
			pelvis = Vector3(-0.17*shift,side*hips_yaw,-side*(0.42*dip+0.16*drive))
			torso = Vector3(-0.35*lead+0.19*follow,side*(shoulders-hips_yaw),side*(0.60*dip-0.15*shift+0.19*pull))
		TABLE:
			hip_shift = Vector3(0.14*lead,-0.21*lead+0.10*follow,-0.15*kick)
			pelvis = Vector3(-0.12*shift,0.32*kick,-0.74*dip)
			torso = Vector3(-0.30*lead,-0.26*follow,0.55*dip)
		TUCK:
			kick = _envelope(0.02,0.29,0.71,0.99)
			reach_out = _envelope(0.28,0.5,0.51,0.72)
			hip_shift = Vector3(0,-0.16*lead+0.09*kick,-0.09*kick)
			pelvis = Vector3(0.21*kick,0,0)
			torso = Vector3(-0.38*lead+0.56*kick+0.12*reach_out,0,0)
		SUPERMAN:
			reach_out = _envelope(0.08,0.29,0.71,0.94)
			extension = _envelope(0.20,0.5,0.51,0.8)
			hip_shift = Vector3(0,0.35*kick-0.085*lead,0.394*extension-0.055*shift)
			pelvis = Vector3(-0.76*kick,0,0)
			torso = Vector3(-0.23*lead-0.055*extension,0,0)
		CAN:
			reach_out = _envelope(0.04,0.23,0.77,0.97)
			extension = _envelope(0.30,0.5,0.51,0.7)
			hip_shift = Vector3(0.15*kick,0.105*lead-0.12*follow,-0.075*lead)
			pelvis = Vector3(-0.15*shift,-0.88*kick,0.35*follow)
			torso = Vector3(-0.24*lead,0.73*kick,-0.49*kick)
	hip_shift.y += 0.022*press
	gaze = -(pelvis+torso)*Vector3(0.76,0.92,0.79)
	gaze.x -= 0.12*follow
	gaze.y += 0.21*side*shift if active==WHIP else 0.0

func feet_attached(i: int) -> bool:
	return reach_out==0 or (active!=SUPERMAN and (active!=CAN or i==0))

func hands_attached() -> bool:
	return active!=TUCK or reach_out==0

func knee_hint(dir: Vector3,s: float) -> Vector3:
	if active<0: return dir
	var hint := Basis.from_euler(pelvis)*dir
	hint.y += -0.95*pelvis.z*s+0.24*lead
	match active:
		WHIP:
			hint.x += side*(0.46*dip-0.35*drive+0.53*pull)+s*0.24*shift
			hint.y += side*s*(0.43*drive-0.56*pull)
			hint.z -= 0.35*pull+0.76*drive
		TABLE: hint.x -= 0.56*dip+s*0.17*follow
		TUCK: hint.x -= s*0.23*kick
		SUPERMAN: hint.x += s*0.27*reach_out
		CAN:
			if s<0: hint.x += 0.83*kick
	return hint

func elbow_hint(dir: Vector3,s: float) -> Vector3:
	if active<0: return dir
	dir.x += s*0.36*lead
	dir.y += 0.32*lead-1.98*s*pelvis.z-0.20*follow
	dir.z += s*0.68*pelvis.y+0.27*shift
	if active==TUCK:
		dir = dir.lerp(Vector3(s*1.1,0.0,0.92),kick)
		dir = dir.lerp(Vector3(s*0.2,-0.75,0.65),reach_out)
	return dir

func whipping() -> bool:
	return active==WHIP

func request() -> void:
	pending = 0.3

func reset() -> void:
	active = -1
	landing_age = 1
	landing_load = 0
	pending = 0
	progress = 0
	_pose()
	impact = 0
	spin_bar = 0
	combo.clear()
	airtime = 0
	settle = 0
	spin = 0
	flip = 0
	points = 0

func step(b: Bike,dt: float,model: Node3D,pivot: Vector3) -> void:
	model.transform = Transform3D.IDENTITY
	hold = maxf(0,hold-dt)
	if b.bailed or b._reset_pending or b.sim_time < last_time:
		reset()
	last_time = b.sim_time
	if b.bailed: return
	var air := not (b.front.contact or b.rear.contact)
	lean = lerpf(lean,0.0 if air else clampf(b.angular_velocity.y*b.linear_velocity.length()/10.0,-1,1),1-exp(-dt*8))
	landing_age += dt
	impact = landing_load*smoothstep(0,0.095,landing_age)*(1.0-smoothstep(0.095,0.46,landing_age))
	if air:
		airtime += dt
		var w := b.global_basis.inverse()*b.angular_velocity
		if b.rodeo_side!=0:
			# The spin axis stays vertical even when the bike is inverted.
			spin = b.rodeo_side*TAU*b.spin_turns
			flip = TAU*b.flip_turns
		else:
			spin += w.y*dt
			flip += w.x*dt
		var left := b._land_at-b.sim_time
		if pending>0 and active<0 and airtime>0.08 and (left>0.51 or b._land_at<0):
			active = selected
			phase_time = 0
			returning = false
			side = -1.0 if b.in_steer < -0.2 else 1.0
			progress = 0
			pending = 0
		if active >= 0:
			var held := InputMap.has_action("stunt") and Input.is_action_pressed("stunt")
			_advance(dt,left if b._land_at>=0 else 3.0,held)
			if progress >= 1:
				points += VALUE[active] if MOVES[active] not in combo else 45
				combo.append(MOVES[active])
				active = -1
	else:
		if airtime>0.35:
			landing_load = clampf(airtime*0.5,0,1)
			landing_age = 0
			var turns := floori((absf(spin)+0.52)/TAU)
			var flips := floori((absf(flip)+0.52)/TAU)
			if turns:
				points += turns*250
				combo.append("%d°" % (360*turns))
			if flips:
				points += flips*330
				combo.append(("%d× " % flips if flips>1 else "")+("Backflip" if flip>0 else "Frontflip"))
			if points>0: settle = 0.18
		if settle>0:
			settle = maxf(0,settle-dt)
			if settle==0:
				var score := roundi(points*(1+0.25*(combo.size()-1))*(0.7 if b.sliding else 1.0))
				total += score
				last_result = " + ".join(combo)+"   +%d" % score
				hold = 2.0
				points = 0
				combo.clear()
		airtime = 0
		spin = 0
		flip = 0
		active = -1
	pending = maxf(0,pending-dt)
	_pose()
	spin_bar = 0
	var rot := Basis(Vector3.FORWARD,lean*0.095)
	match active:
		WHIP:
			pivot = Vector3(0,0.59,-0.25)
			spin_bar = -side*(0.62*lead+0.62*dip)
			rot = Basis(Vector3.UP,side*1.30*kick)*Basis(Vector3.FORWARD,side*1.04*dip)*Basis(Vector3.RIGHT,-0.32*dip)
		TABLE:
			pivot = Vector3(0,0.59,-0.14)
			spin_bar = -0.57*lead
			rot = Basis(Vector3.FORWARD,1.43*dip)*Basis(Vector3.UP,0.35*kick)
		TUCK:
			pivot = Vector3(0,0.39,-0.09)
			rot = Basis(Vector3.RIGHT,0.66*kick)
		SUPERMAN:
			rot = Basis(Vector3.RIGHT,0.36*extension-0.14*shift)
		CAN:
			rot = Basis(Vector3.FORWARD,-0.24*kick)
	model.transform = Transform3D(rot,pivot-rot*pivot)

func hips() -> Vector3:
	return hip_shift + Vector3(-0.08*lean,-0.084*impact,0.024*impact)

func foot(f: Transform3D,bike_pose: Transform3D) -> Transform3D:
	var s := signf(f.origin.x)
	f = bike_pose*f
	if active==SUPERMAN:
		var heel := Vector3(s*0.23,0.93,0.63)
		var straight := Vector3(s*0.10,1.27+0.045*dip,1.425)
		f.origin = f.origin.lerp(heel.lerp(straight,extension),reach_out)
		f.basis = Basis(Vector3.RIGHT,-1.12*reach_out)*f.basis
	elif active==CAN and s<0:
		# Pick the foot up on its own side before crossing the top tube.
		var across := _envelope(0.19,0.36,0.64,0.81)
		var high := Vector3(lerpf(-0.24,0.38,across),0.99,-0.22)
		f.origin = f.origin.lerp(high.lerp(Vector3(0.81,0.83,-0.36),extension),reach_out)
		f.basis = Basis(Vector3.FORWARD,1.08*across)*f.basis
	return f

func hand(h: Transform3D,grips: Transform3D,shoulder: Vector3) -> Transform3D:
	var s := signf(h.origin.x)
	h = grips*h
	if active==TUCK:
		# Sweep around the shoulder with a soft elbow. Keep hands clear
		# of the chest on the way back to the grips.
		var spread := shoulder+Vector3(s*0.532,0.055*dip,0.025)
		var arc := 4.0*reach_out*(1.0-reach_out)
		h.origin = h.origin.lerp(spread,reach_out)+Vector3(s*0.065,-0.018,-0.09)*arc
		h.basis = Basis(Vector3.FORWARD,s*0.78*reach_out)*h.basis
	return h
