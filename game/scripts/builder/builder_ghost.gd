class_name BuilderGhost
extends Node3D
## The ghost rider: a real Bike (same code, same physics step) ridden by an
## autopilot from a spawn marker — pedal flat out, follow the trail, pop
## every lip — with its front and rear tyre paths drawn over the map.
##
## Speed-up without lying: physics ticks go to 720/s with time_scale 6, so
## each step is still exactly 1/120 s; if the computer can't keep up, the
## replay slows down (Godot caps steps per frame) instead of changing.
##
## Lives in the builder's plot space: from, path, lips and landings are
## given in this node's parent space; the bike itself works in global space.

const SPEED := 6.0
const RESTART_DELAY := 0.3
const MAX_TIME := 60.0
const BASE_TICKS := 120
const HOP_FROM := 6.0             ## start holding the pop this far before a lip
const HOP_RELEASE := 0.35         ## let go this far before it

var running := false
var status := "idle"
var speed := SPEED                ## replay speed (1 = real time)
var traces := {"front": PackedVector3Array(), "rear": PackedVector3Array(), "air": PackedByteArray()}
var touchdowns: Array = []        ## {"pos": Vector3, "kind": "clean"|"short"|"crash", "lip_speed": float}
var lip_speeds: Array = []        ## {"pos": Vector3, "kmh": float}
var restarts := 0
var source: Callable              ## optional: func() -> {"from", "path", "lips", "landings"} read at each restart

var bike: Bike
var _args := {}
var _restart_in := -1.0
var _t := 0.0
var _air_t := 0.0
var _takeoff := {}                ## lip info for the current flight
var _watch_crash := -1.0
var _still_t := 0.0
var _path_g := PackedVector3Array()
var _lips_g: Array = []
var _lands_g: Array = []
var _draw_t := 0.0
var _saved := {}
var _im: ImmediateMesh
var _marks: Node3D


func _ready() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "Traces"
	_im = ImmediateMesh.new()
	mi.mesh = _im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = false
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_marks = Node3D.new()
	_marks.name = "Marks"
	add_child(_marks)


## Ride from `from` (plot space; null = no marker placed). `path` may be {}.
## `v0`: starting speed (m/s) along the heading; `pedal`: 0 to coast.
## `hop_from`: how far before a lip it starts loading the pop (6 m: a full pop,
## ~1.5 m: a light one).
func start(from: Variant, path: Dictionary, lips: Array, landings: Array, v0 := 0.0, pedal := 1.0, hop_from := HOP_FROM) -> void:
	stop()
	_clear()
	_args = {"from": from, "path": path, "lips": lips, "landings": landings, "v0": v0, "pedal": pedal}
	if from == null:
		status = "no marker"
		return
	var pxf := _parent_xform()
	var xf: Transform3D = pxf * (from as Transform3D)
	_path_g = PackedVector3Array()
	for q in BuilderPaths.sample(path):
		_path_g.append(pxf * q)
	_lips_g = lips.map(func(l): return {"pos": pxf * Vector3(l["pos"]), "dir": (pxf.basis * Vector3(l["dir"])).normalized()})
	_lands_g = landings.map(func(l): return {"knuckle": pxf * Vector3(l["knuckle"]), "dir": (pxf.basis * Vector3(l["dir"])).normalized(), "end": float(l["end"])})
	bike = Main.make_bike(xf)
	bike.name = "GhostBike"
	bike.collision_layer = 8
	bike.collision_mask = 1
	bike.autopilot = make_autopilot(_path_g, _lips_g, xf, pedal, hop_from)
	if v0 > 0.0:
		var hd := -xf.basis.z
		bike.linear_velocity = Vector3(hd.x, 0, hd.z).normalized() * v0
	add_child(bike)
	bike.global_transform = xf
	var vis := bike.get_node_or_null("Visual")
	if vis:
		vis.visible = false
	_t = 0.0
	_air_t = 0.0
	_takeoff = {}
	_watch_crash = -1.0
	_still_t = 0.0
	running = true
	status = "riding"
	_set_speed(speed)


func stop() -> void:
	if bike:
		bike.queue_free()
		bike = null
	if running:
		running = false
		if status == "riding":
			status = "stopped"
	_set_speed(1.0)


## Restart from the marker after things stop changing for 0.3 s.
func request_restart() -> void:
	_restart_in = RESTART_DELAY


func _set_speed(s: float) -> void:
	if s > 1.0:
		if _saved.is_empty():
			_saved = {"ts": Engine.time_scale, "ticks": Engine.physics_ticks_per_second, "steps": Engine.max_physics_steps_per_frame}
		Engine.physics_ticks_per_second = int(BASE_TICKS * s)
		Engine.time_scale = s
		Engine.max_physics_steps_per_frame = int(8 * s)
	elif not _saved.is_empty():
		Engine.time_scale = _saved["ts"]
		Engine.physics_ticks_per_second = _saved["ticks"]
		Engine.max_physics_steps_per_frame = _saved["steps"]
		_saved = {}


func _exit_tree() -> void:
	_set_speed(1.0)


func _parent_xform() -> Transform3D:
	var p := get_parent() as Node3D
	return p.global_transform if p else Transform3D()


func _clear() -> void:
	traces = {"front": PackedVector3Array(), "rear": PackedVector3Array(), "air": PackedByteArray()}
	touchdowns = []
	lip_speeds = []
	for c in _marks.get_children():
		c.queue_free()
	_im.clear_surfaces()


# ------------------------------------------------------------------ autopilot
## The ghost's rider, as a Bike autopilot. Global-space path and lips.
## Also used by tests to ride a normal bike the same way.
static func make_autopilot(path_g: PackedVector3Array, lips_g: Array, from_g: Transform3D, pedal := 1.0, hop_from := HOP_FROM) -> Callable:
	var state := {"i": 0}
	var head := -from_g.basis.z
	head.y = 0.0
	head = head.normalized()
	var origin := from_g.origin
	return func(b: Bike, _t: float) -> Dictionary:
		var p := b.global_position
		var v := b.linear_velocity
		var hv := Vector3(v.x, 0, v.z)
		var spd := hv.length()
		var ahead := 4.0 + 0.5 * spd
		var target: Vector3
		if path_g.size() >= 2:
			var i: int = state["i"]
			var best := i
			var bd := INF
			for k in range(maxi(i - 4, 0), mini(i + 80, path_g.size())):
				var d := Vector2(path_g[k].x - p.x, path_g[k].z - p.z).length_squared()
				if d < bd:
					bd = d
					best = k
			state["i"] = best
			target = path_g[mini(best + int(ahead / 0.5), path_g.size() - 1)]
			if best >= path_g.size() - 2:
				target = p + (path_g[-1] - path_g[-2]).normalized() * ahead
		else:
			var along := (p - origin).dot(head)
			target = origin + head * (along + ahead)
		var fwd := -b.global_transform.basis.z
		fwd.y = 0.0
		var to := target - p
		to.y = 0.0
		var err := 0.0
		if fwd.length() > 0.1 and to.length() > 0.1:
			err = fwd.normalized().signed_angle_to(to.normalized(), Vector3.UP)
		var c := {"pedal": pedal, "steer": clampf(err * 2.5, -1.0, 1.0)}
		var d := next_lip_distance(p, hv, lips_g)
		c["hop"] = d > HOP_RELEASE and d < hop_from
		return c


## Distance along the direction of travel to the next lip ahead (INF if none).
static func next_lip_distance(p: Vector3, hv: Vector3, lips_g: Array) -> float:
	if hv.length() < 0.5:
		return INF
	var vh := hv.normalized()
	var best := INF
	for l in lips_g:
		var r: Vector3 = l["pos"] - p
		r.y = 0.0
		var along := r.dot(vh)
		if along < -0.5 or along > 40.0:
			continue
		if (r - vh * along).length() > 3.0:
			continue
		best = minf(best, along)
	return best


# ------------------------------------------------------------------ recording
func _physics_process(dt: float) -> void:
	if not running or bike == null:
		return
	_t += dt
	var pxi := _parent_xform().affine_inverse()
	var air := not (bike.rear.contact or bike.front.contact)
	for k in ["rear", "front"]:
		var w: Bike.Wheel = bike.rear if k == "rear" else bike.front
		var pt := w.point if w.contact else w.axle - bike.global_transform.basis.y * bike.wheel_r
		traces[k].append(pxi * pt)
	traces["air"].append(1 if air else 0)
	if air:
		if _air_t == 0.0:
			_takeoff = _lip_at(bike.global_position)
			if not _takeoff.is_empty():
				var kmh := bike.linear_velocity.length() * 3.6
				_takeoff["kmh"] = kmh
				lip_speeds.append({"pos": pxi * Vector3(_takeoff["pos"]), "kmh": kmh})
				_mark_label(pxi * Vector3(_takeoff["pos"]), "%d km/h" % roundi(kmh))
		_air_t += dt
	else:
		if _air_t > 0.0 and (not _takeoff.is_empty() or _air_t > 0.3):
			var w: Bike.Wheel = bike.rear if bike.rear.contact else bike.front
			_touchdown(w.point)
		_air_t = 0.0
		_takeoff = {}
	if _watch_crash >= 0.0:
		_watch_crash -= dt
		if bike.bailed and not touchdowns.is_empty():
			touchdowns[-1]["kind"] = "crash"
			_recolor_last()
	if bike.bailed:
		if _watch_crash < 0.0 and (touchdowns.is_empty() or touchdowns[-1]["kind"] != "crash"):
			touchdowns.append({"pos": pxi * bike.global_position, "kind": "crash", "lip_speed": 0.0})
			_mark_disc(touchdowns[-1])
		_finish("crashed")
		return
	_still_t = _still_t + dt if bike.linear_velocity.length() < 0.3 else 0.0
	if _t > MAX_TIME or _still_t > 2.0:
		_finish("finished")
	elif _path_g.size() >= 2 and Vector2(bike.global_position.x - _path_g[-1].x, bike.global_position.z - _path_g[-1].z).length() < 1.5:
		_finish("finished")


## The lip this flight left from: just behind or a little ahead of the
## bike along its travel (a pop or a kink can lift it off before the lip).
func _lip_at(p: Vector3) -> Dictionary:
	var hv := Vector3(bike.linear_velocity.x, 0, bike.linear_velocity.z)
	if hv.length() < 0.5:
		return {}
	var vh := hv.normalized()
	var best := {}
	var bd := INF
	for l in _lips_g:
		var r: Vector3 = l["pos"] - p
		r.y = 0.0
		var along := r.dot(vh)
		if along < -2.0 or along > 2.5 or (r - vh * along).length() > 2.0:
			continue
		if absf(along) < bd:
			bd = absf(along)
			best = l.duplicate()
	return best


func _touchdown(pt: Vector3) -> void:
	var kind := "short"
	for l in _lands_g:
		var dir: Vector3 = l["dir"]
		var fl := Vector3(dir.x, 0, dir.z).normalized()
		var r: Vector3 = pt - l["knuckle"]
		r.y = 0.0
		var past := r.dot(fl)
		if past < -4.0 or past > float(l["end"]) + 3.0 or (r - fl * past).length() > 3.5:
			continue
		kind = "clean" if past >= 1.0 and past <= float(l["end"]) else "short"
		break
	var td := {"pos": _parent_xform().affine_inverse() * pt, "kind": kind, "lip_speed": float(_takeoff.get("kmh", 0.0))}
	touchdowns.append(td)
	_mark_disc(td)
	_watch_crash = 0.6


func _finish(why: String) -> void:
	status = why
	running = false
	_redraw()
	if bike:
		bike.autopilot = func(_b, _t): return {"brake": 1.0}
		bike.freeze = true
	_set_speed(1.0)


func _process(delta: float) -> void:
	if _restart_in >= 0.0:
		_restart_in -= delta / maxf(Engine.time_scale, 1e-3)
		if _restart_in < 0.0:
			restarts += 1
			var a := _args
			if source.is_valid():
				a = source.call()
			if not a.is_empty():
				start(a.get("from"), a.get("path", {}), a.get("lips", []), a.get("landings", []), float(a.get("v0", 0.0)), float(a.get("pedal", 1.0)))
	if running:
		_draw_t -= delta / maxf(Engine.time_scale, 1e-3)
		if _draw_t <= 0.0:
			_draw_t = 0.1
			_redraw()


# ------------------------------------------------------------------ drawing
const REAR_COL := Color(1, 1, 1, 1)
const FRONT_COL := Color(0.55, 0.8, 1.0, 1)
const AIR_REAR := Color(1.0, 0.95, 0.35)
const AIR_FRONT := Color(0.3, 1.0, 1.0)


func _redraw() -> void:
	_im.clear_surfaces()
	var n: int = traces["rear"].size()
	if n < 2:
		return
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var lift := Vector3(0, 0.04, 0)
	for k in ["rear", "front"]:
		var pts: PackedVector3Array = traces[k]
		var i := 2
		while i < n:
			var a := pts[i - 2]
			var b := pts[i]
			var air: bool = traces["air"][i] == 1
			var col: Color = (AIR_REAR if k == "rear" else AIR_FRONT) if air else (REAR_COL if k == "rear" else FRONT_COL) * Color(1, 1, 1, 0.8)
			_im.surface_set_color(col)
			_im.surface_add_vertex(a + lift)
			_im.surface_set_color(col)
			_im.surface_add_vertex(b + lift)
			if air:   # a second line just above reads as a thicker, brighter trace
				_im.surface_set_color(col)
				_im.surface_add_vertex(a + lift * 2.5)
				_im.surface_set_color(col)
				_im.surface_add_vertex(b + lift * 2.5)
			i += 2
	_im.surface_end()


func _mark_disc(td: Dictionary) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.35
	cm.bottom_radius = 0.35
	cm.height = 0.04
	mi.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = _kind_color(td["kind"])
	mi.material_override = mat
	mi.position = Vector3(td["pos"]) + Vector3(0, 0.05, 0)
	mi.set_meta("td", td)
	_marks.add_child(mi)


func _recolor_last() -> void:
	for i in range(_marks.get_child_count() - 1, -1, -1):
		var c := _marks.get_child(i)
		if c.has_meta("td"):
			((c as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = _kind_color("crash")
			return


static func _kind_color(kind: String) -> Color:
	match kind:
		"clean":
			return Color(0.2, 0.9, 0.3)
		"short":
			return Color(1.0, 0.7, 0.1)
	return Color(0.95, 0.15, 0.15)


func _mark_label(pos: Vector3, text: String) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 48
	l.pixel_size = 0.006
	l.outline_size = 8
	l.position = pos + Vector3(0, 1.2, 0)
	l.no_depth_test = true
	_marks.add_child(l)
