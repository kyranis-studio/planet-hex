@tool
class_name ProceduralHexMap
extends Node3D

enum MapShape {
	PLANE,
	SPHERE,
}

enum CellOrientation {
	POINTY_TOP,
	FLAT_TOP,
}

const GENERATED_NODE_NAME := "__GeneratedHexMap"
const SQRT_3 := 1.7320508075688772

@export var shape: MapShape = MapShape.PLANE:
	set(value):
		shape = value
		_queue_generate()

@export_group("Plane")
@export_range(1, 80, 1) var plane_radius := 5:
	set(value):
		plane_radius = value
		_queue_generate()
@export_range(0.05, 10.0, 0.05) var cell_size := 1.0:
	set(value):
		cell_size = value
		_queue_generate()
@export var orientation: CellOrientation = CellOrientation.POINTY_TOP:
	set(value):
		orientation = value
		_queue_generate()

@export_group("Sphere")
@export var sphere_subdivisions := 2:
	set(value):
		sphere_subdivisions = maxi(0, value)
		_queue_generate()
@export_range(0.25, 100.0, 0.25) var sphere_radius := 5.0:
	set(value):
		sphere_radius = value
		_queue_generate()

@export_group("Visuals")
@export_range(0.55, 1.0, 0.01) var cell_fill := 0.92:
	set(value):
		cell_fill = value
		_queue_generate()
@export var base_color := Color(0.18, 0.62, 0.43):
	set(value):
		base_color = value
		_queue_generate()
@export_range(0.0, 1.0, 0.01) var color_variation := 0.18:
	set(value):
		color_variation = value
		_queue_generate()
@export var show_wire := true:
	set(value):
		show_wire = value
		_queue_generate()
@export var flip_normals := false:
	set(value):
		flip_normals = value
		_queue_generate()
@export var surface_material: Material:
	set(value):
		surface_material = value
		_queue_generate()
@export var wire_material: Material:
	set(value):
		wire_material = value
		_queue_generate()

@export_group("Editor")
@export var generate_on_change := true
@export_tool_button("Generate Map") var generate_button: Callable = generate_map
@export_tool_button("Clear Map") var clear_button: Callable = clear_map

var _generation_queued := false


func _ready() -> void:
	if Engine.is_editor_hint() and get_node_or_null(GENERATED_NODE_NAME) == null:
		_queue_generate()


func generate_map() -> void:
	clear_map()

	var arrays := _build_plane_arrays() if shape == MapShape.PLANE else _build_sphere_arrays()
	var mesh := ArrayMesh.new()
	if not arrays["triangles"][Mesh.ARRAY_VERTEX].is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays["triangles"])
		mesh.surface_set_material(0, surface_material if surface_material != null else _make_default_surface_material())

	if show_wire and not arrays["lines"][Mesh.ARRAY_VERTEX].is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays["lines"])
		mesh.surface_set_material(mesh.get_surface_count() - 1, wire_material if wire_material != null else _make_default_wire_material())

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = GENERATED_NODE_NAME
	mesh_instance.mesh = mesh
	add_child(mesh_instance)
	_set_editor_owner(mesh_instance)


func clear_map() -> void:
	var existing := get_node_or_null(GENERATED_NODE_NAME)
	if existing != null:
		remove_child(existing)
		existing.free()


func _queue_generate() -> void:
	if not Engine.is_editor_hint() or not generate_on_change or _generation_queued:
		return

	_generation_queued = true
	call_deferred("_regenerate_deferred")


func _regenerate_deferred() -> void:
	_generation_queued = false
	if is_inside_tree():
		generate_map()


func _build_plane_arrays() -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var line_vertices := PackedVector3Array()
	var line_colors := PackedColorArray()

	for q in range(-plane_radius, plane_radius + 1):
		var r_min: int = max(-plane_radius, -q - plane_radius)
		var r_max: int = min(plane_radius, -q + plane_radius)
		for r in range(r_min, r_max + 1):
			var center := _plane_hex_center(q, r)
			var corners := _plane_hex_corners(center)
			var inset_corners := PackedVector3Array()
			var color := _cell_color(q * 73856093 + r * 19349663)

			for corner in corners:
				inset_corners.append(center.lerp(corner, cell_fill))

			_append_cell_triangles(vertices, normals, colors, center, inset_corners, Vector3.UP, color, false, false)
			_append_cell_lines(line_vertices, line_colors, inset_corners, Color(0.05, 0.08, 0.07, 0.82))

	return {
		"triangles": _make_triangle_arrays(vertices, normals, colors),
		"lines": _make_line_arrays(line_vertices, line_colors),
	}


func _plane_hex_center(q: int, r: int) -> Vector3:
	if orientation == CellOrientation.POINTY_TOP:
		return Vector3(cell_size * SQRT_3 * (q + r * 0.5), 0.0, cell_size * 1.5 * r)

	return Vector3(cell_size * 1.5 * q, 0.0, cell_size * SQRT_3 * (r + q * 0.5))


func _plane_hex_corners(center: Vector3) -> PackedVector3Array:
	var corners := PackedVector3Array()
	var offset := -30.0 if orientation == CellOrientation.POINTY_TOP else 0.0

	for index in range(6):
		var angle := deg_to_rad(offset + 60.0 * index)
		corners.append(center + Vector3(cos(angle) * cell_size, 0.0, sin(angle) * cell_size))

	return corners


func _build_sphere_arrays() -> Dictionary:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var line_vertices := PackedVector3Array()
	var line_colors := PackedColorArray()
	var sphere := _build_subdivided_icosahedron(max(1, sphere_subdivisions + 1))
	var sphere_vertices: PackedVector3Array = sphere["vertices"]
	var sphere_faces: Array = sphere["faces"]
	var face_centers := PackedVector3Array()
	var vertex_faces: Array = []

	for vertex_index in range(sphere_vertices.size()):
		vertex_faces.append([])

	for face_index in range(sphere_faces.size()):
		var face: PackedInt32Array = sphere_faces[face_index]
		var center: Vector3 = (sphere_vertices[face[0]] + sphere_vertices[face[1]] + sphere_vertices[face[2]]).normalized() * sphere_radius
		face_centers.append(center)
		vertex_faces[face[0]].append(face_index)
		vertex_faces[face[1]].append(face_index)
		vertex_faces[face[2]].append(face_index)

	for vertex_index in range(sphere_vertices.size()):
		var center: Vector3 = sphere_vertices[vertex_index] * sphere_radius
		var ordered_faces := _sort_faces_around_sphere_vertex(center.normalized(), vertex_faces[vertex_index], face_centers)
		var corners := PackedVector3Array()
		var color := _cell_color(vertex_index * 83492791)

		for face_index in ordered_faces:
			var corner: Vector3 = face_centers[face_index]
			corners.append(center.slerp(corner, cell_fill).normalized() * sphere_radius)

		_append_cell_triangles(vertices, normals, colors, center, corners, center.normalized(), color, true, true)
		_append_cell_lines(line_vertices, line_colors, corners, Color(0.04, 0.07, 0.09, 0.8))

	return {
		"triangles": _make_triangle_arrays(vertices, normals, colors),
		"lines": _make_line_arrays(line_vertices, line_colors),
	}


func _build_subdivided_icosahedron(frequency: int) -> Dictionary:
	var t := (1.0 + sqrt(5.0)) * 0.5
	var base_vertices := [
		Vector3(-1, t, 0).normalized(),
		Vector3(1, t, 0).normalized(),
		Vector3(-1, -t, 0).normalized(),
		Vector3(1, -t, 0).normalized(),
		Vector3(0, -1, t).normalized(),
		Vector3(0, 1, t).normalized(),
		Vector3(0, -1, -t).normalized(),
		Vector3(0, 1, -t).normalized(),
		Vector3(t, 0, -1).normalized(),
		Vector3(t, 0, 1).normalized(),
		Vector3(-t, 0, -1).normalized(),
		Vector3(-t, 0, 1).normalized(),
	]
	var base_faces: Array[PackedInt32Array] = [
		PackedInt32Array([0, 11, 5]), PackedInt32Array([0, 5, 1]), PackedInt32Array([0, 1, 7]), PackedInt32Array([0, 7, 10]),
		PackedInt32Array([0, 10, 11]), PackedInt32Array([1, 5, 9]), PackedInt32Array([5, 11, 4]), PackedInt32Array([11, 10, 2]),
		PackedInt32Array([10, 7, 6]), PackedInt32Array([7, 1, 8]), PackedInt32Array([3, 9, 4]), PackedInt32Array([3, 4, 2]),
		PackedInt32Array([3, 2, 6]), PackedInt32Array([3, 6, 8]), PackedInt32Array([3, 8, 9]), PackedInt32Array([4, 9, 5]),
		PackedInt32Array([2, 4, 11]), PackedInt32Array([6, 2, 10]), PackedInt32Array([8, 6, 7]), PackedInt32Array([9, 8, 1]),
	]
	var vertices := PackedVector3Array()
	var faces: Array[PackedInt32Array] = []
	var vertex_lookup := {}

	for face in base_faces:
		var grid := {}
		var a: Vector3 = base_vertices[face[0]]
		var b: Vector3 = base_vertices[face[1]]
		var c: Vector3 = base_vertices[face[2]]

		for i in range(frequency + 1):
			for j in range(frequency - i + 1):
				var k := frequency - i - j
				var point := ((a * k) + (b * i) + (c * j)).normalized()
				grid[Vector2i(i, j)] = _get_or_create_vertex(point, vertices, vertex_lookup)

		for i in range(frequency):
			for j in range(frequency - i):
				faces.append(PackedInt32Array([grid[Vector2i(i, j)], grid[Vector2i(i + 1, j)], grid[Vector2i(i, j + 1)]]))
				if j < frequency - i - 1:
					faces.append(PackedInt32Array([grid[Vector2i(i + 1, j)], grid[Vector2i(i + 1, j + 1)], grid[Vector2i(i, j + 1)]]))

	return {
		"vertices": vertices,
		"faces": faces,
	}


func _get_or_create_vertex(point: Vector3, vertices: PackedVector3Array, vertex_lookup: Dictionary) -> int:
	var key := "%d:%d:%d" % [roundi(point.x * 1000000.0), roundi(point.y * 1000000.0), roundi(point.z * 1000000.0)]
	if vertex_lookup.has(key):
		return vertex_lookup[key]

	var index := vertices.size()
	vertices.append(point)
	vertex_lookup[key] = index
	return index


func _sort_faces_around_sphere_vertex(normal: Vector3, face_indices: Array, face_centers: PackedVector3Array) -> Array:
	var sorted_faces: Array = []
	if face_indices.is_empty():
		return sorted_faces

	var reference: Vector3 = (face_centers[face_indices[0]].normalized() - normal * normal.dot(face_centers[face_indices[0]].normalized())).normalized()
	var bitangent: Vector3 = normal.cross(reference).normalized()
	var sortable := []

	for face_index in face_indices:
		var tangent: Vector3 = (face_centers[face_index].normalized() - normal * normal.dot(face_centers[face_index].normalized())).normalized()
		sortable.append({
			"face": face_index,
			"angle": atan2(bitangent.dot(tangent), reference.dot(tangent)),
		})

	sortable.sort_custom(func(a, b): return a["angle"] < b["angle"])
	for item in sortable:
		sorted_faces.append(item["face"])

	return sorted_faces


func _append_cell_triangles(
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	colors: PackedColorArray,
	center: Vector3,
	corners: PackedVector3Array,
	fallback_normal: Vector3,
	color: Color,
	spherical_normals: bool,
	planet_orientation: bool
) -> void:
	for index in range(corners.size()):
		var corner_a := corners[index]
		var corner_b := corners[(index + 1) % corners.size()]
		var normal := center.normalized() if spherical_normals else fallback_normal

		var normal_a := corner_a.normalized() if spherical_normals else normal
		var normal_b := corner_b.normalized() if spherical_normals else normal
		var should_flip := flip_normals != planet_orientation
		if should_flip:
			normal = -normal
			normal_a = -normal_a
			normal_b = -normal_b
			vertices.append(center)
			vertices.append(corner_b)
			vertices.append(corner_a)
			normals.append(normal)
			normals.append(normal_b)
			normals.append(normal_a)
		else:
			vertices.append(center)
			vertices.append(corner_a)
			vertices.append(corner_b)
			normals.append(normal)
			normals.append(normal_a)
			normals.append(normal_b)
		colors.append(color)
		colors.append(color)
		colors.append(color)


func _append_cell_lines(
	line_vertices: PackedVector3Array,
	line_colors: PackedColorArray,
	corners: PackedVector3Array,
	color: Color
) -> void:
	for index in range(corners.size()):
		line_vertices.append(corners[index])
		line_vertices.append(corners[(index + 1) % corners.size()])
		line_colors.append(color)
		line_colors.append(color)


func _make_triangle_arrays(vertices: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	return arrays


func _make_line_arrays(vertices: PackedVector3Array, colors: PackedColorArray) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	return arrays


func _cell_color(seed_value: int) -> Color:
	var rng := RandomNumberGenerator.new()
	rng.seed = abs(seed_value) + 1
	var factor := 1.0 + rng.randf_range(-color_variation, color_variation)
	return Color(
		clampf(base_color.r * factor, 0.0, 1.0),
		clampf(base_color.g * factor, 0.0, 1.0),
		clampf(base_color.b * factor, 0.0, 1.0),
		base_color.a
	)


func _make_default_surface_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.82
	return material


func _make_default_wire_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _set_editor_owner(node: Node) -> void:
	if not Engine.is_editor_hint():
		return

	var scene_root := get_tree().edited_scene_root
	if scene_root != null and scene_root != node:
		node.owner = scene_root
