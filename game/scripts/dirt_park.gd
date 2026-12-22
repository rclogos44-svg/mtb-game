extends Node3D
## Metres down -Z. Lanes share a continuous surface on the approaches.
const FIRST := 110.0
const SPAN := 164.0
const WIDTH := 12.0
const NAMES := ["FLOW","PRO","FREERIDE"]
const ROUTES := [
	["Table","Roller","Step up","Table","Hip","Roller","Table","Step down","Table","Roller","Hip","Step up","Table","Canyon"],
	["Table","Double","Hip","Step down","Shark fin","Whale tail","Double","Step up","Canyon","Hip","Shark fin","Double","Whale tail","Summit"],
	["Step down","Hip","Double","Whale tail","Table","Shark fin","Step down","Double","Hip","Canyon","Step up","Whale tail","Double","Summit"]
]
# Lip rise, outgoing slope, gap, landing pitch, landing height offset, pop.
const SPECS := {
	"Table":[3.0,0.65,19.5,0.54,0.0,false],
	"Roller":[2.1,0.45,16.75,0.43,0.0,false],
	"Step up":[3.0,0.71,19.0,0.52,1.0,false],
	"Step down":[2.8,0.60,21.25,0.52,-1.4,false],
	"Hip":[3.0,0.64,19.25,0.54,0.0,false],
	"Double":[4.2,0.90,21.5,0.60,0.0,true],
	"Shark fin":[3.7,0.78,19.25,0.61,0.0,false],
	"Whale tail":[3.2,0.69,19.5,0.58,0.0,false],
	"Canyon":[4.2,0.90,23.5,0.57,-1.6,true],
	"Summit":[4.4,0.93,23.25,0.57,-2.0,true]
}
const BENDS := [0,15,-6,-23,-5,17,30,9,-12,-27,-6,16,-4,0]
const FINISH := FIRST + SPAN*13 + 100.0
var dirt: ShaderMaterial
var message := ""
var notice := 0.0
var bike: Bike
var lane := 1
var guide := true
var queued := -1
var last_hop := false
var changed_at := -100.0
var steering_grace := 0.0
var manual_crossing := false
var old_lane := 1
var launch := -1
var data_only := false
var courses := []
var current := 0
var countdown := 0.0
var on_line := 1

func _ready() -> void:
	for i in 14:
		var lines := []
		for n in 3:
			lines.append(_profile(i,n))
		courses.append(lines)
	_build()

func index_at(u: float) -> int:
	return clampi(floori((u-FIRST+100.0)/SPAN),0,13)

func lip(i: int) -> float:
	return FIRST+i*SPAN

func zone(u: float) -> bool:
	var d := lip(index_at(u))-u
	return (d > 78.0 or d < -51.0) and u < lip(13)-50

func center(u: float) -> float:
	var i := index_at(u)
	if i == 0:
		return 0.0
	var t := clampf((u-lip(i)+104.0)/86.0,0,1)
	return lerpf(BENDS[i-1],BENDS[i],t*t*t*(10+t*(-15+6*t)))

func lane_x(u: float, n: int) -> float:
	var split := smoothstep(4,88,u)*(1.0-smoothstep(FINISH-53,FINISH,u))
	var i := index_at(u)
	var s := u-lip(i)
	var kind: String = ROUTES[n][i]
	var side := -1.0 if n==2 else 1.0
	var hip := 0.0
	if kind in ["Hip","Shark fin"]:
		hip = side * (smoothstep(-34,24,s)*3.4-1.7)*smoothstep(-65,-34,s)*(1.0-smoothstep(40,61,s))
	return center(u)+(n-1)*WIDTH*split + hip

func closest(u: float, x: float) -> int:
	if u < 65 or u > FINISH-40:
		return lane
	var n := 1
	for k in [0,2]:
		if absf(x-lane_x(u,k)) < absf(x-lane_x(u,n)):
			n = k
	return n

func _profile(i: int,n: int) -> Array:
	var kind: String = ROUTES[n][i]
	var p: Array = SPECS[kind]
	var h: float = p[0]
	var gap: float = p[2]
	var m: float = p[3]
	var top: float = h+p[4]
	var floor_y := minf(h,top)-2.6
	if kind in ["Canyon","Summit"]:
		floor_y -= 6.0
	if kind in ["Table","Step up"]:
		floor_y = h-0.65
	var a := [Vector3(-100,14,-0.18),Vector3(-18,0.55,-0.15),Vector3(-11,0,0)]
	a.append_array([Vector3(0,h,p[1]),Vector3(6,floor_y,0),Vector3(gap-5,floor_y,0),
		Vector3(gap,top,-m),Vector3(gap+11,top-11*m,-m),
		Vector3(gap+23,top-17*m,0),Vector3(64,-7,-0.18)])
	return a

func hermite(a: Vector3,b: Vector3,u: float) -> float:
	var t := (u-a.x)/(b.x-a.x)
	return lerpf(a.y,b.y,t*t*(3-2*t))+(b.x-a.x)*t*(1-t)*(a.z*(1-t)-b.z*t)

func grade_y(u: float,n: int) -> float:
	if u < 5: return 0
	if u < 92:
		return hermite(Vector3(5,0,0),Vector3(92,-20.45,-0.15),u)
	if u > FINISH-36:
		return hermite(Vector3(FINISH-36,-301,-0.18),Vector3(FINISH+90,-293,0),u)
	var i := index_at(u)
	var s := u-lip(i)
	var points: Array = courses[i][n]
	var offset := -21.0*(i+1)
	for j in range(1,points.size()):
		if s <= points[j].x:
			var y := hermite(points[j-1],points[j],s)
			if s < -22 and s > -64:
				var t := (s+64.0)/42.0
				var wave := sin(PI*t)
				if ROUTES[n][i] == "Roller":
					y += wave*wave*0.26*(1-cos(TAU*2*t))
				if ROUTES[n][i] == "Whale tail":
					# Starter lip, short opening and upswept timber deck.
					y += 0.65*smoothstep(-62,-53,s)*(1.0-smoothstep(-53,-46,s))
					y += 1.3*smoothstep(-53,-42,s)*(1.0-smoothstep(-42,-22,s))
				if n==2 and ROUTES[n][i]=="Step down":
					y -= 1.2*smoothstep(-58,-55,s)*(1.0-smoothstep(-55,-23,s))
			return y+offset
	return offset-7.0

func bank(u: float) -> float:
	return clampf((center(u+4)+center(u-4)-2*center(u))*1.85,-0.49,0.49)

func _build() -> void:
	if not data_only:
		dirt = ShaderMaterial.new()
		dirt.shader = preload("res://scripts/redpine.gdshader")
		var texture := NoiseTexture2D.new()
		var noise := FastNoiseLite.new()
		noise.frequency = 0.045
		texture.noise = noise
		texture.seamless = true
		dirt.set_shader_parameter("soil",texture)
	for i in 14:
		_section(i)
	if not data_only: _dress()

func _section(i: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var start := -16.0 if i==0 else lip(i)-100
	var end := FINISH+90 if i==13 else lip(i)+64
	var u := start
	var row := 0
	const X := [-42,-26,-20,-17,-15,-12,-9,-7,-5,-3,0,3,5,7,9,12,15,17,20,26,42]
	while true:
		var c := center(u)
		var k := bank(u)
		var h := [grade_y(u,0),grade_y(u,1),grade_y(u,2)]
		for j in X.size():
			var x := float(X[j])
			var route := clampi(roundi(x/WIDTH)+1,0,2)
			var edge := maxf(0,absf(x)-16)
			var y: float = h[route]
			if absf(x)>4 and absf(x)<8:
				y = lerpf(h[1],h[0 if x<0 else 2],smoothstep(4,8,absf(x)))
			var local := x-WIDTH*(route-1)
			if i % 4 == 2 and absf(x) >= 15:
				y += smoothstep(15,20,absf(x))*3.2*smoothstep(-93,-73,u-lip(i))*(1.0-smoothstep(-50,-21,u-lip(i)))
			if ROUTES[route][i]=="Shark fin":
				var d := u-lip(i)
				y += smoothstep(1.6,4.5,absf(local))*smoothstep(-11,0,d)*(1.0-smoothstep(0,6,d))*1.5
			var outside := maxf(0.0,-local*signf(k))
			y += absf(k)*(0.16*outside*outside-0.12*local*signf(k))
			y += edge*(0.23+0.18*sin(0.08*u+x))
			st.set_uv(Vector2(x,u))
			var wood: bool = ROUTES[route][i] == "Whale tail"
			st.set_uv2(Vector2(1.0 if wood else (-1.0 if route==2 and ROUTES[route][i]=="Step down" else 0.0),float(i)))
			st.add_vertex(Vector3(c+x,y,-u))
			if row and j:
				var b := row*X.size()+j
				var a := b-X.size()
				for idx in [a-1,b-1,b,a-1,b,a]:
					st.add_index(idx)
		row+=1
		if u>=end: break
		u = minf(end,u+(0.25 if u>=lip(i)-16 and u<lip(i)+52 else 1.0))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = dirt
	mi.visibility_range_end = 285
	add_child(mi)
	mi.create_trimesh_collision()

# The selected line is a navigation target, never a tether. Manual steering
# cancels a menu transfer. Follow the physical lane once the bike crosses.
func _track_transfer(b: Bike,u: float,dt: float,grounded: bool) -> void:
	if grounded and absf(b.in_steer)>=0.025:
		changed_at = -100.0
		manual_crossing = true
		steering_grace = 0.65
	elif grounded:
		steering_grace = maxf(0,steering_grace-dt)
	if u < 24 or u > FINISH-40 or b.bailed: return
	if u>=changed_at and u<changed_at+68: return
	var nearest := on_line
	if u<65 and manual_crossing:
		nearest = clampi(roundi((b.position.x-center(u))/(WIDTH*smoothstep(4,88,u)))+1,0,2)
	var offset := absf(b.position.x-lane_x(u,lane))
	var distance := absf(b.position.x-lane_x(u,nearest))
	if nearest!=lane and distance+0.35<offset and (manual_crossing or grounded or not guide):
		lane = nearest
		queued = -1
		steering_grace = minf(steering_grace,0.16)
		manual_crossing = false
		say(NAMES[lane]+"   /   TRANSFER")
	elif grounded and steering_grace<=0 and offset<2.0:
		manual_crossing = false

func ride(b: Bike,dt: float) -> void:
	var u := -b.position.z
	if u < -16 or u > FINISH+90 or absf(b.position.x-center(u))>42: return
	current = index_at(u)
	countdown = lip(current)-u
	on_line = closest(u,b.position.x)
	var grounded := b.rear.contact or b.front.contact
	# Register real flights only. A short touchdown on the uphill face of
	# a marked gap is a case even if the shock could bounce the bike over.
	if b.sim_time < 0.05 or b.bailed:
		changed_at = -100.0
		manual_crossing = false
		steering_grace = 0
		launch = -1
		queued = -1
	_track_transfer(b,u,dt,grounded)
	if not grounded and countdown < -1 and countdown > -4 and b.air_time > 0.025:
		launch = current
	if grounded and launch >= 0:
		var feature: Array = SPECS[ROUTES[on_line][launch]]
		if feature[5] and u < lip(launch) + feature[2] - 0.15 and u > lip(launch)+4:
			b.bail("short on POP gap")
			say("SHORT    /    TAP HOP ON GREEN")
		launch = -1
	var pedal := b.in_pedal
	var speed := b.linear_velocity.length()
	var pop: bool = SPECS[ROUTES[on_line][current]][5]
	if b.in_hop and not last_hop and countdown<=30 and countdown>1 and pop:
		queued = current
	last_hop = b.in_hop
	if queued == current and countdown <= 30 and pop:
		b.in_hop = countdown > 0.45 and countdown < 9.8
		if countdown <= 0.45:
			if grounded and ROUTES[on_line][current] in ["Canyon","Summit"]:
				b.apply_central_impulse(Vector3.UP*b.mass*b.hop_charge*0.68)
			queued = -1
	if not grounded or b.bailed: return
	if guide and steering_grace<=0 and absf(b.in_steer)<0.025 and speed>2.0 and -b.linear_velocity.z>1.0:
		var look := clampf(speed*0.77,5,15)
		var goal := lane_x(u+look,lane)
		if u>=changed_at and u<changed_at+68.0:
			goal = lerpf(lane_x(u+look,old_lane),goal,smoothstep(changed_at,changed_at+65,u+look))
		var dx := goal-b.position.x
		var heading := -b.global_basis.z
		var err := atan2(heading.x,-heading.z)-atan2(dx,look)
		# When coasting diagonally between lines, let the rider finish
		# crossing before steering assistance comes back in.
		var lateral := b.linear_velocity.x + b.linear_velocity.z*(lane_x(u+1,lane)-lane_x(u,lane))
		var offset := b.position.x-lane_x(u,lane)
		if not (manual_crossing and offset*lateral>0.3 and absf(lateral)>0.55):
			b.in_steer = clampf(2.2*err*speed*speed/(look*8.2),-1,1)
	if guide and pedal>0.4 and b.in_brake<0.05 and countdown>11.3 and countdown<70:
		var f := b.linear_velocity.normalized()
		b.apply_central_force(f*b.mass*clampf((18.1-speed)*4.0,-5,3.4))

func select_line(n: int) -> void:
	if not bike: return
	var u := -bike.position.z
	if u < 27 or zone(u):
		manual_crossing = false
		steering_grace = 0
		old_lane = lane
		changed_at = u if u>=27 else -100.0
		lane = clampi(n,0,2)
		queued = -1
		guide = true
		say(NAMES[lane]+"   /   LINE SELECTED")
	else:
		say("SWITCH AFTER LANDING")

func say(t: String) -> void:
	message = t
	notice = 1.6

func cue() -> bool:
	return SPECS[ROUTES[on_line][current]][5]

func timer_text() -> String:
	var u := -bike.position.z
	if u > FINISH: return "FINISH    /    BRAKE"
	var prefix := "%s   %02d/14" % [NAMES[on_line],current+1]
	if countdown > 0 and countdown <= 48:
		var instruction := "ROLL   •   NO HOP"
		if cue():
			instruction = "POP   •   GET READY"
			if countdown <= 30: instruction = "POP   •   TAP HOP"
			if queued == current: instruction = "POP   •   ARMED"
		return "%s    %s    %d m" % [prefix,instruction,ceili(countdown)]
	if notice > 0: return message
	if u < 12: return NAMES[lane]+"   /   HOLD PEDAL"
	if zone(u): return NAMES[lane]+"   /   TRANSFER OPEN"
	return prefix+"   "+String(ROUTES[on_line][current]).to_upper()

func _process(dt: float) -> void:
	notice = maxf(0,notice-dt)

func _text(pos: Vector3, title: String, size: float) -> void:
	var l := Label3D.new()
	l.text = title
	l.font_size = 72
	l.pixel_size = size/72
	l.outline_size = 10
	l.position = pos
	l.visibility_range_end = 85
	add_child(l)

func _dress() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 674
	var trees: Array[Transform3D] = []
	var grass: Array[Transform3D] = []
	var rocks: Array[Transform3D] = []
	var logs: Array[Transform3D] = []
	var wood := Color("795434")
	var black := Color("192121")
	var lamps := []
	for color in [Color("ff2424"),Color("18ff6a")]:
		var lamp := SphereMesh.new()
		lamp.radial_segments = 12
		lamp.rings = 6
		var mat := _paint(color)
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.0
		lamp.material = mat
		lamps.append(lamp)
	for i in 14:
		for n in 3:
			var u := lip(i)-3
			var v := Vector3(center(u)+WIDTH*(n-1)+3.55,grade_y(u,n),-u)
			var green: bool = SPECS[ROUTES[n][i]][5]
			_box(v+Vector3.UP*1.65,Vector3(0.13,3.7,0.13),black)
			_box(v+Vector3.UP*3.0,Vector3(1.2,1.74,0.28),black)
			var light := MeshInstance3D.new()
			light.mesh = lamps[int(green)]
			light.scale = Vector3(0.89,0.89,0.27)
			light.position = v + Vector3(0,3.29,0.18)
			light.visibility_range_end = 130
			add_child(light)
			_text(v+Vector3(0,2.49,0.16),"POP" if green else "ROLL",0.32)
			if ROUTES[n][i] in ["Canyon","Summit","Whale tail"]:
				for side in [-1,1]:
					for h in 6:
						_box(Vector3(center(u)+WIDTH*(n-1),grade_y(lip(i),n)-h*0.44-0.3,-lip(i)-0.23-h*0.37)+Vector3.RIGHT*side*3.95,Vector3(0.22,0.41,2.6),wood)
		# Scattered stone outcrops below the rock drop and along ravines.
			if ROUTES[n][i] in ["Canyon","Summit"] or (n==2 and ROUTES[n][i]=="Step down"):
				for j in 24:
					var d := lip(i)+rng.randf_range(4,18)
					if ROUTES[n][i]=="Step down": d = lip(i)+rng.randf_range(-61,-49)
					var p := Vector3(center(d)+WIDTH*(n-1)+(-4.6 if j%2 else 4.6),grade_y(d,n),-d)
					rocks.append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3(1.4,2.2,2.3)),p))
		var z := lip(i)-56
		for side in [-1,1]:
			var pos := Vector3(center(z)+side*18.7,grade_y(z,1)+1.4,-z)
			_box(pos,Vector3(4,1,0.12),Color("c84e24") if i%2 else black)
			_text(pos+Vector3.BACK*0.09,["REDPINE","AXLE  /  CO","RIDGEWORKS"][i%3],0.42)
			for dx in [-1.65,1.65]:
				_box(pos+Vector3(dx,-1,0),Vector3(0.11,2.2,0.11),wood)
	for j in 12500:
		var u := rng.randf_range(0,FINISH+50)
		var x := rng.randf_range(19.5,38) if j<3600 else rng.randf_range(17.1,22.0)
		if j%2: x = -x
		var y := grade_y(u,0 if x<0 else 2)+(absf(x)-16)*0.23
		var v := Vector3(center(u)+x,y,-u)
		var yaw := Basis(Vector3.UP,rng.randf_range(0,TAU))
		if j < 3600:
			var h := rng.randf_range(7,16)
			trees.append(Transform3D(yaw.scaled(Vector3.ONE*h),v-Vector3.UP*1.9))
		elif j < 4800:
			var r := rng.randf_range(0.4,2.0)
			rocks.append(Transform3D(yaw.scaled(Vector3(1.7,1,1)*r),v))
			if j%6==0: logs.append(Transform3D(yaw*Basis(Vector3.RIGHT,1.47),v))
		else:
			grass.append(Transform3D(yaw.scaled(Vector3.ONE*rng.randf_range(0.4,1.1)),v-Vector3.UP*0.15))
	_batch(_pine(),trees,145)
	_batch(_tuft(),grass,42)
	var rock := SphereMesh.new()
	rock.radial_segments = 7
	rock.rings = 3
	rock.material = _paint(Color("786c60"))
	_batch(rock,rocks,90)
	var log_mesh := CylinderMesh.new()
	log_mesh.height = 4.2
	log_mesh.top_radius = 0.19
	log_mesh.bottom_radius = 0.28
	log_mesh.radial_segments = 7
	log_mesh.material = _paint(wood)
	_batch(log_mesh,logs,70)
	for side in [-1,1]:
		_box(Vector3(4*side,grade_y(FINISH,1)+3,-FINISH),Vector3(0.34,6.5,0.34),black)
	var gate := Vector3(0,grade_y(FINISH,1)+6,-FINISH)
	_box(gate,Vector3(8.4,1.3,0.3),Color("c74a20"))
	_text(gate+Vector3.BACK*0.18,"REDPINE   /   FINISH",0.65)
	_ridges(rng)
func _paint(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	return m


func _box(pos: Vector3, size: Vector3, color: Color) -> void:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.visibility_range_end = 110
	node.material_override = _paint(color)
	node.position = pos
	add_child(node)


func _batch(mesh: Mesh, poses: Array[Transform3D], distance: float) -> void:
	# Split by trail sector so the engine can cull distant stands on mobile.
	var groups := {}
	for pose in poses:
		var sector := floori(-pose.origin.z / 80.0)
		if not groups.has(sector):
			groups[sector] = []
		groups[sector].append(pose)
	for group in groups.values():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = group.size()
		for i in group.size():
			batch.set_instance_transform(i, group[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.visibility_range_end = distance
		if distance < 50:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _colored() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := _paint(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	return st


func _pine() -> Mesh:
	var st := _colored()
	for layer in 7:
		var y := 0.0 if layer == 0 else 0.09 + layer*0.112
		var radius := 0.022 if layer == 0 else 0.20 - 0.022*layer
		var top := 0.92 if layer == 0 else minf(y + 0.36, 1.03)
		for j in 11:
			var a := j * TAU/11 + layer*1.7
			var b := a + TAU/11
			var color := Color("503522") if layer == 0 else Color("163c32").lerp(Color("59804b"), layer*0.095)
			st.set_color(color)
			st.add_vertex(Vector3(cos(a)*radius, y+sin(5*a)*0.03, sin(a)*radius))
			st.add_vertex(Vector3(cos(b)*radius, y+sin(5*b)*0.03, sin(b)*radius))
			st.set_color(color.lightened(0.08))
			st.add_vertex(Vector3.UP*top)
	st.generate_normals()
	return st.commit()


func _tuft() -> Mesh:
	var st := _colored()
	var wind := ShaderMaterial.new()
	wind.shader = preload("res://scripts/meadow.gdshader")
	st.set_material(wind)
	for j in 7:
		var d := Vector3.RIGHT.rotated(Vector3.UP, j*2.4)
		var w := d.cross(Vector3.UP)*0.075
		st.set_color(Color("51532b"))
		st.add_vertex(d*0.12-w)
		st.add_vertex(d*0.12+w)
		st.set_color(Color("d0b866"))
		st.add_vertex(d*0.6 + Vector3.UP*(0.7+0.24*sin(j)))
	st.generate_normals()
	return st.commit()


func _ridges(rng: RandomNumberGenerator) -> void:
	var st := _colored()
	for layer in 3:
		var last := Vector3.ZERO
		for j in 81:
			var x := (j - 40)*10.0
			var h := 28.0*layer + 29*sin(j*0.37+layer) + rng.randf_range(-9,14)
			var peak := Vector3(x,h-290,-FINISH-115-85*layer+rng.randf_range(-20,20))
			if j:
				st.set_color(Color("364f4b").lerp(Color("80929c"), layer*0.36))
				for v in [last,peak,peak-Vector3.UP*220,last,peak-Vector3.UP*220,last-Vector3.UP*220]:
					st.add_vertex(v)
			last = peak
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	add_child(mi)
