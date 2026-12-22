extends Node3D
## Redpine. Distances are metres down -Z. Profile keys store distance,
## elevation and tangent. Only the transitions use changing slopes.
const JUMPS := [
	[10.0, 3.0, 0.65, 21.0, 0.54, 11.0],
	[11.0, 3.6, 0.73, 21.0, 0.6, 10.5],
	[10.0, 2.8, 0.58, 20.0, 0.51, 11.0],
	[11.0, 3.4, 0.69, 20.5, 0.57, 11.0],
	[12.0, 4.2, 0.80, 20.0, 0.65, 13.0],
]
var path: Array[Vector2] = []
var lips: Array[float] = []
var faces: Array[Vector2] = []
var grade := 0.0
var bike: Bike

func _ready() -> void:
	path.append(Vector2(-16, 0))
	_segment(20, 0, 0)
	_segment(12, -3, -0.5)
	_segment(22, -11, -0.5)
	_segment(16, -4, 0)
	for jump in JUMPS:
		_segment(7, 0, 0)
		_segment(jump[0], jump[1], jump[2])
		lips.append(path[-1].x)
		_segment(4, -2.4, 0)
		_segment(jump[3] - 8, 0, 0)
		_segment(4, 2.4, -jump[4])
		faces.append(Vector2(path[-1].x, path[-1].x + jump[5]))
		_segment(jump[5], -jump[5] * jump[4], -jump[4])
		_segment(12, -6 * jump[4], 0)
	_segment(60, 5, 0)
	_segment(45, 0, 0)
	_build()

func _segment(length: float, rise: float, slope: float) -> void:
	var a := path[-1]
	var count := ceili(length * 4)
	for i in range(1, count + 1):
		var t := float(i) / count
		var y := rise * t*t*(3-2*t) + length*t*(1-t)*(grade*(1-t) - slope*t)
		path.append(a + Vector2(length*t, y))
	grade = slope

func timer_text() -> String:
	var u := -bike.position.z
	if u < 12:
		return "REDPINE    /    HOLD PEDAL"
	for i in faces.size():
		if u < faces[i].y:
			return "REDPINE    /    %02d   OF   05" % (i + 1)
	return "FINISH    /    BRAKE + RESET"


func _build() -> void:
	# One continuous mesh for wheels and graphics. Keep the centre strip
	# planar across its width and feather the shoulders into the hillside.
	const X := [-55, -36, -22, -14, -9, -6, -4.8, -4.1, -3.8, -3.1, -2, 0,
		2, 3.1, 3.8, 4.1, 4.8, 6, 9, 14, 22, 36, 55]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in path.size():
		var p := path[i]
		for j in X.size():
			var x := float(X[j])
			var y := _height(i, x)
			st.set_uv(Vector2(x, p.x))
			st.add_vertex(Vector3(x, y, -p.x))
			if i and j:
				var k := i * X.size() + j
				var a := k - X.size()
				for idx in [a-1, k-1, k, a-1, k, a]:
					st.add_index(idx)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/redpine.gdshader")
	var grain := NoiseTexture2D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.045
	noise.fractal_octaves = 5
	grain.noise = noise
	grain.seamless = true
	mat.set_shader_parameter("soil", grain)
	mi.material_override = mat
	add_child(mi)
	mi.create_trimesh_collision()
	_scenery()


func _height(i: int, x: float) -> float:
	var p := path[i]
	if absf(x) <= 4.1:
		return p.y
	var hill := (path[maxi(i-75,0)].y + path[mini(i+75,path.size()-1)].y) * 0.5 - 2.6
	var t := smoothstep(4.1, 11.0, absf(x))
	var rough := sin(x*0.3 + p.x*0.13) + 0.55*sin(p.x*0.37 - x)
	return lerpf(p.y, hill, t) + t * (rough + 0.018 * pow(absf(x)-10, 2))


func _scenery() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8233
	var trees: Array[Transform3D] = []
	var stones: Array[Transform3D] = []
	var grass: Array[Transform3D] = []
	for side in [-1, 1]:
		for n in 2100:
			var i := rng.randi_range(0, path.size()-1)
			var x: float = side * rng.randf_range(8.0, 42.0) if n < 340 else side * rng.randf_range(4.7, 13.0)
			var pos := Vector3(x, _height(i, x), -path[i].x)
			var yaw := Basis(Vector3.UP, rng.randf_range(0, TAU))
			if n < 340:
				var h := rng.randf_range(5.5, 15.0)
				trees.append(Transform3D(yaw.scaled(Vector3(h,h,h)), pos - Vector3.UP*0.55))
			elif n < 520:
				var r := rng.randf_range(0.18, 1.15)
				stones.append(Transform3D(yaw.scaled(Vector3(r*1.4,r,r)), pos))
			else:
				var h := rng.randf_range(0.15, 0.65)
				grass.append(Transform3D(yaw.scaled(Vector3(h,h,h)), pos - Vector3.UP*0.065))
	_batch(_pine(), trees, 175)
	var rock := SphereMesh.new()
	rock.radial_segments = 6
	rock.rings = 3
	rock.material = _paint(Color("807769"))
	_batch(rock, stones, 80)
	_batch(_tuft(), grass, 46)
	for i in lips.size():
		for side in [-1, 1]:
			var p := path[roundi((lips[i]+16.0)*4.0)]
			var pos := Vector3(side*3.68, p.y, -p.x)
			_box(pos + Vector3.UP*0.43, Vector3(0.1,0.9,0.1), Color("38271d"))
			_box(pos + Vector3.UP*0.92, Vector3(0.42,0.44,0.09), Color("ff761e"))
			var label := Label3D.new()
			label.position = pos + Vector3(0,0.92,0.055)
			label.text = "%02d" % (i+1)
			label.font_size = 66
			label.outline_size = 0
			label.modulate = Color("1b211f")
			add_child(label)
	_ridges(rng)


func _paint(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.95
	return m


func _box(pos: Vector3, size: Vector3, color: Color) -> void:
	var node := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = _paint(color)
	node.position = pos
	add_child(node)


func _batch(mesh: Mesh, poses: Array[Transform3D], distance: float) -> void:
	# Split by trail sector so the engine can cull distant stands on mobile.
	var groups := {}
	for pose in poses:
		var sector := floori(-pose.origin.z / 45.0)
		if not groups.has(sector):
			groups[sector] = []
		groups[sector].append(pose)
	for group in groups.values():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = group.size()
		for i in group.size():
			batch.set_instance_transform(i, group[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.visibility_range_end = distance
		if distance < 50:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


func _colored() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := _paint(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(mat)
	return st


func _pine() -> Mesh:
	var st := _colored()
	for layer in 7:
		var y := 0.0 if layer == 0 else 0.09 + layer*0.112
		var radius := 0.022 if layer == 0 else 0.20 - 0.022*layer
		var top := 0.92 if layer == 0 else minf(y + 0.36, 1.03)
		for j in 11:
			var a := j * TAU/11 + layer*1.7
			var b := a + TAU/11
			var color := Color("503522") if layer == 0 else Color("163c32").lerp(Color("59804b"), layer*0.095)
			st.set_color(color)
			st.add_vertex(Vector3(cos(a)*radius, y+sin(5*a)*0.03, sin(a)*radius))
			st.add_vertex(Vector3(cos(b)*radius, y+sin(5*b)*0.03, sin(b)*radius))
			st.set_color(color.lightened(0.08))
			st.add_vertex(Vector3.UP*top)
	st.generate_normals()
	return st.commit()


func _tuft() -> Mesh:
	var st := _colored()
	for j in 7:
		var d := Vector3.RIGHT.rotated(Vector3.UP, j*2.4)
		var w := d.cross(Vector3.UP)*0.075
		st.set_color(Color("51532b"))
		st.add_vertex(d*0.12-w)
		st.add_vertex(d*0.12+w)
		st.set_color(Color("d0b866"))
		st.add_vertex(d*0.6 + Vector3.UP*(0.7+0.24*sin(j)))
	st.generate_normals()
	return st.commit()


func _ridges(rng: RandomNumberGenerator) -> void:
	var st := _colored()
	for layer in 3:
		var last := Vector3.ZERO
		for j in 81:
			var x := (j - 40)*10.0
			var h := 28.0*layer + 29*sin(j*0.37+layer) + rng.randf_range(-9,14)
			var peak := Vector3(x,h,-485-85*layer+rng.randf_range(-20,20))
			if j:
				st.set_color(Color("364f4b").lerp(Color("80929c"), layer*0.36))
				for v in [last,peak,peak-Vector3.UP*220,last,peak-Vector3.UP*220,last-Vector3.UP*220]:
					st.add_vertex(v)
			last = peak
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	add_child(mi)
