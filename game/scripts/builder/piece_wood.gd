class_name PieceWood
extends RefCounted
## Timber, start/finish and scenery pieces. Riding surfaces are planks, each
## one a collision box laid exactly where the board is drawn; frames and
## posts are looks only.

const PLANK := 0.05                 ## board thickness
const KIT := "res://assets/maps/alpine_kit.glb"

static var _wood_mat: StandardMaterial3D
static var _beam_mat: StandardMaterial3D
static var _kit := {}


static func wood_mat() -> StandardMaterial3D:
	if _wood_mat == null:
		_wood_mat = StandardMaterial3D.new()
		_wood_mat.albedo_color = Color(0.62, 0.45, 0.28)
		_wood_mat.roughness = 0.85
		_wood_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_beam_mat = StandardMaterial3D.new()
		_beam_mat.albedo_color = Color(0.40, 0.29, 0.18)
		_beam_mat.roughness = 0.9
	return _wood_mat


static func beam_mat() -> StandardMaterial3D:
	wood_mat()
	return _beam_mat


static func kit_mesh(name: String) -> Mesh:
	if _kit.is_empty():
		var k: Node = load(KIT).instantiate()
		for n in k.find_children("*", "MeshInstance3D", true, false):
			_kit[String(n.name)] = (n as MeshInstance3D).mesh
		k.free()
	return _kit.get(name)


## Pieces that stand upright (not pitched to the slope).
static func upright(type: String) -> bool:
	return PieceCatalog.TYPES.get(type, {}).get("group", "") in ["start", "scenery"] or type == "seesaw"


## Build into `node` (already placed). Returns {"lips": [], "landings": []} in node-local space.
## `ground`: func(local z) -> ground height relative to the piece's base
## along its heading (upright pieces on a slope: posts and roll-ins reach it).
static func build(node: Node3D, piece: Dictionary, ground: Callable = Callable()) -> Dictionary:
	var P := func(n: String) -> float: return PieceCatalog.param(piece, n)
	var w := _Wood.new()
	if ground.is_valid():
		w.ground = ground
	var lips: Array = []
	var landings: Array = []
	var type := String(piece.get("type", ""))
	match type:
		"kicker":
			var h: float = P.call("height")
			var p := PieceProfiles.takeoff(h, P.call("angle"))
			p.remove_at(p.size() - 1)
			w.boards(_line(p), P.call("width"))
			w.frame_under(_line(p), P.call("width"))
			lips.append({"pos": Vector3(0, h, p[-1].x), "dir": Vector3(0, sin(deg_to_rad(P.call("angle"))), cos(deg_to_rad(P.call("angle")))), "kind": "jump"})
		"drop_deck":
			var h: float = P.call("height")
			var prof := drop_ramp(h)
			var ru: float = prof[-1].x
			var L: float = P.call("length")
			prof.append(Vector2(ru + L, h))
			var line := _line(prof, 0.3)
			w.boards(line, P.call("width"))
			w.frame_under(line, P.call("width"))
			lips.append({"pos": Vector3(0, h, ru + L), "dir": Vector3(0, 0, 1), "kind": "drop"})
			node.set_meta("surface_mid", Vector3(0, h, ru + L * 0.5))
		"wood_landing":
			var h: float = P.call("height")
			var th := deg_to_rad(P.call("angle"))
			var back := 0.3
			var p := PackedVector2Array([Vector2(0, h), Vector2(0.4, h)])
			var rk := 1.0
			for i in range(1, 7):
				var a := th * i / 6.0
				p.append(Vector2(0.4 + rk * sin(a), h - rk * (1.0 - cos(a))))
			var rt := 3.0
			var yt := rt * (1.0 - cos(th))
			var y1 := p[-1].y
			var ls := maxf((y1 - yt) / tan(th), 0.1)
			p.append(Vector2(p[-1].x + ls, y1 - tan(th) * ls))
			var ua := p[-1].x
			var ya := p[-1].y
			for i in range(1, 9):
				var a := th * (1.0 - i / 8.0)
				p.append(Vector2(ua + rt * (sin(th) - sin(a)), maxf(ya - rt * (cos(a) - cos(th)), 0.0)))
			p = PieceProfiles.shift(p, back)
			w.boards(_line(p), P.call("width"))
			w.frame_under(_line(p), P.call("width"))
			landings.append({"knuckle": Vector3(0, h, back), "dir": Vector3(0, 0, 1), "end": p[-1].x - back})
		"skinny", "ladder_bridge":
			var h: float = P.call("height")
			var L: float = P.call("length")
			var ru := maxf(h / tan(deg_to_rad(22.0)), 0.6)
			var line := _line(PackedVector2Array([Vector2(0, 0), Vector2(ru, h), Vector2(ru + L, h), Vector2(2.0 * ru + L, 0)]), 0.3)
			if type == "skinny":
				w.boards(line, P.call("width"), 0.0, true)
			else:
				w.boards(line, P.call("width"), 0.04)
				w.rails(line, P.call("width"))
			w.frame_under(line, P.call("width"))
			node.set_meta("surface_mid", Vector3(0, h, ru + L * 0.5))
		"a_frame":
			var h: float = P.call("height")
			var L: float = P.call("length")
			var top := 1.0
			var ru := maxf((L - top) * 0.5, 0.5)
			var line := _line(PackedVector2Array([Vector2(0, 0), Vector2(ru, h), Vector2(ru + top, h), Vector2(2.0 * ru + top, 0)]), 0.3)
			w.boards(line, P.call("width"))
			w.frame_under(line, P.call("width"))
			node.set_meta("surface_mid", Vector3(0, h, ru + top * 0.5))
		"wallride":
			var a := deg_to_rad(P.call("angle"))
			var H: float = P.call("height")
			var L: float = P.call("length")
			var slant := H / sin(a)
			var across := Vector3(cos(a), sin(a), 0)
			var n := 1 + int(slant / 0.3)
			for i in n:
				var s0 := slant * i / n
				var s1 := slant * (i + 1) / n
				var c := across * (s0 + s1) * 0.5
				var up := Vector3(-sin(a), cos(a), 0)
				w.board(Transform3D(Basis(across, up, Vector3(0, 0, 1)), Vector3(0, 0, L * 0.5) + c - up * PLANK * 0.5), Vector3(s1 - s0 + 0.01, PLANK, L))
			for z in [0.2, L * 0.5, L - 0.2]:
				var t := across * slant
				w.post(Vector3(t.x + 0.1, t.y, z), 0.0)
			node.set_meta("surface_mid", Vector3(across.x * slant * 0.5, across.y * slant * 0.5, L * 0.5))
		"wood_berm":
			var R: float = P.call("radius")
			var secs := PieceFactory.berm_sections(R, P.call("turn"), P.call("bank"), P.call("height"), P.call("width"), true)
			w.solid(PieceFactory.sweep(secs, false))
			_berm_frame(w, secs)
			var m := ShaderMaterial.new()
			m.shader = load("res://scripts/builder/wood_planks.gdshader")
			m.set_shader_parameter("centre", Vector3(R * (1.0 if P.call("turn") >= 0.0 else -1.0), 0, 0))
			m.set_shader_parameter("radius", R)
			w.solid_mat = m
		"seesaw":
			_seesaw(node, w, P.call("length"), P.call("width"), P.call("height"))
		"tower":
			var h: float = P.call("height")
			var d := 3.0
			var W: float = P.call("width")
			w.boards(_line(PackedVector2Array([Vector2(-d, h), Vector2(0, h)]), 0.3), W)
			# the roll-in comes down to the ground where it lands, even on a hill
			var drop := 0.0
			var ro := _rollin(h)
			for it in 3:
				drop = maxf(-float(w.ground.call(ro[-1].x)), 0.0)
				ro = PieceProfiles.shift(_rollin(h + drop), 0.0, -drop)
			w.boards(_line(ro, 0.25), W)
			w.frame_under(_line(ro, 0.25), W)
			for x in [-W * 0.5, W * 0.5]:
				for z in [-d, -d * 0.5, 0.0]:
					w.post(Vector3(x, h - PLANK, z), float(w.ground.call(z)) - 0.3)
				w.rail(Vector3(x, h, -d), Vector3(x, h, 0.0))
			w.rail(Vector3(-W * 0.5, h, -d), Vector3(W * 0.5, h, -d))
			node.set_meta("spawn_hint", Vector3(0, h, -d * 0.5))
			node.set_meta("exit", Vector3(0, ro[-1].y, ro[-1].x))
		"start_hut":
			w.kit("StartHut", Transform3D.IDENTITY)
			w.box_col(Transform3D(Basis(), Vector3(0, 1.3, -1.4)), Vector3(6.2, 2.6, 2.6))
		"finish_arch":
			w.kit("FinishArch", Transform3D.IDENTITY)
			for x in [-4.9, 4.9]:
				w.box_col(Transform3D(Basis(), Vector3(x, 2.2, 0)), Vector3(0.5, 4.4, 0.5))
		"gate":
			var gw: float = P.call("width")
			w.kit("FlagMarker", Transform3D(Basis(), Vector3(-gw * 0.5, 0, 0)))
			w.kit("FlagMarker", Transform3D(Basis(), Vector3(gw * 0.5, 0, 0)))
		"tree", "rock", "log", "bush", "sign", "flag":
			var names: Dictionary = {"tree": ["TreeSpruce", "TreePine", "TreeYoung", "TreeSnag"], "rock": ["Boulder0", "Boulder1", "Boulder2", "Boulder3", "Boulder4"],
				"log": ["Deadfall"], "bush": ["Juniper0", "Juniper1", "TreeKrummholz"], "sign": ["SignPost"], "flag": ["FlagMarker"]}
			var list: Array = names[type]
			var nm: String = list[clampi(int(P.call("variant")), 0, list.size() - 1)]
			var sc: float = P.call("scale")
			var xf := Transform3D(Basis().scaled(Vector3.ONE * sc), Vector3.ZERO)
			w.kit(nm, xf)
			if type == "tree":
				w.cylinder_col(Vector3(0, 1.5 * sc, 0), 0.25 * sc, 3.0 * sc)
			elif type in ["rock", "log"]:
				var mesh := kit_mesh(nm)
				if mesh:
					w.convex_col(mesh, xf)
		"fence":
			var L: float = P.call("length")
			var n := maxi(1, int(L / 2.0))
			for i in n + 1:
				var z := L * i / n
				w.post(Vector3(0, 1.1, z), -0.3, 0.1)
				w.box_col(Transform3D(Basis(), Vector3(0, 0.55, z)), Vector3(0.12, 1.4, 0.12))
			for y in [0.5, 0.95]:
				w.rail(Vector3(0, y, 0), Vector3(0, y, L))
	w.finish(node)
	return {"lips": lips, "landings": landings}


## Timber frame under a wooden berm's deck: posts from the deck down to the
## ground every ~2 m round the turn, a cap rail along the lip, and stringers.
static func _berm_frame(w: _Wood, secs: Array) -> void:
	var P := func(s: Dictionary, j: int) -> Vector3:
		var q: Vector2 = s["pts"][j]
		return s["c"] + s["r"] * q.x + Vector3.UP * q.y
	var acc := 0.0
	var last: Vector3 = P.call(secs[0], 0)
	for i in secs.size():
		var s: Dictionary = secs[i]
		var m: int = s["pts"].size()
		var here: Vector3 = P.call(s, 0)
		acc += here.distance_to(last)
		last = here
		if i > 0:
			var prev: Dictionary = secs[i - 1]
			w.beam(P.call(prev, m - 1) + Vector3(0, -0.06, 0), P.call(s, m - 1) + Vector3(0, -0.06, 0), Vector2(0.09, 0.12))
			w.beam(P.call(prev, m / 2) - Vector3(0, PLANK + 0.08, 0), P.call(s, m / 2) - Vector3(0, PLANK + 0.08, 0), Vector2(0.07, 0.14))
		if acc >= 2.0 or i == 0 or i == secs.size() - 1:
			acc = 0.0
			for j in [m / 2, m - 1]:
				var top: Vector3 = P.call(s, j)
				if top.y > 0.25:
					w.post(top - Vector3(0, PLANK, 0) - s["r"] * 0.05, -0.3, 0.1)


## A drop deck's run-up to height h: a curve into the climb (radius
## ~8 m), a straight at up to 20°, and a long rounded crest (radius ~25 m)
## onto the deck, so even at 50 km/h the wheels stay on the boards over the
## top instead of being thrown before the edge.
const DROP_RAMP_ANGLE := 20.0
const DROP_RAMP_BOTTOM_R := 8.0
const DROP_RAMP_TOP_R := 25.0


static func drop_ramp(h: float) -> PackedVector2Array:
	var th := deg_to_rad(DROP_RAMP_ANGLE)
	# height the two curves give on their own at full angle; shrink the angle if that's already too much
	var rise := DROP_RAMP_BOTTOM_R * (1.0 - cos(th)) + DROP_RAMP_TOP_R * (1.0 - cos(th))
	if rise > h:
		th = acos(1.0 - h / (DROP_RAMP_BOTTOM_R + DROP_RAMP_TOP_R))
		rise = h
	var straight := (h - rise) / sin(th)
	var out := PackedVector2Array([Vector2.ZERO])
	for i in range(1, 9):               # into the climb
		var a := th * i / 8.0
		out.append(Vector2(DROP_RAMP_BOTTOM_R * sin(a), DROP_RAMP_BOTTOM_R * (1.0 - cos(a))))
	var p := out[-1] + Vector2(cos(th), sin(th)) * straight
	out.append(p)
	for i in range(1, 17):              # over the crest
		var a := th * (1.0 - i / 16.0)
		out.append(p + Vector2(DROP_RAMP_TOP_R * (sin(th) - sin(a)), DROP_RAMP_TOP_R * (cos(a) - cos(th))))
	out[-1].y = h
	return out


static func drop_ramp_length(h: float) -> float:
	return drop_ramp(h)[-1].x


## Profile (u, y) -> local points along +z, resampled every `step` m.
static func _line(p: PackedVector2Array, step := 0.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in p.size():
		if i > 0 and step > 0.0:
			var a := p[i - 1]
			var b := p[i]
			var n := maxi(1, int(ceil(a.distance_to(b) / step)))
			for k in range(1, n):
				var q := a.lerp(b, float(k) / n)
				out.append(Vector3(0, q.y, q.x))
		out.append(Vector3(0, p[i].y, p[i].x))
	return out


## Roll-in from a deck at height h (u = 0 at the deck edge) to the ground.
static func _rollin(h: float) -> PackedVector2Array:
	var th := deg_to_rad(35.0)
	var ro := 1.4
	var tr := 7.5
	var drop := ro * (1.0 - cos(th)) + tr * (1.0 - cos(th))
	if drop > h * 0.9:
		var k := h * 0.9 / drop
		ro *= k
		tr *= k
	var p := PackedVector2Array([Vector2(0, h)])
	for i in range(1, 7):
		var a := th * i / 6.0
		p.append(Vector2(ro * sin(a), h - ro * (1.0 - cos(a))))
	var straight := h - ro * (1.0 - cos(th)) - tr * (1.0 - cos(th))
	var ls := straight / tan(th)
	p.append(Vector2(p[-1].x + ls, p[-1].y - straight))
	var ua := p[-1].x
	var ya := p[-1].y
	for i in range(1, 11):
		var a := th * (1.0 - i / 10.0)
		p.append(Vector2(ua + tr * (sin(th) - sin(a)), maxf(ya - tr * (cos(a) - cos(th)), 0.0)))
	return p


static func _seesaw(node: Node3D, w: _Wood, L: float, W: float, h: float) -> void:
	var lim := deg_to_rad(15.0)
	# the pivot block (static)
	w.post(Vector3(0, h - 0.1, 0), 0.0, 0.3)
	w.box_col(Transform3D(Basis(), Vector3(0, (h - 0.1) * 0.5, 0)), Vector3(0.3, h - 0.1, 0.3))
	var body := RigidBody3D.new()
	body.name = "Plank"
	body.mass = 25.0
	body.position = Vector3(0, h, 0)
	# built level (the hinge limits are measured from here); its weight
	# sits a little towards the entry end so it rests entry-end down
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0, 0, -0.4)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(W, 0.08, L)
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	mi.material_override = wood_mat()
	body.add_child(mi)
	node.add_child(body)
	var j := HingeJoint3D.new()
	j.name = "Hinge"
	j.position = Vector3(0, h, 0)
	j.basis = Basis(Vector3.UP, PI * 0.5)      # hinge axis (local z) across the plank
	j.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	j.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, -lim)
	j.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, lim)
	node.add_child(j)
	j.node_a = NodePath("../Plank")
	node.set_meta("high_end", Vector3(0, h + sin(lim) * L * 0.5, L * 0.5 * cos(lim)))


## Accumulates timber geometry for one piece.
class _Wood:
	var planks := PackedVector3Array()
	var frame := PackedVector3Array()
	var solids := PackedVector3Array()
	var cols: Array = []          ## [Shape3D, Transform3D]
	var kits: Array = []          ## [Mesh, Transform3D]
	var ground: Callable = func(_z: float) -> float: return 0.0
	var solid_mat: Material

	## One board: a box whose top face is the riding surface (collides).
	func board(xf: Transform3D, size: Vector3) -> void:
		_box(planks, xf, size)
		var b := BoxShape3D.new()
		b.size = size
		cols.append([b, xf])

	## Boards laid along a centre line (local points); gap between boards.
	func boards(line: PackedVector3Array, width: float, gap := 0.0, _narrow := false) -> void:
		for i in range(1, line.size()):
			var a := line[i - 1]
			var b := line[i]
			var f := (b - a)
			var len := f.length()
			if len < 1e-4:
				continue
			f /= len
			var up := f.cross(Vector3.RIGHT).normalized() * -1.0
			if up.y < 0.0:
				up = -up
			var right := up.cross(f).normalized()
			var mid := (a + b) * 0.5 - up * PLANK * 0.5
			board(Transform3D(Basis(right, up, f), mid), Vector3(width, PLANK, maxf(len - gap, 0.02) + (0.0 if gap > 0.0 else 0.01)))

	## Stringers and posts under a planked line.
	func frame_under(line: PackedVector3Array, width: float) -> void:
		var acc := 0.0
		for i in range(1, line.size()):
			acc += line[i].distance_to(line[i - 1])
			var g: float = ground.call(line[i].z)
			if line[i].y > g + 0.15 and (acc >= 1.2 or i == line.size() - 1):
				acc = 0.0
				for x in [-width * 0.5 + 0.06, width * 0.5 - 0.06]:
					post(Vector3(x, line[i].y - PLANK, line[i].z), g - 0.3)
		for x in [-width * 0.5 + 0.06, width * 0.5 - 0.06]:
			for i in range(1, line.size()):
				var a := line[i - 1] + Vector3(x, -PLANK - 0.1, 0)
				var b := line[i] + Vector3(x, -PLANK - 0.1, 0)
				if a.y > float(ground.call(a.z)) or b.y > float(ground.call(b.z)):
					beam(a, b, Vector2(0.08, 0.16))

	func rails(line: PackedVector3Array, width: float) -> void:
		for x in [-width * 0.5, width * 0.5]:
			for i in range(1, line.size()):
				beam(line[i - 1] + Vector3(x, 0.03, 0), line[i] + Vector3(x, 0.03, 0), Vector2(0.06, 0.06))

	func post(top: Vector3, bottom_y: float, thick := 0.1) -> void:
		var h := top.y - bottom_y
		if h <= 0.01:
			return
		_box(frame, Transform3D(Basis(), Vector3(top.x, bottom_y + h * 0.5, top.z)), Vector3(thick, h, thick))

	func rail(a: Vector3, b: Vector3) -> void:
		beam(a, b, Vector2(0.07, 0.07))

	func beam(a: Vector3, b: Vector3, section: Vector2) -> void:
		var f := b - a
		var len := f.length()
		if len < 1e-4:
			return
		f /= len
		var ref := Vector3.UP if absf(f.y) < 0.95 else Vector3.RIGHT
		var right := ref.cross(f).normalized()
		var up := f.cross(right)
		_box(frame, Transform3D(Basis(right, up, f), (a + b) * 0.5), Vector3(section.x, section.y, len))

	func solid(tris: PackedVector3Array) -> void:
		solids.append_array(tris)

	func box_col(xf: Transform3D, size: Vector3) -> void:
		var b := BoxShape3D.new()
		b.size = size
		cols.append([b, xf])

	func cylinder_col(center: Vector3, r: float, h: float) -> void:
		var c := CylinderShape3D.new()
		c.radius = r
		c.height = h
		cols.append([c, Transform3D(Basis(), center)])

	func convex_col(mesh: Mesh, xf: Transform3D) -> void:
		cols.append([mesh.create_convex_shape(true, true), xf])

	func kit(name: String, xf: Transform3D) -> void:
		var m := PieceWood.kit_mesh(name)
		if m:
			kits.append([m, xf])

	func finish(node: Node3D) -> void:
		var parts := [["Planks", planks, PieceWood.wood_mat(), false], ["Frame", frame, PieceWood.beam_mat(), false],
			["Deck", solids, solid_mat if solid_mat else PieceWood.wood_mat(), true]]
		for part in parts:
			var tris: PackedVector3Array = part[1]
			if tris.is_empty():
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			for v in tris:
				st.add_vertex(v)
			if part[3]:
				st.index()             # curved deck: shared vertices, smooth shading
			st.generate_normals()
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.material_override = part[2]
			mi.name = part[0]
			node.add_child(mi)
		for k in kits:
			var mi := MeshInstance3D.new()
			mi.mesh = k[0]
			mi.transform = k[1]
			node.add_child(mi)
		if cols.is_empty() and solids.is_empty():
			return
		var body := StaticBody3D.new()
		body.name = "Body"
		for c in cols:
			var cs := CollisionShape3D.new()
			cs.shape = c[0]
			cs.transform = c[1]
			body.add_child(cs)
		if not solids.is_empty():
			var cs := CollisionShape3D.new()
			var sh := ConcavePolygonShape3D.new()
			sh.backface_collision = true
			sh.set_faces(solids)
			cs.shape = sh
			body.add_child(cs)
		node.add_child(body)
		node.move_child(body, 0)

	static func _box(out: PackedVector3Array, xf: Transform3D, size: Vector3) -> void:
		var h := size * 0.5
		var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
			Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
		var faces := [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]
		var centre := xf.origin
		for f in faces:
			var q := [xf * c[f[0]], xf * c[f[1]], xf * c[f[2]], xf * c[f[3]]]
			for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				var a: Vector3 = tri[0]
				var b: Vector3 = tri[1]
				var d: Vector3 = tri[2]
				var mid := (a + b + d) / 3.0
				# Godot front faces wind clockwise: (d - a) x (b - a) points out
				if (d - a).cross(b - a).dot(mid - centre) < 0.0:
					out.append_array([a, d, b])
				else:
					out.append_array([a, b, d])
