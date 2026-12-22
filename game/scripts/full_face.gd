extends RefCounted
## Downhill helmet conversion. Preserve the imported vents, EPS, rubber
## edging and chin grille. The goggles share the head bone in every pose.
const PALETTE := {
	"HelmetPaint": Color("eee9d8"), "HelmetPeak": Color("1a2227"),
	"HelmetGraphicGrey": Color("202b31"), "HelmetPinstripe": Color("ff6521"),
	"HelmetMesh": Color("15191b"), "HelmetPad": Color("272425")
}
static var shell: ArrayMesh
static var goggles: ArrayMesh


static func fit(rider: Node3D, skeleton: Skeleton3D) -> void:
	var helmet := rider.find_child("Helmet", true, false) as MeshInstance3D
	var head := skeleton.find_bone("head")
	if not helmet or head < 0:
		return
	var rest := skeleton.get_bone_global_rest(head)
	if shell == null:
		shell = _reshape(helmet.mesh, rest.origin)
		goggles = _eyewear()
	helmet.mesh = shell
	var anchor := BoneAttachment3D.new()
	anchor.name = "GoggleMount"
	skeleton.add_child(anchor)
	anchor.bone_idx = head
	var frame := MeshInstance3D.new()
	frame.name = "Goggles"
	frame.mesh = goggles
	frame.basis = rest.basis.inverse()
	anchor.add_child(frame)


static func _reshape(source: Mesh, origin: Vector3) -> ArrayMesh:
	var result := ArrayMesh.new()
	for i in source.get_surface_count():
		var mat := source.surface_get_material(i) as StandardMaterial3D
		var arrays := source.surface_get_arrays(i)
		var part := mat.resource_name
		if part.begins_with("Helmet"):
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for j in points.size():
				var p := points[j] - origin
				# Flare the cheek rails below the eye port and extend the
				# chin guard, moving its mesh backing and trim together.
				var jaw := smoothstep(0.065, 0.18, -p.z) * (1.0-smoothstep(0.0, 0.061, p.y))
				p.x *= 1.0 + jaw*0.13
				p.z -= 0.014*jaw
				if part == "HelmetPeak":
					var tip := smoothstep(0.14, 0.245, -p.z)
					p.z -= 0.024*tip
					p.y += 0.009*tip
				points[j] = p + origin
			arrays[Mesh.ARRAY_VERTEX] = points
		if PALETTE.has(part):
			mat = mat.duplicate()
			mat.albedo_color = PALETTE[part]
			mat.roughness = 0.38 if part == "HelmetPaint" else 0.68
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(i, mat)
	return result


static func _strip(mesh: ArrayMesh, rows: Array, color: Color, mirror := false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.13 if mirror else 0.74
	mat.metallic = 0.54 if mirror else 0.0
	mat.vertex_color_use_as_albedo = mirror
	st.set_material(mat)
	for i in rows.size():
		for j in 2:
			if mirror:
				st.set_color(Color("ffb634") if j else Color("c73816"))
			st.add_vertex(rows[i][j])
		if i:
			var k := 2*i
			for index in [k-2,k-1,k,k,k-1,k+1]:
				st.add_index(index)
	st.generate_normals()
	st.commit(mesh)


static func _eyewear() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var lens := []
	var upper := []
	var lower := []
	var top_seal := []
	var bottom_seal := []
	var ends := []
	var rubber := Color("121719")
	# Cylindrical shield with clipped corners and a raised nose bridge.
	for i in 49:
		var t := (i-24)/24.0
		var a := t*1.16
		var dir := Vector3(sin(a),0,-cos(a))
		var axis := Vector3(0.12*dir.x,0,-0.022 + 0.157*dir.z)
		var corner := smoothstep(0.78,1.0,absf(t))
		var nose := 1.0 - smoothstep(0.0,0.19,absf(t))
		var low := axis + Vector3.UP*(0.059 + 0.018*nose + 0.012*corner)
		var high := axis + Vector3.UP*(0.138 - 0.011*corner)
		var lo := low - Vector3.UP*0.009
		var hi := high + Vector3.UP*0.009
		lens.append([low,high])
		upper.append([high,hi])
		lower.append([lo,low])
		top_seal.append([hi,hi-dir*0.028])
		bottom_seal.append([lo-dir*0.028,lo])
		if i == 0 or i == 48:
			ends.append([[lo,hi],[lo+dir*0.009,hi+dir*0.009],[lo-dir*0.026,hi-dir*0.026]])
	_strip(mesh,lens,Color.WHITE,true)
	for band in [upper,lower,top_seal,bottom_seal] + ends:
		_strip(mesh,band,rubber)
	# Woven strap sweeps round the occipital shell. Two contrast borders
	# and a centre stripe stay legible in the chase view.
	var limits := [-0.023,-0.019,-0.004,0.004,0.019,0.023]
	for band in 5:
		var rows := []
		for i in 81:
			var a := lerpf(1.03, TAU-1.03, i/80.0)
			var p := Vector3(0.13*sin(a),0.099+0.009*cos(a),0.010-0.174*cos(a))
			rows.append([p+Vector3.UP*limits[band],p+Vector3.UP*limits[band+1]])
		_strip(mesh,rows,Color("ff701d") if band%2 == 0 else Color("20242a"))
	return mesh
