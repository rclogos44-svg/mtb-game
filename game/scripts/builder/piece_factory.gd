class_name PieceFactory
extends RefCounted
## Builds a placed piece (from its type and parameters) into a node: a mesh
## and exact collision from the same triangles. Pieces sit on the ground and
## follow its slope. Jump pieces record their lips and landings (in the
## builder's plot space) so the ghost knows where to pop and how to judge
## touchdowns.

const SKIRT := 0.6                  ## how far piece sides reach below the ground
const SIDE := 1.0                   ## side slopes 1:1

static var _dirt_mat: ShaderMaterial


static func dirt_material() -> ShaderMaterial:
	if _dirt_mat == null:
		_dirt_mat = ShaderMaterial.new()
		_dirt_mat.shader = load("res://scripts/builder/piece_dirt.gdshader")
	return _dirt_mat


## `height` (optional): func(x, z) -> ground height; defaults to the map's sculpted heights.
static func build(piece: Dictionary, map: BuilderMap, height: Callable = Callable()) -> Node3D:
	if not height.is_valid():
		height = map.height_at
	var node := Node3D.new()
	node.name = "Piece%d" % int(piece.get("id", 0))
	node.set_meta("piece_id", int(piece.get("id", 0)))
	var type := String(piece.get("type", ""))
	node.transform = placement(piece, height, PieceWood.upright(type))
	var lips: Array = []
	var landings: Array = []
	var tris := PackedVector3Array()
	var P := func(n: String) -> float: return PieceCatalog.param(piece, n)
	match type:
		"takeoff":
			var p := PieceProfiles.takeoff(P.call("height"), P.call("angle"))
			tris = extrude(p, P.call("width"))
			lips.append(_lip(Vector3(0, P.call("height"), p[-2].x), P.call("angle")))
		"landing":
			var hk: float = P.call("height")
			var off := PieceProfiles.landing_back(hk, P.call("deck"))
			var p := PieceProfiles.shift(PieceProfiles.landing(hk, P.call("angle"), P.call("deck"), P.call("straight") > 0.5), off)
			tris = extrude(p, P.call("width"))
			landings.append({"knuckle": Vector3(0, hk, off), "dir": Vector3(0, 0, 1), "end": p[-1].x - off})
		"double":
			var tk := PieceProfiles.takeoff(P.call("height"), P.call("angle"))
			var lu: float = tk[-2].x + P.call("gap")
			var ld := PieceProfiles.shift(PieceProfiles.landing(P.call("land_height"), P.call("land_angle"), P.call("deck"), P.call("straight") > 0.5), lu)
			tris = extrude(PieceProfiles.combine([tk, ld]), P.call("width"))
			lips.append(_lip(Vector3(0, P.call("height"), tk[-2].x), P.call("angle")))
			landings.append({"knuckle": Vector3(0, P.call("land_height"), lu), "dir": Vector3(0, 0, 1), "end": ld[-1].x - lu})
		"table":
			var h: float = P.call("height")
			var tk := PieceProfiles.takeoff(h, P.call("angle"))
			var l: float = tk[-2].x
			var lu: float = l + P.call("gap")
			tk.remove_at(tk.size() - 1)
			var ld := PieceProfiles.shift(PieceProfiles.landing(h, P.call("land_angle")), lu)
			tris = extrude(PieceProfiles.combine([tk, PackedVector2Array([Vector2(l, h), Vector2(lu, h)]), ld]), P.call("width"))
			lips.append(_lip(Vector3(0, h, l), P.call("angle")))
			landings.append({"knuckle": Vector3(0, h, lu), "dir": Vector3(0, 0, 1), "end": ld[-1].x - lu})
		"stepup":
			var tk := PieceProfiles.takeoff(P.call("height"), P.call("angle"))
			var lu: float = tk[-2].x + P.call("gap")
			var hk: float = P.call("land_height")
			var dk: float = P.call("deck")
			var deck := PackedVector2Array([Vector2(lu - hk / tan(PieceProfiles.BACK), 0.0), Vector2(lu, hk),
				Vector2(lu + dk, hk), Vector2(lu + dk + hk / tan(deg_to_rad(30.0)), 0.0)])
			tris = extrude(PieceProfiles.combine([tk, deck]), P.call("width"))
			lips.append(_lip(Vector3(0, P.call("height"), tk[-2].x), P.call("angle")))
			landings.append({"knuckle": Vector3(0, hk, lu), "dir": Vector3(0, 0, 1), "end": dk})
		"stepdown":
			var h: float = P.call("height")
			var ru := h / tan(deg_to_rad(20.0))
			var kick := PieceProfiles.shift(PieceProfiles.takeoff(0.35, P.call("angle")), ru + 3.0, h)
			kick.remove_at(kick.size() - 1)
			var lip_u: float = kick[-1].x
			var top := h + 0.35
			var deck := PackedVector2Array([Vector2(0, 0), Vector2(ru, h)])
			deck.append_array(kick)
			deck.append(Vector2(lip_u + top / tan(PieceProfiles.BACK), 0.0))
			var lu: float = lip_u + P.call("gap")
			var ld := PieceProfiles.shift(PieceProfiles.landing(P.call("land_height"), P.call("land_angle")), lu)
			tris = extrude(PieceProfiles.combine([deck, ld]), P.call("width"))
			lips.append(_lip(Vector3(0, top, lip_u), P.call("angle")))
			landings.append({"knuckle": Vector3(0, P.call("land_height"), lu), "dir": Vector3(0, 0, 1), "end": ld[-1].x - lu})
		"hip":
			var tk := PieceProfiles.takeoff(P.call("height"), P.call("angle"))
			var l: float = tk[-2].x
			tris = extrude(tk, P.call("width"))
			var t := deg_to_rad(P.call("turn"))
			var kn := Vector3(0, 0, l) + Basis(Vector3.UP, t * 0.5) * Vector3(0, 0, P.call("gap"))
			var xf := Transform3D(Basis(Vector3.UP, t), kn)
			var ld := PieceProfiles.landing(P.call("land_height"), P.call("land_angle"))
			tris.append_array(xf * extrude(ld, P.call("width") + 0.5))
			lips.append(_lip(Vector3(0, P.call("height"), l), P.call("angle")))
			landings.append({"knuckle": kn + Vector3(0, P.call("land_height"), 0), "dir": xf.basis.z, "end": ld[-1].x})
		"spine":
			var h: float = P.call("height")
			var up := PieceProfiles.takeoff(h, P.call("angle"))
			up.remove_at(up.size() - 1)
			var l: float = up[-1].x
			var p := up.duplicate()
			for i in range(up.size() - 1, -1, -1):
				p.append(Vector2(2.0 * l + 0.3 - up[i].x, up[i].y))
			tris = extrude(p, P.call("width"))
			lips.append(_lip(Vector3(0, h, l), P.call("angle")))
			landings.append({"knuckle": Vector3(0, h, l + 0.3), "dir": Vector3(0, 0, 1), "end": l})
		"whale_tail":
			var h: float = P.call("height")
			var tilt: float = P.call("tilt")
			var p := PieceProfiles.takeoff(h, P.call("angle"))
			tris = extrude(p, P.call("width"), 1.0, 1.0 - tilt)
			lips.append(_lip(Vector3(0, h * (1.0 - tilt * 0.5), p[-2].x), P.call("angle")))
		"rollers":
			var p := PieceProfiles.rollers(int(round(P.call("count"))), P.call("length"), P.call("height"))
			tris = extrude(p, P.call("width"))
		"berm":
			tris = berm(P.call("radius"), P.call("turn"), P.call("bank"), P.call("height"), P.call("width"))
		_:
			if not PieceCatalog.TYPES.has(type):
				return node
			var base := node.transform
			var gf := func(z: float) -> float:
				var q := base.origin + base.basis.z * z
				return float(height.call(q.x, q.z)) - base.origin.y
			var r := PieceWood.build(node, piece, gf if PieceWood.upright(type) else Callable())
			lips = r["lips"]
			landings = r["landings"]
	if not tris.is_empty():
		_finish(node, tris, dirt_material(), type == "berm")
	var xf := node.transform
	for k in ["surface_mid", "spawn_hint", "high_end", "exit"]:
		if node.has_meta(k):
			node.set_meta(k, xf * Vector3(node.get_meta(k)))
	node.set_meta("lips", lips.map(func(l): return {"pos": xf * l["pos"], "dir": (xf.basis * l["dir"]).normalized(), "kind": l["kind"]}))
	node.set_meta("landings", landings.map(func(l): return {"knuckle": xf * l["knuckle"], "dir": (xf.basis * l["dir"]).normalized(), "end": l["end"]}))
	return node


## Where a piece sits: on the ground at its position, turned to its yaw,
## pitched to follow the ground's slope along its heading.
static func placement(piece: Dictionary, height: Callable, level := false) -> Transform3D:
	var pos: Vector3 = piece.get("pos", Vector3.ZERO)
	var yaw := float(piece.get("yaw", 0.0))
	var f := Vector3(sin(yaw), 0.0, cos(yaw))
	var y: float = height.call(pos.x, pos.z)
	if level:
		return Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, y, pos.z))
	if String(piece.get("type", "")) in ["berm", "wood_berm"]:
		# a berm swings across the hill: lay it on the hillside's plane, measured
		# round the middle of the turn
		var R := PieceCatalog.param(piece, "radius")
		var r0 := Vector3(cos(yaw), 0.0, -sin(yaw)) * signf(PieceCatalog.param(piece, "turn") + 1e-6)
		var c := pos + r0 * R * 0.5 + f * R * 0.5
		var gx: float = (float(height.call(c.x + 3.0, c.z)) - float(height.call(c.x - 3.0, c.z))) / 6.0
		var gz: float = (float(height.call(c.x, c.z + 3.0)) - float(height.call(c.x, c.z - 3.0))) / 6.0
		var fw := Vector3(f.x, gx * f.x + gz * f.z, f.z).normalized()
		var rp := Vector3(cos(yaw), 0.0, -sin(yaw))
		var rt := Vector3(rp.x, gx * rp.x + gz * rp.z, rp.z)
		rt = (rt - fw * rt.dot(fw)).normalized()
		return Transform3D(Basis(rt, fw.cross(rt), fw), Vector3(pos.x, y, pos.z))
	var dh: float = float(height.call(pos.x + f.x * 2.0, pos.z + f.z * 2.0)) - float(height.call(pos.x - f.x * 2.0, pos.z - f.z * 2.0))
	var fwd := Vector3(f.x, dh / 4.0, f.z).normalized()
	var right := Vector3.UP.cross(fwd).normalized()
	var up := fwd.cross(right)
	return Transform3D(Basis(right, up, fwd), Vector3(pos.x, y, pos.z))


static func _lip(pos: Vector3, ang: float) -> Dictionary:
	var a := deg_to_rad(ang)
	return {"pos": pos, "dir": Vector3(0, sin(a), cos(a)), "kind": "jump"}


## A profile (u forward along +z, y up) extruded to width w, with 1:1 sides
## down to below the ground. `left`/`right` scale the height at each side.
static func extrude(p: PackedVector2Array, w: float, left := 1.0, right := 1.0) -> PackedVector3Array:
	# Where the profile lies on the ground for a while (a double's gap), leave
	# it out: the ground there is the terrain itself. A sheet of piece lying
	# exactly on the terrain flickers against it.
	var tris := PackedVector3Array()
	for seg in split_on_ground(p):
		tris.append_array(_extrude_one(seg, w, left, right))
	return tris


## Split a profile into the parts above the ground, cutting out any stretch
## longer than 0.3 m that runs along y = 0.
static func split_on_ground(p: PackedVector2Array) -> Array:
	var out: Array = []
	var cur := PackedVector2Array()
	var i := 0
	while i < p.size():
		cur.append(p[i])
		if p[i].y <= 1e-4 and i < p.size() - 1:
			var j := i
			while j + 1 < p.size() and p[j + 1].y <= 1e-4:
				j += 1
			if j > i and p[j].x - p[i].x > 0.3:
				if cur.size() >= 2:
					out.append(cur)
				cur = PackedVector2Array()
				i = j
				continue
		i += 1
	if cur.size() >= 2:
		out.append(cur)
	return out


static func _extrude_one(p: PackedVector2Array, w: float, left: float, right: float) -> PackedVector3Array:
	var secs: Array = []
	for q in p:
		var yl := q.y * left
		var yr := q.y * right
		secs.append({"c": Vector3(0, 0, q.x), "r": Vector3(1, 0, 0), "pts": PackedVector2Array([
			Vector2(-w * 0.5 - yl * SIDE - SKIRT, -SKIRT), Vector2(-w * 0.5, yl),
			Vector2(w * 0.5, yr), Vector2(w * 0.5 + yr * SIDE + SKIRT, -SKIRT)])})
	return sweep(secs)


## A banked turn: riding line on a circle of `radius` through the origin,
## heading +z at the start, turning `turn` degrees (+ towards +x).
## Berms, shaped like real built ones (see the game brain's berm study):
## - the face is concave like a small quarter pipe: flat where it meets the
##   trail, `bank` degrees at the riding line (radius `radius`), steepening to
##   about 75° at the top of a wall `height` high, so the faster you go the
##   higher (and steeper) you ride;
## - the wall builds up on the approach before the turn (camber from the
##   outset), stays full height round the whole turn, then dies out after it;
## - the trail tread (`apron` wide) runs flat on the inside;
## - dirt berms have an earth bank behind; wooden ones are a plank deck on an
##   open frame (berm_sections(..., wood = true) leaves the back off).
## Riding line on a circle of `radius` through the origin, heading +z at the
## start, turning `turn` degrees (+ towards +x).
const BERM_TOP_ANGLE := 75.0
const BERM_STEPS := 14


static func berm_shape(bank: float, height: float) -> Dictionary:
	var top := deg_to_rad(BERM_TOP_ANGLE)
	var rt := height / (1.0 - cos(top))                  # transition radius
	var line := deg_to_rad(clampf(bank, 15.0, BERM_TOP_ANGLE - 5.0))
	return {"rt": rt, "top": top, "width": rt * sin(top), "line": rt * sin(line), "line_y": rt * (1.0 - cos(line))}


static func berm_sections(radius: float, turn: float, bank: float, height: float, apron: float, wood := false) -> Array:
	var sgn := 1.0 if turn >= 0.0 else -1.0
	var span := deg_to_rad(absf(turn))
	var c := Vector3(radius * sgn, 0, 0)
	var sh := berm_shape(bank, height)
	var rt: float = sh["rt"]
	var face_w: float = sh["width"]
	var d: float = sh["line"]
	var wing := clampf(radius * 0.45, 3.0, 8.0)          # the wall builds up over this before the turn
	var arc_len := span * radius
	var full := minf(5.0, arc_len * 0.4)                  # and is full height this far into it
	# one smooth rise from the start of the approach to `full`, and the same
	# fall at the exit: never a step a rider could launch off
	var height_at := func(u: float) -> float:
		return smoothstep(-wing, full, u) * smoothstep(arc_len + wing, arc_len - full, u)
	var face := func(f: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		if not wood:
			pts.append(Vector2(-apron - SKIRT, -SKIRT))
		pts.append(Vector2(-apron, 0.0))
		pts.append(Vector2(0.0, 0.0))
		for i in range(1, BERM_STEPS + 1):
			var th: float = sh["top"] * i / BERM_STEPS
			pts.append(Vector2(rt * sin(th), rt * (1.0 - cos(th)) * f))
		pts.append(Vector2(face_w + 0.3, height * f))     # rounded-off lip
		if not wood:
			pts.append(Vector2(face_w + 0.3 + height * f / tan(deg_to_rad(38.0)) + SKIRT, -SKIRT))   # earth bank behind
		return pts
	var secs: Array = []
	var out0 := Vector3(-sgn, 0, 0)
	# approach: straight along the entry, the wall growing in
	for k in range(8, 0, -1):
		var s := wing * k / 8.0
		secs.append({"c": Vector3(0, 0, -s) + out0 * -d, "r": out0, "pts": face.call(maxf(height_at.call(-s), 0.01))})
	var n := maxi(10, int(span / deg_to_rad(4.0)))
	for k in n + 1:
		var a := span * k / n
		var out := Vector3(-sgn * cos(a), 0, sin(a))
		secs.append({"c": c + out * (radius - d), "r": out, "pts": face.call(maxf(height_at.call(a * radius), 0.01))})
	# exit: straight on along the exit tangent, the wall dying out
	var out1 := Vector3(-sgn * cos(span), 0, sin(span))
	var exit_dir := Vector3(sgn * sin(span), 0, cos(span))
	var end := c + out1 * (radius - d)
	for k in range(1, 9):
		var s := wing * k / 8.0
		secs.append({"c": end + exit_dir * s, "r": out1, "pts": face.call(maxf(height_at.call(arc_len + s), 0.01))})
	return secs


static func berm(radius: float, turn: float, bank: float, height: float, apron: float) -> PackedVector3Array:
	return sweep(berm_sections(radius, turn, bank, height, apron))


## Skin a run of cross-sections (each: centre c, across-vector r, points
## (o, y) with point = c + r*o + UP*y, the same count in each) and cap the ends.
static func sweep(secs: Array, caps := true) -> PackedVector3Array:
	var tris := PackedVector3Array()
	if secs.size() < 2:
		return tris
	var P := func(s: Dictionary, j: int) -> Vector3:
		var q: Vector2 = s["pts"][j]
		return s["c"] + s["r"] * q.x + Vector3.UP * q.y
	var m: int = secs[0]["pts"].size()
	# orientation: the middle top quad must face up (Godot front = clockwise)
	var mid: int = secs.size() / 2
	var jt := m / 2 - 1 if m >= 2 else 0
	var A: Vector3 = P.call(secs[mid - 1], jt)
	var B: Vector3 = P.call(secs[mid - 1], jt + 1)
	var C: Vector3 = P.call(secs[mid], jt + 1)
	var flip := (C - A).cross(B - A).y < 0.0
	for i in secs.size() - 1:
		for j in m - 1:
			var a: Vector3 = P.call(secs[i], j)
			var b: Vector3 = P.call(secs[i], j + 1)
			var c: Vector3 = P.call(secs[i + 1], j + 1)
			var d: Vector3 = P.call(secs[i + 1], j)
			if flip:
				tris.append_array([a, c, b, a, d, c])
			else:
				tris.append_array([a, b, c, a, c, d])
	for e in ([0, secs.size() - 1] if caps else []):
		var s: Dictionary = secs[e]
		var poly: PackedVector2Array = s["pts"]
		var idx := Geometry2D.triangulate_polygon(poly)
		if idx.is_empty():
			continue
		var away: Vector3 = (secs[0]["c"] - secs[1]["c"]) if e == 0 else (secs[e]["c"] - secs[e - 1]["c"])
		for t in range(0, idx.size(), 3):
			var a: Vector3 = P.call(s, idx[t])
			var b: Vector3 = P.call(s, idx[t + 1])
			var c: Vector3 = P.call(s, idx[t + 2])
			if (c - a).cross(b - a).dot(away) < 0.0:
				tris.append_array([a, c, b])
			else:
				tris.append_array([a, b, c])
	return tris


static func _finish(node: Node3D, tris: PackedVector3Array, mat: Material, smooth := false) -> void:
	if tris.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in tris:
		st.add_vertex(v)
	if smooth:
		st.index()                 # curved surfaces (berms): smooth shading
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = st.commit()
	mi.material_override = mat
	node.add_child(mi)
	var body := StaticBody3D.new()
	body.name = "Body"
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(tris)
	cs.shape = shape
	body.add_child(cs)
	node.add_child(body)
