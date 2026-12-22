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
var whip_time := 0.0
var returning := false
var kick := 0.0
var dip := 0.0
var side := 1.0

# Set the bars first, then kick the rear across and dip the inside grip.
# A tap goes through the full pose. A hold extends the apex until release
# or until the landing predictor needs the wheels back under the rider.
func _whip(dt: float,left: float,held: bool) -> void:
	whip_time += dt
	if not returning:
		progress = minf(0.5,progress+dt/0.82)
		if left<=0.46 or (progress>=0.5 and not held) or whip_time>=2.35:
			returning = true
	if returning:
		progress += dt*maxf(0.5/0.38,(1-progress)/maxf(0.065,left-0.09))
	var p := clampf(progress,0,1)
	kick = smoothstep(0.035,0.49,p)*(1-smoothstep(0.53,0.97,p))
	dip = smoothstep(0.12,0.5,p)*(1-smoothstep(0.5,0.91,p))
	# Keep a little movement in the held pose.
	dip *= 0.97+0.03*sin(whip_time*5.0)

func whipping() -> bool:
	return active==0

func request() -> void:
	pending = 0.3

func reset() -> void:
	active = -1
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
	impact = move_toward(impact,0,dt*3)
	if air:
		airtime += dt
		var w := b.global_basis.inverse()*b.angular_velocity
		spin += w.y*dt
		flip += w.x*dt
		var left := b._land_at-b.sim_time
		if pending>0 and active<0 and airtime>0.08 and (left>0.51 or b._land_at<0):
			active = selected
			if whipping():
				whip_time = 0.0
				returning = false
				side = -1.0 if b.in_steer < -0.2 else 1.0
			progress = 0
			pending = 0
		if active >= 0:
			if whipping():
				var held := InputMap.has_action("stunt") and Input.is_action_pressed("stunt")
				_whip(dt,left if b._land_at>=0 else 3.0,held)
			else:
				var duration := 0.87 if active in [4,6] else 0.67
				progress += dt*maxf(1.0/duration,(1.0-progress)/maxf(0.06,left-0.10) if left>0 else 0.0)
			if progress >= 1.0:
				points += VALUE[active] if MOVES[active] not in combo else 45
				combo.append(MOVES[active])
				active = -1
	else:
		if airtime>0.35:
			impact = clampf(airtime*0.5,0,1)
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
	pending = maxf(0,pending-dt)
	amount = sin(PI*clampf(progress,0,1)) if active>=0 else 0.0
	var turn := TAU*smoothstep(0,1,progress)
	spin_bar = turn if active==3 else 0.0
	var rot := Basis(Vector3.FORWARD,lean*0.095)
	match active:
		0:
			var bars := smoothstep(0,0.36,progress)*(1-smoothstep(0.6,1,progress))
			spin_bar = -side*1.04*bars
			pivot = Vector3(0,0.59,-0.14)
			rot = Basis(Vector3.UP,side*1.13*kick)*Basis(Vector3.FORWARD,side*0.86*dip)*Basis(Vector3.RIGHT,-0.18*dip)
		1: rot = Basis(Vector3.FORWARD,-amount*0.83)*Basis(Vector3.UP,amount*0.52)
		2: rot = Basis(Vector3.FORWARD,amount*1.16)*Basis(Vector3.UP,amount*0.27)
		4: rot = Basis(Vector3.UP,turn)
		5: rot = Basis(Vector3.RIGHT,0.25*amount)
	if active == 4:
		var steer = model.get_node_or_null("Steer")
		if steer: pivot = steer.position
	model.transform = Transform3D(rot,pivot-rot*pivot)

func hips() -> Vector3:
	var d := Vector3(-0.08*lean,-0.084*impact,0.024*impact)
	match active:
		0: d += Vector3(0.105*side*kick,-0.078*dip,-0.114*kick)
		1,2: d += Vector3(0.08,-0.12,0.03)*amount
		4: d += Vector3(0,0.15,0.02)*amount
		5: d += Vector3(0,-0.15,-0.05)*amount
		6: d += Vector3(0,0.10,0.41)*amount
		7: d += Vector3(0.12,0.08,0)*amount
	return d

func foot(f: Transform3D,bike_pose: Transform3D) -> Transform3D:
	var foot_side := signf(f.origin.x)
	match active:
		4: f.origin += Vector3(foot_side*0.28,0.56,0.26)*amount
		6: f.origin = f.origin.lerp(Vector3(foot_side*0.18,1.1,1.24),amount)
		7:
			if foot_side<0: f.origin += Vector3(0.86,0.48,-0.19)*amount
		_: f = bike_pose*f
	return f

func hand(h: Transform3D,grips: Transform3D) -> Transform3D:
	var hand_side := signf(h.origin.x)
	if active == 3:
		h.origin += Vector3(hand_side*0.14,0.27,0.12)*amount
		return h
	h = grips*h
	if active == 5:
		h.origin += Vector3(hand_side*0.54,0.31,0.43)*amount
	return h
