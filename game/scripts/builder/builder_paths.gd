class_name BuilderPaths
extends RefCounted
## Trails drawn as points: a smooth curve through them, carved into the ground
## at an even grade, banked in corners, painted dirt.

const BANK_SPEED := 8.0          ## m/s the automatic bank is sized for
const SMOOTH_M := 8.0            ## grade = terrain smoothed over this radius
const SMOOTH_PASSES := 4


## Points every `step` metres along a Catmull-Rom curve through the path's
## points (y = 0; callers read heights from the ground).
static func sample(path: Dictionary, step := 0.5) -> PackedVector3Array:
	var src: Array = path.get("pts", [])
	var out := PackedVector3Array()
	if src.is_empty():
		return out
	if src.size() == 1:
		out.append(Vector3(src[0].x, 0, src[0].y))
		return out
	var dense := PackedVector2Array()
	for i in src.size() - 1:
		var p0: Vector2 = src[maxi(i - 1, 0)]
		var p1: Vector2 = src[i]
		var p2: Vector2 = src[i + 1]
		var p3: Vector2 = src[mini(i + 2, src.size() - 1)]
		var n := maxi(4, int(p1.distance_to(p2) / (step * 0.5)))
		for k in n:
			var t := float(k) / n
			var t2 := t * t
			var t3 := t2 * t
			dense.append(0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3))
	dense.append(src[-1])
	out.append(Vector3(dense[0].x, 0, dense[0].y))
	var carry := 0.0
	for i in range(1, dense.size()):
		var a := dense[i - 1]
		var b := dense[i]
		var seg := a.distance_to(b)
		var pos := step - carry
		while pos <= seg:
			var q := a.lerp(b, pos / seg)
			out.append(Vector3(q.x, 0, q.y))
			pos += step
		carry = seg - (pos - step)
	var last: Vector2 = src[-1]
	if Vector2(out[-1].x, out[-1].z).distance_to(last) > step * 0.25:
		out.append(Vector3(last.x, 0, last.y))
	return out


## Closest point on the path to p: {"pos", "dir" (unit, flat), "s" (metres along)}.
static func nearest(path: Dictionary, p: Vector3) -> Dictionary:
	var pts := sample(path)
	if pts.is_empty():
		return {"pos": p, "dir": Vector3.FORWARD, "s": 0.0}
	var best := 0
	var bd := INF
	for i in pts.size():
		var d := Vector2(pts[i].x - p.x, pts[i].z - p.z).length_squared()
		if d < bd:
			bd = d
			best = i
	var dir := pts[mini(best + 1, pts.size() - 1)] - pts[maxi(best - 1, 0)]
	dir.y = 0.0
	if dir.length_squared() < 1e-8:
		dir = Vector3.FORWARD
	return {"pos": pts[best], "dir": dir.normalized(), "s": best * 0.5}


static func _smooth(a: PackedFloat32Array, radius: int, passes: int) -> PackedFloat32Array:
	var n := a.size()
	for p in passes:
		var pre := PackedFloat32Array()
		pre.resize(n + 1)
		for i in n:
			pre[i + 1] = pre[i] + a[i]
		var b := PackedFloat32Array()
		b.resize(n)
		for i in n:
			# window shrinks symmetrically at the ends so the ends stay put
			var r := mini(radius, mini(i, n - 1 - i))
			b[i] = (pre[i + r + 1] - pre[i - r]) / (2 * r + 1)
		a = b
	return a


## Carve one path into `ground` (metres, map layout); mark `dirt` (1 = trail).
## Returns the grid rect it may have changed.
static func carve(map: BuilderMap, path: Dictionary, ground: PackedFloat32Array, dirt: PackedByteArray) -> Rect2i:
	var pts := sample(path)
	var n := pts.size()
	if n < 2:
		return Rect2i()
	var s := BuilderMap.STEP
	var half := float(path.get("width", 3.0)) * 0.5
	var terr := PackedFloat32Array()
	terr.resize(n)
	for i in n:
		terr[i] = map.sample(ground, pts[i].x, pts[i].z)
	var grade := _smooth(terr, int(SMOOTH_M / 0.5), SMOOTH_PASSES)
	# signed curvature -> bank (tan of angle; + means the turn bends to +normal)
	var tb := PackedFloat32Array()
	tb.resize(n)
	if bool(path.get("bank", true)):
		var head := PackedFloat32Array()
		head.resize(n)
		for i in n:
			var d := pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]
			head[i] = atan2(d.z, d.x)
		var kap := PackedFloat32Array()
		kap.resize(n)
		for i in n:
			var a0 := head[maxi(i - 2, 0)]
			var a1 := head[mini(i + 2, n - 1)]
			var span := 0.5 * (mini(i + 2, n - 1) - maxi(i - 2, 0))
			kap[i] = wrapf(a1 - a0, -PI, PI) / maxf(span, 0.5)
		kap = _smooth(kap, 8, 2)
		var maxb := deg_to_rad(clampf(float(path.get("max_bank", 30.0)), 0.0, 60.0))
		for i in n:
			var ang := atan(BANK_SPEED * BANK_SPEED * absf(kap[i]) / 9.8)
			tb[i] = tan(minf(ang, maxb)) * signf(kap[i])
	# grid rect touched
	var maxcut := 0.0
	for i in n:
		maxcut = maxf(maxcut, absf(terr[i] - grade[i]))
	var reach := half + 1.4 * maxcut + 1.0
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for q in pts:
		lo = Vector2(minf(lo.x, q.x), minf(lo.y, q.z))
		hi = Vector2(maxf(hi.x, q.x), maxf(hi.y, q.z))
	var rect := Rect2i(int(floor((lo.x - reach) / s)), int(floor((lo.y - reach) / s)), 0, 0)
	rect.end = Vector2i(int(ceil((hi.x + reach) / s)) + 1, int(ceil((hi.y + reach) / s)) + 1)
	rect = rect.intersection(Rect2i(0, 0, map.nx, map.nz))
	if rect.size.x <= 0 or rect.size.y <= 0:
		return Rect2i()
	var w := rect.size.x
	var cnt := rect.size.x * rect.size.y
	var bd := PackedFloat32Array()
	bd.resize(cnt)
	bd.fill(INF)
	var bg := PackedFloat32Array()
	bg.resize(cnt)
	var bl := PackedFloat32Array()
	bl.resize(cnt)
	var bt := PackedFloat32Array()
	bt.resize(cnt)
	var bro := PackedFloat32Array()
	bro.resize(cnt)
	for i in n - 1:
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 1e-8)
		var nrm := Vector2(-ab.y, ab.x).normalized()
		var ro := half + 1.4 * maxf(absf(terr[i] - grade[i]), absf(terr[i + 1] - grade[i + 1])) + 0.75
		var x0 := maxi(int(floor((minf(a.x, b.x) - ro) / s)), rect.position.x)
		var x1 := mini(int(ceil((maxf(a.x, b.x) + ro) / s)), rect.end.x - 1)
		var z0 := maxi(int(floor((minf(a.y, b.y) - ro) / s)), rect.position.y)
		var z1 := mini(int(ceil((maxf(a.y, b.y) + ro) / s)), rect.end.y - 1)
		for iz in range(z0, z1 + 1):
			for ix in range(x0, x1 + 1):
				var p := Vector2(ix * s, iz * s)
				var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var q := a + ab * t
				var d := p.distance_to(q)
				if d > ro:
					continue
				var k := (iz - rect.position.y) * w + (ix - rect.position.x)
				if d < bd[k]:
					bd[k] = d
					bg[k] = lerpf(grade[i], grade[i + 1], t)
					bl[k] = (p - q).dot(nrm)
					bt[k] = lerpf(tb[i], tb[i + 1], t)
					bro[k] = ro
	for iz in range(rect.position.y, rect.end.y):
		for ix in range(rect.position.x, rect.end.x):
			var k := (iz - rect.position.y) * w + (ix - rect.position.x)
			var d := bd[k]
			if d == INF:
				continue
			var gi := iz * map.nx + ix
			var l := clampf(bl[k], -half, half)
			var surf := bg[k] - l * bt[k]
			if d <= half:
				ground[gi] = surf
			else:
				ground[gi] = lerpf(surf, ground[gi], smoothstep(half, bro[k], d))
			if d <= half + 0.3:
				dirt[gi] = 1
	return rect
