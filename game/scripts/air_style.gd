extends RefCounted
## Cosmetic tricks use bike-local transforms and limb targets. The rigid
## body's spin, tilt, wheels and assist stay in the physics solver.
const MOVES := ["Whip","Scrub","Tabletop","Barspin","Tailwhip","Tuck no-hander","Superman","Can-can"]
const VALUE := [120,140,180,240,340,180,280,220]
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
const ENTRY := [0.42,0.31,0.38,0.32,0.41,0.34,0.43,0.37]
const EXIT := [0.39,0.32,0.36,0.31,0.40,0.34,0.41,0.35]
var phase_time := 0.0
var returning := false
var side := 1.0
var kick := 0.0
var dip := 0.0
var lead := 0.0
var follow := 0.0
var shift := 0.0
var turn := 0.0
var turns_left := 1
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
	var rotating := active in [3,4]
	if rotating:
		# Commit to a complete revolution. Reserve catch time and only add
		# another turn if it fits inside the remaining flight.
		var period := enter+exit_time
		var remaining := float(turns_left)-progress
		if held and remaining<=0.31 and left>(remaining+1)*period+0.13:
			turns_left += 1
			remaining += 1
		progress = minf(turns_left,progress+dt*maxf(1.0/period,remaining/maxf(0.07,left-0.105)))
		turn = TAU*(floorf(progress)+smoothstep(0,1,fposmod(progress,1.0)))
		returning = progress>turns_left-0.5
	else:
		if not returning:
			# Compress both phases together for late inputs.
			var budget := maxf(0.08,left-0.11)
			var need := (1-2*progress)*enter+exit_time
			progress = minf(0.5,progress+dt*0.5/enter*maxf(1,need/budget))
			returning = progress>=0.5 and (not held or left<=exit_time+0.12)
		if returning:
			progress = minf(1,progress+dt*maxf(0.5/exit_time,(1-progress)/maxf(0.06,left-0.10)))

func _envelope(begin: float,peak: float,release: float,end: float) -> float:
	var p := 1.0-(turns_left-progress) if returning else progress
	return smoothstep(begin,peak,p)*(1.0-smoothstep(release,end,p))

func _pose() -> void:
	pelvis = Vector3.ZERO
	torso = Vector3.ZERO
	gaze = Vector3.ZERO
	hip_shift = Vector3.ZERO
	amount = 0
	dip = 0
	kick = 0
	lead = 0
	follow = 0
	shift = 0
	if active<0: return
	amount = _envelope(0,0.49,0.5,1)
	lead = _envelope(0,0.34,0.50,0.87)
	follow = _envelope(0.13,0.50,0.62,1)
	# Ease into the extension, settle into it and drive back out.
	shift = (lead-follow)
	var settle_in := smoothstep(0.24,0.90,phase_time)*amount
	var press := sin(phase_time*4.2-0.7)*settle_in
	kick = _envelope(0.025,0.47,0.56,0.99)
	dip = follow*(0.91+0.08*settle_in+0.055*press)
	match active:
		0:
			var sweep := side*kick
			hip_shift = Vector3(side*(0.142*kick-0.065*shift+0.023*press),-0.145*lead+0.07*follow-0.028*press,-0.185*kick)
			pelvis = Vector3(-0.11*shift,0.87*sweep,-side*0.41*dip)
			torso = Vector3(-0.32*lead+0.16*follow,-0.23*sweep+0.20*side*shift,side*(0.30*dip-0.10*shift))
		1:
			hip_shift = Vector3(-0.16*kick,-0.165*lead+0.035*follow,-0.171*kick)
			pelvis = Vector3(0,-0.35*kick,0.47*dip)
			torso = Vector3(-0.27*lead,0.12*follow,-0.34*dip)
		2:
			hip_shift = Vector3(0.095*lead,-0.17*lead+0.05*follow,-0.11*kick)
			pelvis = Vector3(0,0.24*kick,-0.56*dip)
			torso = Vector3(-0.24*lead,-0.12*kick,0.33*dip)
		3:
			hip_shift = Vector3(0.055*sin(turn)*amount,0.11*follow-0.08*lead,0.105*lead)
			pelvis = Vector3(0,-0.18*sin(turn)*amount,0.08*shift)
			torso = Vector3(0.28*lead,-0.36*sin(turn)*amount,0.12*shift)
		4:
			hip_shift = Vector3(-0.10*sin(turn)*amount,0.20*lead-0.04*follow,-0.09*lead)
			pelvis = Vector3(0,-0.43*sin(turn)*amount,0.23*shift)
			torso = Vector3(-0.26*lead,0.33*sin(turn)*amount,-0.16*shift)
		5:
			hip_shift = Vector3(0,-0.19*lead+0.075*follow,-0.08*kick)
			pelvis = Vector3(0.14*follow,0,0)
			torso = Vector3(-0.28*lead+0.67*follow,0,0)
		6:
			hip_shift = Vector3(0,0.14*follow-0.055*lead,0.36*kick)
			pelvis = Vector3(-0.43*follow,0,0)
			torso = Vector3(-0.22*lead,0,0)
		7:
			hip_shift = Vector3(0.125*kick,0.085*lead-0.06*follow,-0.045*lead)
			pelvis = Vector3(0,-0.57*kick,0.29*follow)
			torso = Vector3(-0.19*lead,0.41*follow,-0.34*kick)
	hip_shift.y += 0.019*press
	torso.x += 0.065*press
	gaze = -(pelvis+torso)*Vector3(0.67,0.89,0.68)
	gaze.x -= 0.14*follow
	gaze.y += 0.16*side*shift

func feet_attached(i: int) -> bool:
	return active not in [4,6] and (active!=7 or i==0)

func knee_hint(dir: Vector3,s: float) -> Vector3:
	if active<0: return dir
	var hint := Basis.from_euler(pelvis)*dir
	hint.x += s*(0.33*follow+0.18*lead)
	hint.y += -0.91*pelvis.z*s + 0.24*lead
	if active==6: hint.z += 0.8*follow
	if active==7 and s<0: hint.x += 1.32*follow
	return hint

func elbow_hint(dir: Vector3,s: float) -> Vector3:
	if active<0: return dir
	dir.x += s*0.36*lead
	dir.y += 0.32*lead-1.65*s*pelvis.z-0.20*follow
	dir.z += s*0.60*pelvis.y + 0.27*shift
	return dir

func whipping() -> bool:
	return active==0

func request() -> void:
	pending = 0.3

func reset() -> void:
	active = -1
	landing_age = 1
	landing_load = 0
	pending = 0
	progress = 0
	amount = 0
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
		spin += w.y*dt
		flip += w.x*dt
		var left := b._land_at-b.sim_time
		if pending>0 and active<0 and airtime>0.08 and (left>0.51 or b._land_at<0):
			active = selected
			phase_time = 0
			turn = 0
			turns_left = 1
			returning = false
			side = -1.0 if b.in_steer < -0.2 else 1.0
			progress = 0
			pending = 0
		if active >= 0:
			var held := InputMap.has_action("stunt") and Input.is_action_pressed("stunt")
			_advance(dt,left if b._land_at>=0 else 3.0,held)
			if progress >= turns_left:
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
				combo.append("Backflip" if flip>0 else "Frontflip")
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
	landing_age = 1
	landing_load = 0
	pending = maxf(0,pending-dt)
	_pose()
	spin_bar = turn if active==3 else 0.0
	var rot := Basis(Vector3.FORWARD,lean*0.095)
	if active in [0,1,2]: pivot = Vector3(0,0.59,-0.14)
	match active:
		0:
			spin_bar = -side*(0.85*lead+0.24*kick)
			rot = Basis(Vector3.UP,side*1.17*kick)*Basis(Vector3.FORWARD,side*0.94*dip)*Basis(Vector3.RIGHT,-0.20*dip)
		1:
			spin_bar = 0.47*lead
			rot = Basis(Vector3.FORWARD,-0.86*dip)*Basis(Vector3.UP,-0.52*kick)*Basis(Vector3.RIGHT,-0.24*lead)
		2:
			spin_bar = -0.43*lead
			rot = Basis(Vector3.FORWARD,1.22*dip)*Basis(Vector3.UP,0.35*kick)
		4:
			var steer = model.get_node_or_null("Steer")
			if steer: pivot = steer.position
			rot = Basis(Vector3.UP,turn)
		5: rot = Basis(Vector3.RIGHT,0.35*kick)
		6: rot = Basis(Vector3.RIGHT,-0.15*follow)
		7: rot = Basis(Vector3.FORWARD,0.22*kick)
	model.transform = Transform3D(rot,pivot-rot*pivot)

func hips() -> Vector3:
	return hip_shift + Vector3(-0.08*lean,-0.084*impact,0.024*impact)

func foot(f: Transform3D,bike_pose: Transform3D) -> Transform3D:
	var s := signf(f.origin.x)
	match active:
		4:
			f.origin += Vector3(s*0.31*lead,0.54*lead+0.08*s*sin(turn)*amount,0.23*follow)
		6:
			f.origin = f.origin.lerp(Vector3(s*0.20,1.05+0.10*follow,1.21),follow)
			f.origin.y += 0.24*absf(shift)
			f.basis = Basis(Vector3.RIGHT,-0.70*follow)*f.basis
		7:
			if s<0:
				f.origin += Vector3(0.78*follow,0.46*follow+0.47*absf(shift),-0.24*follow)
				f.basis = Basis(Vector3.FORWARD,0.80*follow)*f.basis
			else: f = bike_pose*f
		_: f = bike_pose*f
	return f

func hand(h: Transform3D,grips: Transform3D) -> Transform3D:
	var s := signf(h.origin.x)
	if active == 3:
		h.origin += amount*Vector3(s*0.11,0.27+0.10*s*sin(turn),0.17+0.12*s*cos(turn))
		return h
	h = grips*h
	if active == 5:
		h.origin += Vector3(s*0.32*follow,0.26*lead+0.15*follow,0.52*follow)
		h.basis = Basis(Vector3.FORWARD,s*0.85*follow)*h.basis
	return h
