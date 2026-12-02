class_name ModelBuilder
extends RefCounted
## Light, reusable building blocks for stylized models: tubes between two
## points, wheels, balls, boxes, mirrored pairs and named attachment points.
## Every part is a plain MeshInstance3D, so models stay small for the web.

const TUBE_SIDES := 10

static var _mats := {}


## One matte material per colour, shared.
static func material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.7
		_mats[key] = m
	return _mats[key]


## A round tube from `from` to `to` (its local Y runs along the tube).
static func tube(from: Vector3, to: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.radial_segments = TUBE_SIDES
	cm.rings = 1
	cm.height = maxf(from.distance_to(to), 1e-4)
	mi.mesh = cm
	mi.material_override = material(color)
	place_tube(mi, from, to)
	return mi


## Move an existing tube so it runs from `from` to `to` (for animated limbs).
static func place_tube(mi: MeshInstance3D, from: Vector3, to: Vector3) -> void:
	var d := to - from
	var len := d.length()
	var y := d / len if len > 1e-6 else Vector3.UP
	var ref := Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y)
	var cm := mi.mesh as CylinderMesh
	var sy := len / cm.height if cm and cm.height > 0.0 else 1.0
	mi.transform = Transform3D(Basis(x, y * sy, z), (from + to) * 0.5)


## A wheel in the YZ plane (axle along X): tyre, rim, hub and spokes.
static func wheel(radius: float, color: Color) -> Node3D:
	var w := Node3D.new()
	var tyre := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.06
	tm.outer_radius = radius
	tm.rings = 32
	tm.ring_segments = 8
	tyre.mesh = tm
	tyre.rotation.z = PI / 2.0            # torus lies in XZ; stand it up in YZ
	tyre.material_override = material(color)
	tyre.name = "Tyre"
	w.add_child(tyre)
	var rim := Color(0.75, 0.75, 0.78)
	var hub := tube(Vector3(-0.05, 0, 0), Vector3(0.05, 0, 0), 0.025, rim)
	hub.name = "Hub"
	w.add_child(hub)
	for i in 12:
		var a := TAU * i / 12.0
		var end := Vector3(0, cos(a), sin(a)) * (radius - 0.05)
		var s := tube(Vector3((0.04 if i % 2 == 0 else -0.04), 0, 0), end, 0.004, rim)
		s.name = "Spoke%d" % i
		w.add_child(s)
	return w


static func ball(center: Vector3, radius: float, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = material(color)
	mi.position = center
	return mi


static func box(center: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = material(color)
	mi.position = center
	return mi


## The same point on the other side (models are symmetric across X = 0).
static func mirror(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, p.z)


## A named point other parts (or game code) attach to.
static func attach_point(parent: Node3D, name: String, pos: Vector3) -> Marker3D:
	var m := Marker3D.new()
	m.name = name
	m.position = pos
	parent.add_child(m)
	return m
