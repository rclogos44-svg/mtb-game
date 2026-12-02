class_name BikeMotion
extends RefCounted
## Pure motion maths for a bike and rider (no nodes, easy to test).
## Axes: forward is -Z, up is +Y, right is +X.

const GRAVITY := 9.81
const MAX_LEAN := PI / 4.0
const PEDAL_SIDE := 0.12        ## how far each pedal sits out from the centre (m)


## Wheel angle after rolling `speed` m/s for `delta` s; always in 0..TAU.
## Negative speed rolls it backward; any frame length is safe.
static func wheel_angle(prev: float, speed: float, radius: float, delta: float) -> float:
	if radius <= 0.0 or not is_finite(speed) or not is_finite(delta):
		return wrapf(prev, 0.0, TAU)
	return wrapf(prev + speed * delta / radius, 0.0, TAU)


## Pedal position for a crank of length `crank` at `angle`. side +1 is the
## right pedal (straight up at angle 0), side -1 the left, half a turn apart.
## Turning the angle on moves the top pedal forward (-Z).
static func pedal_position(center: Vector3, crank: float, angle: float, side: float) -> Vector3:
	var a := angle + (0.0 if side >= 0.0 else PI)
	return center + Vector3(PEDAL_SIDE * signf(side if side != 0.0 else 1.0), crank * cos(a), -crank * sin(a))


## Knee position for a two-segment leg from `hip` to `foot`, bending toward
## `bend`. Out of reach, the leg straightens toward the foot; never NaN.
static func solve_knee(hip: Vector3, foot: Vector3, upper: float, lower: float, bend: Vector3) -> Vector3:
	var d := foot - hip
	var dist := d.length()
	var b := bend.normalized() if bend.length() > 1e-6 else Vector3.FORWARD
	if dist < 1e-6:
		return hip + b * upper
	var dir := d / dist
	if dist >= upper + lower:
		return hip + dir * upper
	dist = maxf(dist, absf(upper - lower) + 1e-6)
	var a := (upper * upper - lower * lower + dist * dist) / (2.0 * dist)
	var h := sqrt(maxf(upper * upper - a * a, 0.0))
	var perp := b - dir * b.dot(dir)
	if perp.length() < 1e-6:
		perp = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.UP)
	return hip + dir * a + perp.normalized() * h


## How far the rider leans into a turn: atan(v * yaw rate / g), capped at 45°.
static func lean_angle(speed: float, yaw_rate: float) -> float:
	var x := speed * yaw_rate / GRAVITY
	if not is_finite(x):
		return 0.0
	return clampf(atan(x), -MAX_LEAN, MAX_LEAN)
