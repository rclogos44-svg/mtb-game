extends RefCounted
## Tailor the imported rest mesh once. Keep its skin, including the weights
## across elbows and knees, so pedalling, IK and physical bones still work.
const FLEECE := Color("22262d")
const RIB := Color("181b20")
const SWEATS := Color("585a60")
var panels: Array[MeshInstance3D] = []
var hood: MeshInstance3D
var offset := Vector3.ZERO
var velocity := Vector3.ZERO


func fit(rider: Node3D, skeleton: Skeleton3D) -> void:
	for node in rider.find_children("*", "MeshInstance3D", true, false):
		var part := String(node.name)
		if part == "Body" or part == "JerseyHem" or part.begins_with("PantCuff"):
			_tailor(node, part)
	var chest := skeleton.find_bone("chest")
	if chest < 0:
		return
	var anchor := BoneAttachment3D.new()
	skeleton.add_child(anchor)
	anchor.bone_idx = chest
	hood = MeshInstance3D.new()
	hood.name = "FoldedHood"
	hood.mesh = _hood_mesh()
	anchor.add_child(hood)
	# Hood coordinates are relative to the chest in the upright rest pose.
	hood.basis = skeleton.get_bone_global_rest(chest).basis.inverse()


func _tailor(node: MeshInstance3D, part: String) -> void:
	var source := node.mesh
	var mesh := ArrayMesh.new()
	mesh.add_blend_shape("Fabric")
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	for i in source.get_surface_count():
		var arrays := source.surface_get_arrays(i)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var delta := PackedVector3Array()
		for j in vertices.size():
			var p := vertices[j]
			vertices[j] = _cut(p, part)
			# Let the folds breathe, anchoring the neckline, wrists and ankles.
			var weight := smoothstep(0.16, 0.38, p.y) * (1.0 - smoothstep(1.26, 1.48, p.y))
			weight *= 1.0 - smoothstep(0.47, 0.55, absf(p.x))
			if p.y < 0.88:
				weight *= 0.52
			delta.append(Vector3(0, weight, 0))
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var shape := []
		shape.resize(Mesh.ARRAY_MAX)
		shape[Mesh.ARRAY_VERTEX] = delta
		var normals := PackedVector3Array()
		normals.resize(vertices.size())
		shape[Mesh.ARRAY_NORMAL] = normals
		if arrays[Mesh.ARRAY_TANGENT] != null:
			var tangents := PackedFloat32Array()
			tangents.resize(vertices.size() * 4)
			shape[Mesh.ARRAY_TANGENT] = tangents
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [shape])
		var mat := source.surface_get_material(i) as StandardMaterial3D
		if mat and mat.resource_name != "Skin":
			mat = mat.duplicate()
			mat.roughness = 0.96
			if part.begins_with("PantCuff") or mat.resource_name == "Pants":
				mat.albedo_color = SWEATS
			elif part == "JerseyHem" or mat.resource_name == "JerseyAccent":
				mat.albedo_color = RIB
			else:
				mat.albedo_color = FLEECE
		mesh.surface_set_material(i, mat)
	node.mesh = mesh
	panels.append(node)


# Coordinates in metres from art/build_rider.py, converted to Godot Y-up.
static func _cut(p: Vector3, part: String) -> Vector3:
	var x := absf(p.x)
	var y := p.y
	var side := signf(p.x)
	if part == "JerseyHem":
		var back := smoothstep(0.0, 0.12, p.z)
		var hem := 0.988 + (y - 1.008) * 3.4 - back * 0.026
		return Vector3(p.x * 1.23, hem, p.z * (1.29 + back * (0.31 + 0.14 * (1.0 - smoothstep(0.998, 1.024, y)))))
	if y < 0.96:
		var cuff := smoothstep(0.135, 0.225, y)
		var leg := 1.0 - smoothstep(0.72, 0.96, y)
		var fold := sin(85.0 * y + p.z * 18.0 + side) * 0.048 * leg * cuff
		var ease := lerpf(0.91, 1.16, cuff) + fold
		var center := side * 0.10 * leg
		p.x = center + (p.x - center) * ease
		p.z *= ease - 0.12 * smoothstep(0.80, 0.955, y)
		return p
	var waist := 1.0 - smoothstep(1.09, 1.42, y)
	var gather := 0.045 * sin(y * 86.0 + p.x * 11.0) * smoothstep(0.99, 1.06, y)
	var width := 1.0 + (0.10 + waist * (0.115 + gather)) * (1.0 - smoothstep(1.41, 1.49, y))
	var torso := Vector3(p.x * width, y - 0.034 * waist, p.z * (width + 0.105 * waist + 0.12 * (1.0 - smoothstep(0.97, 1.07, y))))
	# Expand perpendicular to the diagonal sleeve, gathering at the glove.
	var axis := Vector3(0.405 * side, -0.387, 0).normalized()
	var shoulder := Vector3(0.18 * side, 1.43, 0)
	var along := (p - shoulder).dot(axis)
	var radial := p - shoulder - along * axis
	var sleeve := smoothstep(0.17, 0.255, x)
	var slack := (0.39 + 0.085 * sin(along * 78.0 + p.z * 22.0)) * (1.0 - smoothstep(0.465, 0.545, along))
	return torso.lerp(p + (radial - Vector3.UP * 0.025) * slack, sleeve)


# Cross sections from the low point on the back up over the rolled edge
# and down inside the hood. The outer edges wrap forward onto the shoulders.
static func _hood_mesh() -> ArrayMesh:
	var sections := [
		Vector3(0.04, -0.068, 0.09), Vector3(0.085, -0.065, 0.166),
		Vector3(0.126, -0.013, 0.192), Vector3(0.14, 0.047, 0.188),
		Vector3(0.145, 0.077, 0.179), Vector3(0.151, 0.092, 0.197),
		Vector3(0.154, 0.109, 0.198), Vector3(0.15, 0.12, 0.179),
		Vector3(0.139, 0.116, 0.163), Vector3(0.125, 0.078, 0.144),
		Vector3(0.085, 0.04, 0.109)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const STEPS := 32
	for i in sections.size():
		var section: Vector3 = sections[i]
		for j in STEPS + 1:
			var t := 2.0 * j / STEPS - 1.0
			var wrap := t * t * absf(t) if i > 1 else t * t
			var v := Vector3(section.x * sin(t * 1.65), lerpf(section.y, 0.185, wrap), section.z * (1.0 - wrap))
			v.z += 0.006 * sin(t * 12.0 + i * 0.5) * (1.0 - wrap)
			st.set_color(Color("101318") if i >= 8 else FLEECE)
			st.add_vertex(v)
			if i and j:
				var k := i * (STEPS + 1) + j
				for index in [k-STEPS-2, k-1, k, k-STEPS-2, k, k-STEPS-1]:
					st.add_index(index)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.98
	st.set_material(mat)
	return st.commit()


func step(dt: float, acceleration: Vector3, hip_speed: Vector3, speed: float) -> void:
	# A damped spring driven by the same impacts the rider feels. No idle loop.
	var target := -acceleration * 0.00065 - hip_speed * 0.013
	target.z += minf(speed * 0.00045, 0.009)
	target = target.limit_length(0.025)
	var remaining := minf(dt, 0.08)
	while remaining > 0.0:
		var h := minf(remaining, 1.0 / 120.0)
		velocity += ((target - offset) * 400.0 - velocity * 28.0) * h
		offset = (offset + velocity * h).limit_length(0.027)
		remaining -= h
	if hood:
		hood.position = hood.basis * offset * 0.72
	for panel in panels:
		panel.set_blend_shape_value(0, offset.y * 0.48)


func reset() -> void:
	offset = Vector3.ZERO
	velocity = Vector3.ZERO
	step(0.0, Vector3.ZERO, Vector3.ZERO, 0.0)
