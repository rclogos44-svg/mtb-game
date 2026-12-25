extends Node3D
## Poses the Blender model from the physics: every linkage part follows the
## solved kinematics for the current rear travel, the fork lowers slide up the
## stanchions, wheels spin, cranks turn and the rider's pedalling animation is
## locked to the real crank angle.

@export var bike_path: NodePath = ^".."

var bike: Bike
var model: Node3D
var parts := {}
var rest := {}
var anim: AnimationPlayer
var style := preload("res://scripts/air_style.gd").new()
var outfit := preload("res://scripts/rider_outfit.gd").new()
var skel: Skeleton3D
var arm_bones := []      # [[upperarm, forearm, hand], ...]
var anim_len := 2.0
var pedal_anim: Animation
var pose_tracks := []        # [track, bone, type]
var g: Dictionary
var ring_r := 0.06
var cog_r := 0.026


func _ready() -> void:
	bike = get_node(bike_path)
	model = $BikeModel
	g = bike.geo if not bike.geo.is_empty() else JSON.parse_string(FileAccess.get_file_as_string(Bike.GEO_PATH))
	for n in ["Chainstay", "Seatstay", "Rocker", "ShockBody", "ShockShaft", "Steer", "ForkLower",
			"FrontWheel", "RearWheel", "Cranks", "PedalL", "PedalR", "ChainTop", "ChainBot", "ShockSpring"]:
		var node := model.find_child(n, true, false) as Node3D
		if node == null:
			push_warning("bike model is missing " + n)
			continue
		parts[n] = node
		rest[n] = node.transform
	ring_r = float(g["chainring_teeth"]) * 0.0127 / TAU
	cog_r = float(g["cog_teeth"]) * 0.0127 / TAU
	for n in $Rider.find_children("*", "Skeleton3D", true, false):
		skel = n
	anim = $Rider.find_child("AnimationPlayer", true, false)
	if skel:
		outfit.fit($Rider, skel)
		preload("res://scripts/full_face.gd").fit($Rider, skel)
		for s in ["R", "L"]:
			var ids := [skel.find_bone("upperarm." + s), skel.find_bone("forearm." + s), skel.find_bone("hand." + s)]
			if not ids.has(-1):
				arm_bones.append(ids)
	if anim:
		# we sample the pedalling animation ourselves (at the crank angle) every
		# tick, so each frame starts from the clean pose before the body is adjusted
		anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		anim.active = false
		var names := anim.get_animation_list()
		var pick := "Pedal" if anim.has_animation("Pedal") else (names[0] if names.size() > 0 else "")
		if pick != "":
			pedal_anim = anim.get_animation(pick)
			anim_len = pedal_anim.length
			if skel:
				for ti in pedal_anim.get_track_count():
					var bone := skel.find_bone(String(pedal_anim.track_get_path(ti).get_concatenated_subnames()))
					var ty := pedal_anim.track_get_type(ti)
					if bone >= 0 and (ty == Animation.TYPE_POSITION_3D or ty == Animation.TYPE_ROTATION_3D):
						pose_tracks.append([ti, bone, ty])
	_shadows($Rider)
	_shadows(model)
	bike.bailed_signal.connect(_start_bail)
	bike.unbailed_signal.connect(_end_bail)


func _shadows(n: Node) -> void:
	if n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for c in n.get_children():
		_shadows(c)


static func ang(v: Vector2) -> float:
	return atan2(v.y, v.x)


static func uv(p) -> Vector2:
	return Vector2(p[0], p[1])


var attack := 0.0          # 0..1, how hard the rider is visibly sprinting
var rock := 0.0            # rad, bike rocked under the rider while sprinting


func _physics_process(dt: float) -> void:
	# on the physics tick, so the bike's interpolation carries every part smoothly
	if bike == null or bike.linkage == null:
		return
	style.step(bike,dt,model,Vector3(0,1,-0.22))
	_rear()
	_front()
	_drivetrain(dt)
	# sprinting: the rider drops into an attack posture (the bike stays put)
	var want := bike.pedal_effort() if (bike.rear.contact and bike.cadence_rpm > 20.0 and not bike.bailed) else 0.0
	attack = move_toward(attack, want, 3.0 * dt)


func _set_rot(name: String, angle: float, pos = null) -> void:
	if not parts.has(name):
		return
	var t: Transform3D = rest[name]
	t.basis = Basis(Vector3.RIGHT, angle) * t.basis
	if pos != null:
		t.origin = pos
	parts[name].transform = t


func _rear() -> void:
	var pose := bike.linkage.pose_at(bike.rear.s)
	var P := uv(g["P"])
	var H0 := uv(g["H0"])
	var B0 := uv(g["B0"])
	var C0 := uv(g["C0"])
	var F := uv(g["F"])
	var H: Vector2 = pose["H"]
	var B: Vector2 = pose["B"]
	var C: Vector2 = pose["C"]
	_set_rot("Chainstay", pose["theta"])
	_set_rot("Seatstay", ang(B - H) - ang(B0 - H0), Bike.uv3([H.x, H.y]))
	_set_rot("Rocker", pose["phi"])
	var shock_rot := ang(C - F) - ang(C0 - F)
	_set_rot("ShockBody", shock_rot)
	_set_rot("ShockShaft", shock_rot, Bike.uv3([C.x, C.y]))
	if parts.has("ShockSpring"):
		# spring runs from the preload collar (on the body) to the retainer (on the shaft)
		var free_len: float = float(g["shock_eye"]) - 0.036 - 0.024
		var k := (free_len - bike.linkage.stroke_at(bike.rear.s)) / free_len
		var ts: Transform3D = rest["ShockSpring"]
		ts.basis = ts.basis * Basis.from_scale(Vector3(1.0, k, 1.0))
		parts["ShockSpring"].transform = ts
	if parts.has("RearWheel"):
		var t: Transform3D = rest["RearWheel"]
		t.basis = t.basis * Basis(Vector3.RIGHT, -bike.rear.spin)
		parts["RearWheel"].transform = t


func _front() -> void:
	if parts.has("Steer"):
		var t: Transform3D = rest["Steer"]
		t.basis = t.basis * Basis(Vector3.UP, bike.bar_angle + style.spin_bar)
		parts["Steer"].transform = t
	if parts.has("ForkLower"):
		var t2: Transform3D = rest["ForkLower"]
		t2.origin += Vector3(0.0, bike.front.s, 0.0)
		parts["ForkLower"].transform = t2
	if parts.has("FrontWheel"):
		var t3: Transform3D = rest["FrontWheel"]
		t3.basis = t3.basis * Basis(Vector3.RIGHT, -bike.front.spin)
		parts["FrontWheel"].transform = t3


func _drivetrain(dt: float) -> void:
	var a := bike.crank_angle
	cog_r = float(bike.cog_teeth()) * 0.0127 / TAU      # chain runs onto the gear in use
	if parts.has("Cranks"):
		var t: Transform3D = rest["Cranks"]
		t.basis = Basis(Vector3.RIGHT, -a) * t.basis
		parts["Cranks"].transform = t
	for p in ["PedalL", "PedalR"]:
		if parts.has(p):
			var tp: Transform3D = rest[p]
			tp.basis = tp.basis * Basis(Vector3.RIGHT, a)
			parts[p].transform = tp
	# chain runs: chainring (on the frame) to the cog / jockey (on the swingarm)
	var theta: float = bike.linkage.pose_at(bike.rear.s)["theta"]
	var P := uv(g["P"])
	var axle := uv(g["rear_axle"])
	var lo_j := axle + Vector2(0.020, -0.170)
	var bb := uv(g["bb"])
	var axle_now := P + (axle - P).rotated(theta)
	var lo_now := P + (lo_j - P).rotated(theta)
	_chain("ChainTop", bb + Vector2(0, ring_r + 0.002), axle_now + Vector2(0, cog_r + 0.002))
	_chain("ChainBot", bb + Vector2(0, -ring_r - 0.002), lo_now + Vector2(-0.003, -0.018))
	if ragdoll:
		return                       # the rider is off the bike, physics has him
	# rider follows the crank
	if pedal_anim and skel:
		var t := fposmod(a, TAU) / TAU * anim_len
		# start from the rest pose: the animation only keys rotations (and the
		# hips' position), so anything the body solver moved must be cleared
		skel.reset_bone_poses()
		for tr in pose_tracks:
			if tr[2] == Animation.TYPE_POSITION_3D:
				skel.set_bone_pose_position(tr[1], pedal_anim.position_track_interpolate(tr[0], t))
			else:
				skel.set_bone_pose_rotation(tr[1], pedal_anim.rotation_track_interpolate(tr[0], t))
	_rider_body(dt)


## Rider body. The baked animation is the pedalling stroke with the bike level
## and the bars straight. On top of it the hips are a sprung, damped mass that
## reacts to the bike (sinking on landings, surging and bracing under braking,
## crouching to load a hop), then the legs are re-solved so the feet stay on
## the pedals and the arms so the hands stay on the (steered) grips.
var hip_off := Vector3.ZERO          # in the bike's local frame (m)
var hip_vel := Vector3.ZERO
var _v_prev := Vector3.ZERO
var leg_bones := []                  # [[thigh, shin, foot], ...]
var hips_bone := -1
var spine_bone := -1
var chest_bone := -1
var head_bone := -1
var trick := 0.0                     # 0..1, how far into a trick pose the rider is
var corner := 0.0                    # smoothed lateral g, + = turning left
var trick_soft := 0.0                # eased version used for the tuck (spins, frontflips)
var trick_amp := 1.0                 # how big the tuck is (smaller for spins / frontflips)
var trick_pitch := 0.0               # +1 backflip, -1 frontflip (smoothed)
var trick_spin := 0.0                # +1 spinning left, -1 right (smoothed)
var foot_miss := 0.0
var hand_miss := 0.0                 # how far the hands ended from the grips last tick (m)

const HIP_FREQ := 1.7                # Hz, rider's legs/arms as a suspension
const HIP_DAMP := 0.65
const HIP_MIN := Vector3(-0.05, -0.24, -0.12)
const HIP_MAX := Vector3(0.05, 0.10, 0.26)


func _rider_body(dt: float) -> void:
	if skel == null:
		return
	if hips_bone < 0:
		hips_bone = skel.find_bone("hips")
		spine_bone = skel.find_bone("spine")
		chest_bone = skel.find_bone("chest")
		head_bone = skel.find_bone("head")
		for s in ["R", "L"]:
			var ids := [skel.find_bone("thigh." + s), skel.find_bone("shin." + s), skel.find_bone("foot." + s)]
			if not ids.has(-1):
				leg_bones.append(ids)
		_v_prev = bike.linear_velocity
	if hips_bone < 0:
		return

	# --- hips as a spring-mass riding on the bike
	var basis_inv := bike.global_transform.basis.inverse()
	var acc := (bike.linear_velocity - _v_prev) / maxf(dt, 1e-4)
	_v_prev = bike.linear_velocity
	var felt := basis_inv * (acc - Vector3(0.0, -Bike.GRAV, 0.0))   # specific force, bike frame
	var extra := felt - Vector3(0.0, Bike.GRAV, 0.0)
	if not (bike.rear.contact or bike.front.contact):
		extra = Vector3.ZERO                                           # weightless in the air
	extra = extra.clamp(Vector3(-25, -40, -25), Vector3(25, 40, 25))
	outfit.step(dt, extra, hip_vel, bike.linear_velocity.length())
	var target := Vector3.ZERO
	target.y -= 0.09 * bike.hop_charge                                  # crouch to load a hop...
	target.z += 0.17 * bike.hop_charge                                  # ...down and back, behind the saddle
	target.y += 0.08 * bike.pump_ext                                   # legs straighten to push the bike down (pump)
	target.z += 0.10 * bike.weight_back                                 # hips back under braking
	target.z += 0.12 * clampf(bike.in_tilt, -0.6, 1.0)                  # lean back for a wheelie / flip, forward for a nose-down
	if bike.wheelie:
		target.y -= 0.04
	var airborne := not (bike.rear.contact or bike.front.contact)
	if airborne:
		target.y -= 0.06                                                # ready position in the air
	# Tricks: when throwing (or still rotating through) a flip or spin the rider
	# tucks: hips drop toward the bike so the knees and elbows fold deep,
	# hips go back for a backflip and over the bars for a frontflip.
	var w_local := bike.global_transform.basis.inverse() * bike.angular_velocity
	var want := 0.0
	var want_pitch := 0.0
	var want_spin := 0.0
	if airborne:
		want = maxf(maxf(absf(bike.in_tilt), absf(bike.in_steer) * 0.8), clampf(maxf(absf(w_local.x) / 4.0, absf(w_local.y) / 3.5), 0.0, 1.0))
		want_pitch = clampf(bike.in_tilt + w_local.x / 5.0, -1.0, 1.0)
		want_spin = clampf(bike.in_steer + w_local.y / 4.0, -1.0, 1.0)
	# Lead with the head, draw the bike in over the shoulder, then open
	# the knees and spot the slope as the rotation finishes.
	var over := 0.0
	if bike.rodeo_side!=0:
		var p := bike.rodeo_phase
		over = smoothstep(0.0,0.23,p)*(1.0-smoothstep(0.76,0.96,p))
		over *= 0.65+0.35*absf(sin(PI*bike.flip_turns))
		want = 1.0-smoothstep(0.72,0.95,p)
		want_pitch = (1.0-1.48*over)*want
		want_spin = bike.rodeo_side*(1.0-smoothstep(0.58,0.88,p))
	# backflips snap into their laid-out pose; spins and frontflips ease in
	# over ~0.6 s (the rotation itself starts at once - that's physics) and
	# stay smaller and softer
	var bf := maxf(trick_pitch, 0.0)
	trick = move_toward(trick, want, (lerpf(1.7, 5.0, bf) if want > trick else 2.5) * dt)
	trick_soft = lerpf(trick * trick * (3.0 - 2.0 * trick), trick, bf)
	# Open the tuck as the landing approaches. Leave room for the authored
	# pose when the player layers a trick over a rotation.
	var recovery := 1.0
	if airborne and bike._land_at>=0:
		recovery = smoothstep(0.04,0.42,bike._land_at-bike.sim_time)
	var rotation_weight := (1.0-0.87*style.amount)*recovery
	trick_amp = lerpf(0.72, 1.0, bf)*rotation_weight
	trick_pitch = move_toward(trick_pitch, want_pitch, 4.0 * dt)
	trick_spin = move_toward(trick_spin, want_spin, 4.0 * dt)
	# backflips are laid out (body stretched long and arched, arms and legs
	# nearly straight); frontflips and spins are tucked
	var lay := trick * maxf(trick_pitch, 0.0)*rotation_weight
	# spins are tucked too, but less than flips
	var spin_share := absf(trick_spin) / (absf(trick_spin) + absf(trick_pitch) + 0.001)
	var tuck := maxf(trick_soft - lay, 0.0) * lerpf(1.0, 0.6, spin_share) * trick_amp
	target.y += -0.17 * tuck + 0.014 * lay
	# hard pedalling: attack position, hips drop on every downstroke and sway
	# against the bike, which rocks under the rider
	var ca := bike.crank_angle
	target.y += -0.035 * attack - 0.012 * attack * (0.5 - 0.5 * cos(2.0 * ca))
	target.z += -0.02 * attack                                       # hips a touch forward, over the cranks
	# cornering: the rider rides the turn with his body - hips to the inside
	# (the bike itself only tips a little), shoulders lean in, eyes ahead
	var lat_now := 0.0
	if bike.rear.contact or bike.front.contact:
		lat_now = clampf(bike.angular_velocity.y * bike.linear_velocity.length() / 9.81, -1.0, 1.0)
	corner = lerpf(corner, lat_now, 1.0 - exp(-6.0 * dt))
	target.x += -0.05 * corner + 0.023*attack*sin(ca)
	target.y -= 0.026*absf(corner)
	target.z += 0.10 * trick * trick_pitch * rotation_weight + 0.014 * lay
	var spot := trick_spin*rotation_weight
	target.x -= 0.045*spot*trick_soft
	var w := TAU * HIP_FREQ
	var a := -w * w * (hip_off - target) - 2.0 * HIP_DAMP * w * hip_vel - extra * 0.55
	hip_vel += a * dt
	hip_off += hip_vel * dt
	var clamped := hip_off.clamp(HIP_MIN, HIP_MAX)
	if clamped != hip_off:
		hip_vel *= 0.3
		hip_off = clamped

	# --- remember where the animation put the hands and feet, then move the hips
	var feet := []
	for ids in leg_bones:
		feet.append(skel.get_bone_global_pose(ids[2]))
	var hands := []
	for ids in arm_bones:
		hands.append(skel.get_bone_global_pose(ids[2]))
	var hp := skel.get_bone_global_pose(hips_bone)
	# skeleton space is the bike model's space (both sit at the Visual origin)
	var local_off := Vector3(hip_off.x, hip_off.y, hip_off.z + maxf(-hip_off.y, 0.0) * 0.5)
	hp.origin += local_off + style.hips()
	var posing := style.active>=0
	hp.basis = Basis.from_euler(style.pelvis)*hp.basis
	skel.set_bone_global_pose(hips_bone, hp)
	var D := Transform3D.IDENTITY
	if parts.has("Steer"):
		D = parts["Steer"].transform * (rest["Steer"] as Transform3D).affine_inverse()
	if posing or trick > 0.01:
		# Keep the pelvis inside the reach of both legs throughout the
		# crank stroke. Feet stay on their own moving pedals.
		for i in leg_bones.size():
			if not style.feet_attached(i): continue
			var ids: Array = leg_bones[i]
			var root := skel.get_bone_global_pose(ids[0]).origin
			var knee := skel.get_bone_global_pose(ids[1]).origin
			var reach := root.distance_to(knee)+knee.distance_to(feet[i].origin)
			var delta: Vector3 = model.transform*feet[i].origin-root
			hp.origin += delta-delta.limit_length(reach*0.988)
			skel.set_bone_global_pose(hips_bone,hp)
	# --- chest rounds and the head spots: thrown back to find the landing in a
	# backflip, tucked in a frontflip, turned into a spin
	if chest_bone >= 0 and (posing or trick > 0.01):
		var cb := skel.get_bone_global_pose(chest_bone)
		var lay_c := trick * maxf(trick_pitch, 0.0)
		cb.basis = (Basis(Vector3.RIGHT, -0.22 * maxf(trick_soft - lay_c, 0.0) * trick_amp + 0.24 * lay_c * rotation_weight) * cb.basis).orthonormalized()
		cb.basis = Basis.from_euler(style.torso*0.36)*cb.basis
		skel.set_bone_global_pose(chest_bone, cb)
	if head_bone >= 0 and (trick > 0.01 or absf(corner) > 0.02):
		var hb := skel.get_bone_global_pose(head_bone)
		var look := Basis(Vector3.UP, 0.76 * spot + 0.3 * corner) * Basis(Vector3.RIGHT, (0.55 + 0.3 * maxf(trick_pitch, 0.0)) * trick_soft * trick_amp * trick_pitch)
		hb.basis = (look * hb.basis).orthonormalized()
		skel.set_bone_global_pose(head_bone, hb)

	if spine_bone >= 0:
		# Upper body: twist with the bars, and fold forward at the hips only as
		# much as needed for both hands to reach their grips (as a rider does
		# when crouching low or reaching for a turned bar).
		var sp0 := skel.get_bone_global_pose(spine_bone)
		# shoulders lead a spin; the chest drops toward the bars in a tuck
		var lay_s := trick * maxf(trick_pitch, 0.0)
		var twist := Basis(Vector3.UP, bike.bar_angle * 0.6 + 0.51 * trick * spot) * Basis(Vector3.BACK, 0.2 * corner + 0.16 * over * bike.rodeo_side * rotation_weight)
		twist = Basis.from_euler(style.torso*0.64)*twist
		var fold := clampf(hip_off.y * 0.8, -0.2, 0.05) - 0.25 * maxf(trick_soft - lay_s, 0.0) * trick_amp + 0.12 * lay_s * rotation_weight - 0.16 * attack
		fold -= 0.09*style.impact
		for k in 16:
			var sp := sp0
			sp.basis = (twist * Basis(Vector3.RIGHT, fold) * sp0.basis).orthonormalized()
			skel.set_bone_global_pose(spine_bone, sp)
			if not style.hands_attached(): break
			var worst := 0.0
			for i in arm_bones.size():
				var ids: Array = arm_bones[i]
				var sh := skel.get_bone_global_pose(ids[0]).origin
				var el := skel.get_bone_global_pose(ids[1]).origin
				var wr := skel.get_bone_global_pose(ids[2]).origin
				var reach := sh.distance_to(el) + el.distance_to(wr)
				var h: Transform3D = hands[i]
				var wrist := model.transform*D*h.origin
				worst = maxf(worst, sh.distance_to(wrist) / reach)
			if worst < 0.971 or fold < -0.9:
				break
			# A proportional final adjustment avoids snapping between fixed bend angles.
			fold -= minf(0.095,(worst-0.97)*1.1)

	if posing and head_bone>=0:
		var head := skel.get_bone_global_pose(head_bone)
		head.basis = Basis.from_euler(style.gaze)*head.basis
		skel.set_bone_global_pose(head_bone,head)
	# --- legs: feet back onto the pedals
	foot_miss = 0.0
	for i in leg_bones.size():
		var f: Transform3D = style.foot(feet[i],model.transform)
		# knees always point forward (and a touch out), so a nearly straight
		# standing leg can't flip its knee from frame to frame
		var leg_side := 1.0 if i==0 else -1.0
		var knee_dir := Vector3(leg_side * (0.12 + 0.35 * trick_soft * trick_amp * (1.0 - maxf(trick_pitch, 0.0))), 0.0, -1.0)   # knees splay a little in a tuck
		knee_dir = style.knee_hint(knee_dir,leg_side)
		foot_miss = maxf(foot_miss, _two_bone(leg_bones[i], f.origin, f.basis, knee_dir, 1.0))
	# --- arms: hands onto the grips, which turn with the steering
	hand_miss = 0.0
	for i in arm_bones.size():
		var h: Transform3D = hands[i]
		var arm_side := 1.0 if i==0 else -1.0
		var elbow_dir := Vector3(arm_side * (0.8 + 0.5 * attack), 0.0, 0.6)    # elbows out and back (wider when sprinting)
		elbow_dir = style.elbow_hint(elbow_dir,arm_side)
		var shoulder := skel.get_bone_global_pose(arm_bones[i][0]).origin
		var grip := style.hand(h,model.transform*D,shoulder)
		var bend := 0.5 + 0.38*style.amount
		# Stabilize the elbow before the wrist passes beneath the shoulder.
		if style.active==style.TUCK: bend = 0.5+0.5*smoothstep(0,0.42,style.lead)
		hand_miss = maxf(hand_miss, _two_bone(arm_bones[i], grip.origin, grip.basis, elbow_dir, bend))


## Two-bone IK in skeleton space: bend a-b-c so c lands on `target`, keeping the
## middle joint toward `hint` (blended by `hint_w` with the side it already
## bends to); c takes `end_basis`.
func _two_bone(ids: Array, target: Vector3, end_basis: Basis, hint := Vector3.ZERO, hint_w := 0.0) -> float:
	var ia: int = ids[0]
	var ib: int = ids[1]
	var ic: int = ids[2]
	var ga := skel.get_bone_global_pose(ia)
	var gb := skel.get_bone_global_pose(ib)
	var gc := skel.get_bone_global_pose(ic)
	var s := ga.origin
	var m0 := gb.origin
	var e0 := gc.origin
	var l1 := s.distance_to(m0)
	var l2 := m0.distance_to(e0)
	var d := target - s
	if l1 < 1e-4 or l2 < 1e-4 or d.length() < 1e-4:
		return 0.0
	var dist := clampf(d.length(), absf(l1 - l2) + 0.002, l1 + l2 - 0.002)
	var dir := d.normalized()
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var pole := m0 - s
	pole -= dir * pole.dot(dir)
	var hp := hint - dir * hint.dot(dir)
	if pole.length() > 1e-4:
		pole = pole.normalized()
	if hint_w > 0.0 and hp.length() > 1e-3:
		pole = pole * (1.0 - hint_w) + hp.normalized() * hint_w
	if pole.length() < 1e-4:
		return 0.0
	pole = pole.normalized()
	var m1 := s + dir * (l1 * cos_a) + pole * (l1 * sqrt(1.0 - cos_a * cos_a))
	var e1 := s + dir * dist
	var r1 := _arc(m0 - s, m1 - s)
	var r2 := _arc(r1 * (e0 - m0), e1 - m1)
	if not (r1.is_finite() and r2.is_finite() and m1.is_finite()):
		return 0.0
	skel.set_bone_global_pose(ia, Transform3D((r1 * ga.basis).orthonormalized(), s))
	skel.set_bone_global_pose(ib, Transform3D((r2 * r1 * gb.basis).orthonormalized(), m1))
	skel.set_bone_global_pose(ic, Transform3D(end_basis.orthonormalized(), e1))
	return e1.distance_to(target)


static func _arc(from: Vector3, to: Vector3) -> Basis:
	var a := from.normalized()
	var b := to.normalized()
	if a.dot(b) > 0.99999:
		return Basis.IDENTITY
	return Basis(Quaternion(a, b))


func _chain(name: String, a2: Vector2, b2: Vector2) -> void:
	if not parts.has(name):
		return
	var x := 0.052
	var a := Vector3(x, a2.y, -a2.x)
	var b := Vector3(x, b2.y, -b2.x)
	var d := b - a
	var basis := Basis.looking_at(d.normalized(), Vector3.RIGHT.cross(d.normalized()).normalized())
	basis.z *= d.length()
	parts[name].transform = Transform3D(basis, a)
	if name == "ChainBot":
		var slack := clampf(absf(bike.rear.s_vel)*0.006,0,0.014)
		parts[name].position.y -= slack*(0.5+0.5*sin(bike.sim_time*52.0))


# ------------------------------------------------------------------ bails
## Ragdoll: on a crash every body part becomes a capsule on the real skeleton,
## joined where the joints are (knees and elbows only bend one way), thrown
## off with the bike's speed. It collides with the world but not the bike.
var ragdoll: PhysicalBoneSimulator3D
const RAG := [
	# bone, radius, length (along the bone), joint, mass
	["hips", 0.15, 0.22, "root", 14.0],
	["spine", 0.14, 0.18, "cone", 9.0],
	["chest", 0.16, 0.22, "cone", 13.0],
	["head", 0.15, 0.0, "cone", 6.0],
	["upperarm.R", 0.055, 0.30, "cone", 2.5],
	["forearm.R", 0.048, 0.30, "hinge", 2.0],
	["upperarm.L", 0.055, 0.30, "cone", 2.5],
	["forearm.L", 0.048, 0.30, "hinge", 2.0],
	["thigh.R", 0.085, 0.43, "cone", 8.0],
	["shin.R", 0.065, 0.47, "hinge", 4.5],
	["thigh.L", 0.085, 0.43, "cone", 8.0],
	["shin.L", 0.065, 0.47, "hinge", 4.5],
]


func _start_bail(vel: Vector3) -> void:
	if skel == null or ragdoll:
		return
	attack = 0.0
	transform.basis = Basis()
	ragdoll = PhysicalBoneSimulator3D.new()
	skel.add_child(ragdoll)
	for r in RAG:
		var pb := PhysicalBone3D.new()
		pb.name = "Rag_" + r[0]
		pb.bone_name = r[0]
		var cs := CollisionShape3D.new()
		var length: float = r[2]
		if length <= 0.0:
			var sp := SphereShape3D.new()
			sp.radius = r[1]
			cs.shape = sp
			length = 0.2                                  # head: sphere above the neck
		else:
			var cap := CapsuleShape3D.new()
			cap.radius = r[1]
			cap.height = maxf(length, 2.0 * r[1] + 0.01)
			cs.shape = cap
		pb.add_child(cs)
		# bones point along +Y: put the body halfway along, joint at the bone's head
		pb.body_offset = Transform3D(Basis(), Vector3(0.0, length * 0.5, 0.0))
		pb.joint_offset = Transform3D(Basis(), Vector3(0.0, -length * 0.5, 0.0))
		pb.mass = r[4]
		pb.friction = 0.8
		pb.bounce = 0.05
		pb.linear_damp = 0.05
		pb.angular_damp = 1.5
		pb.collision_layer = 2
		pb.collision_mask = 1
		match r[3]:
			"root":
				pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
			"hinge":
				pb.joint_type = PhysicalBone3D.JOINT_TYPE_HINGE
				pb.set("joint_constraints/angular_limit_enabled", true)
				pb.set("joint_constraints/angular_limit_upper", 0.0)
				pb.set("joint_constraints/angular_limit_lower", -140.0)
			_:
				pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
				pb.set("joint_constraints/swing_span", 50.0)
				pb.set("joint_constraints/twist_span", 35.0)
		ragdoll.add_child(pb)
		pb.add_collision_exception_with(bike)
	ragdoll.physical_bones_start_simulation()
	# thrown off at the bike's speed (and a little up and forward)
	await get_tree().physics_frame
	if ragdoll == null:
		return
	for pb in ragdoll.get_children():
		if pb is PhysicalBone3D:
			pb.linear_velocity = vel * 0.95 + Vector3.UP * 0.8


func _end_bail() -> void:
	if ragdoll:
		ragdoll.physical_bones_stop_simulation()
		ragdoll.queue_free()
		ragdoll = null
	if skel:
		skel.reset_bone_poses()
	hip_off = Vector3.ZERO
	outfit.reset()
	hip_vel = Vector3.ZERO
	trick = 0.0


## World point for the camera while the rider is ragdolling.
func ragdoll_focus() -> Variant:
	if ragdoll == null:
		return null
	var hips := ragdoll.get_node_or_null("Rag_hips") as Node3D
	return hips.global_position if hips else null
