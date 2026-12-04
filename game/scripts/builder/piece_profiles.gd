class_name PieceProfiles
extends RefCounted
## Side profiles (u along the piece, y up) of the dirt shapes, the same
## shapes as the dirt jump park's generator (art/maps/dj_park.py).

const BACK := deg_to_rad(55.0)     ## steep back faces
const DECK_FALL := deg_to_rad(4.0)  ## a landing's deck falls this much toward the knuckle
const STRAIGHT_FOOT_R := 3.0        ## round-off at the foot of a straight landing (m)


## How far a landing reaches back behind its knuckle (deck plus back face).
static func landing_back(hk: float, deck := 0.0) -> float:
	if deck > 0.05:
		return deck + (hk + deck * tan(DECK_FALL)) / tan(BACK)
	return hk / tan(BACK)


## Circular transition from flat up to the lip at u = R sin(ang), then the
## back face down. The lip is the second-to-last point.
static func takeoff(h: float, ang: float) -> PackedVector2Array:
	var a := deg_to_rad(ang)
	var r := h / (1.0 - cos(a))
	var l := r * sin(a)
	var out := PackedVector2Array()
	for i in 41:
		var u := l * i / 40.0
		out.append(Vector2(u, r - sqrt(maxf(r * r - u * u, 0.0))))
	out[40] = Vector2(l, h)
	out.append(Vector2(l + h / tan(BACK), 0.0))
	return out


static func takeoff_lip(h: float, ang: float) -> float:
	var a := deg_to_rad(ang)
	return h / (1.0 - cos(a)) * sin(a)


## Back face up to the knuckle (u = 0), a short flat, a tight roll-over into
## the landing angle, a straight, then a sweeping transition (r <= 20 m).
## `straight`: one even slope all the way down instead, with only a short
## round-off (r = STRAIGHT_FOOT_R) where it meets the ground.
## `deck` m of table top reaching back from the knuckle toward the takeoff
## (falling 4° toward the knuckle), so a jump that comes up short lands on
## the deck and rolls on instead of casing into the back face.
static func landing(hk: float, ang: float, deck := 0.0, straight := false) -> PackedVector2Array:
	var th := deg_to_rad(ang)
	var tp := tan(th)
	var kf := 0.45
	var rk := 1.2
	var rt := STRAIGHT_FOOT_R if straight else minf(20.0, 0.72 * hk / (1.0 - cos(th)))
	var out := PackedVector2Array()
	if deck > 0.05:
		var hb := hk + deck * tan(DECK_FALL)
		out.append(Vector2(-deck - hb / tan(BACK), 0.0))
		out.append(Vector2(-deck, hb))
	else:
		out.append(Vector2(-hk / tan(BACK), 0.0))
	out.append_array([Vector2(0.0, hk), Vector2(kf, hk)])
	for i in range(1, 9):
		var a := th * i / 8.0
		out.append(Vector2(kf + rk * sin(a), hk - rk * (1.0 - cos(a))))
	var u1 := out[-1].x
	var y1 := out[-1].y
	var yt := rt * (1.0 - cos(th))
	var ls := maxf((y1 - yt) / tp, 0.2)
	out.append(Vector2(u1 + ls, y1 - tp * ls))
	var ua := out[-1].x
	var ya := out[-1].y
	for i in range(1, 17):
		var a := th * (1.0 - i / 16.0)
		out.append(Vector2(ua + rt * (sin(th) - sin(a)), maxf(ya - rt * (cos(a) - cos(th)), 0.0)))
	return out


static func rollers(n: int, length: float, h: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var k := n * 24
	for i in k + 1:
		var u := n * length * i / k
		out.append(Vector2(u, h * 0.5 * (1.0 - cos(TAU * u / length))))
	return out


static func shift(p: PackedVector2Array, du: float, dy := 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in p:
		out.append(Vector2(q.x + du, q.y + dy))
	return out


## Height of a profile at u (0 outside it).
static func at(p: PackedVector2Array, u: float) -> float:
	if p.is_empty() or u < p[0].x or u > p[-1].x:
		return 0.0
	for i in range(1, p.size()):
		if u <= p[i].x:
			var a := p[i - 1]
			var b := p[i]
			return a.y if b.x - a.x < 1e-6 else lerpf(a.y, b.y, (u - a.x) / (b.x - a.x))
	return p[-1].y


## The highest of several profiles at every u where any of them has a point.
static func combine(parts: Array) -> PackedVector2Array:
	var us := []
	for p in parts:
		for q in p:
			us.append(q.x)
	us.sort()
	var out := PackedVector2Array()
	var last := -INF
	for u in us:
		if u - last < 1e-4:
			continue
		last = u
		var y := 0.0
		for p in parts:
			y = maxf(y, at(p, u))
		out.append(Vector2(u, y))
	return out
