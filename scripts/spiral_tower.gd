extends Node3D

const Visuals = preload("res://scripts/visuals.gd")
const ArrowSupply = preload("res://scripts/arrow_supply.gd")
const HEIGHT: float = 9.15
const TREAD_COUNT: int = 72
const WALL_LEVEL: float = 6.1
const LANDING_START: int = 40
const LANDING_END: int = 52
const LANDING_ARC: float = 1.12
const WALL_DOOR_HALF_ANGLE: float = 0.25
const SWEEP: float = TAU * 1.5 + 0.48
const INNER_RADIUS: float = 1.46
const OUTER_RADIUS: float = 4.75
const WALK_RADIUS: float = 3.1
const STAIR_OPENING: float = PI * 0.75
const WALL_RADIUS: float = 5.18
const INNER_WALL_RADIUS: float = 4.72
const DOOR_HALF_ANGLE: float = 0.30
const DOOR_HEIGHT: float = 2.75

var approach: Vector3
var route: Array[Vector3] = []
var stations: Array[Vector3] = []
var supply: Node3D

func build(inward: Vector3, stone: Material) -> void:
	var entry_angle: float = atan2(inward.z, inward.x)
	var exit_angle: float = entry_angle + SWEEP
	approach = global_position + inward * 6.5
	route.append(approach)
	route.append(global_position + _radial(entry_angle, WALK_RADIUS, 0))
	var wood := StandardMaterial3D.new()
	wood.vertex_color_use_as_albedo = true
	wood.roughness = 0.97
	wood.cull_mode = BaseMaterial3D.CULL_DISABLED
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var tread_colors: Array[Color] = [Color("8e6441"), Color("ad8055"), Color("9b7049"), Color("855839")]
	for index: int in TREAD_COUNT:
		var start: Vector2 = _tread(index)
		var end: Vector2 = _tread(index + 1)
		var a: float = entry_angle + start.x
		var b: float = entry_angle + end.x
		var low: float = start.y
		var high: float = end.y
		var color: Color = tread_colors[index % tread_colors.size()]
		_section(surface, a, b, low, INNER_RADIUS, OUTER_RADIUS, color)
		var lower_inner: Vector3 = _radial(b, INNER_RADIUS, low)
		var lower_outer: Vector3 = _radial(b, OUTER_RADIUS, low)
		var upper_inner: Vector3 = _radial(b, INNER_RADIUS, high)
		var upper_outer: Vector3 = _radial(b, OUTER_RADIUS, high)
		if high > low:
			_quad(surface, lower_inner, upper_inner, upper_outer, lower_outer, Vector3(-sin(b), 0, cos(b)), color.darkened(0.21))
		_ramp_faces(faces, a, b, low, high, INNER_RADIUS, WALK_RADIUS)
		_ramp_faces(faces, a, b, low, high, WALK_RADIUS, OUTER_RADIUS)
		if (index + 1) % 2 == 0:
			route.append(global_position + _radial(b, WALK_RADIUS, high))
		if index % 4 == 0:
			var guard_end: Vector2 = _tread(index + 4)
			_inner_rail(surface, faces, a, low, entry_angle + guard_end.x, guard_end.y)
	var deck_sections: int = 29
	var deck_span: float = TAU - STAIR_OPENING
	for index: int in deck_sections:
		var a: float = exit_angle + deck_span * index / deck_sections
		var b: float = exit_angle + deck_span * (index + 1) / deck_sections
		var color: Color = tread_colors[(index + 1) % tread_colors.size()].lightened(0.06)
		_section(surface, a, b, HEIGHT, INNER_RADIUS, OUTER_RADIUS + 0.11, color)
		_ramp_faces(faces, a, b, HEIGHT, HEIGHT, INNER_RADIUS, OUTER_RADIUS + 0.11)
		_deck_center(surface, faces, a, b, color)
	# Close the center without covering the final turn of the staircase.
	for index: int in 16:
		var a: float = exit_angle + deck_span + STAIR_OPENING * index / 16.0
		var b: float = exit_angle + deck_span + STAIR_OPENING * (index + 1) / 16.0
		_deck_center(surface, faces, a, b, tread_colors[index % tread_colors.size()])
	for index: int in 5:
		stations.append(global_position + _radial(exit_angle + 0.36 + float(index) * 0.38, 4.07, HEIGHT))
	# Keep the top landing clear and place ammunition on the wide side of the deck.
	supply = ArrowSupply.new()
	supply.name = "ArrowSupply"
	add_child(supply)
	supply.position = _radial(exit_angle + 0.98, 2.45, HEIGHT)
	var deck := MeshInstance3D.new()
	deck.mesh = surface.commit()
	deck.material_override = wood
	add_child(deck)
	var stair_body := StaticBody3D.new()
	stair_body.name = "WalkableSpiral"
	var stair_shape := ConcavePolygonShape3D.new()
	stair_shape.backface_collision = true
	stair_shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = stair_shape
	stair_body.add_child(collider)
	add_child(stair_body)
	_build_shell(entry_angle, stone)
	_build_rails(exit_angle, deck_span)

func _deck_center(surface: SurfaceTool, faces: PackedVector3Array, a: float, b: float, color: Color) -> void:
	var center := Vector3.UP * HEIGHT
	var edge_a: Vector3 = _radial(a, INNER_RADIUS, HEIGHT)
	var edge_b: Vector3 = _radial(b, INNER_RADIUS, HEIGHT)
	for point: Vector3 in [center, edge_a, edge_b]:
		surface.set_normal(Vector3.UP)
		surface.set_color(color)
		surface.add_vertex(point)
	faces.append_array(PackedVector3Array([center, edge_a, edge_b]))

func _tread(index: int) -> Vector2:
	if index <= LANDING_START:
		var progress: float = float(index) / LANDING_START
		return Vector2((TAU - LANDING_ARC) * progress, WALL_LEVEL * progress)
	if index <= LANDING_END:
		var progress: float = float(index - LANDING_START) / (LANDING_END - LANDING_START)
		return Vector2(TAU + lerpf(-LANDING_ARC, LANDING_ARC, progress), WALL_LEVEL)
	var progress: float = float(index - LANDING_END) / (TREAD_COUNT - LANDING_END)
	return Vector2(lerpf(TAU + LANDING_ARC, SWEEP, progress), lerpf(WALL_LEVEL, HEIGHT, progress))

func _inner_rail(surface: SurfaceTool, faces: PackedVector3Array, a: float, low: float, b: float, high: float) -> void:
	var rail_a: Vector3 = _radial(a, INNER_RADIUS + 0.08, low)
	var rail_b: Vector3 = _radial(b, INNER_RADIUS + 0.08, high)
	var top := Vector3.UP * 0.82
	var rail_width := Vector3.UP * 0.10
	var normal: Vector3 = _radial((a + b) * 0.5, 1.0, 0)
	var color := Color("62442d")
	_quad(surface, rail_a + top - rail_width, rail_b + top - rail_width, rail_b + top, rail_a + top, normal, color)
	var post := Vector3(-sin(a), 0, cos(a)) * 0.045
	_quad(surface, rail_a - post, rail_a + post, rail_a + post + top, rail_a - post + top, normal, color)
	faces.append_array(PackedVector3Array([rail_a, rail_b, rail_b + top, rail_a, rail_b + top, rail_a + top]))

func _build_shell(entry_angle: float, stone: Material) -> void:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var breaks: Array[float] = []
	for index: int in range(35):
		breaks.append(TAU * index / 34.0)
	# Angle offsets, bottom and top of the three openings.
	var doors: Array[Vector3] = [
		Vector3(0, 0, DOOR_HEIGHT),
		Vector3(PI / 4.0, WALL_LEVEL, WALL_LEVEL + DOOR_HEIGHT),
		Vector3(-PI / 4.0, WALL_LEVEL, WALL_LEVEL + DOOR_HEIGHT),
	]
	for door: Vector3 in doors:
		var half_angle: float = DOOR_HALF_ANGLE if door.y == 0 else WALL_DOOR_HALF_ANGLE
		breaks.append(fposmod(door.x - half_angle, TAU))
		breaks.append(fposmod(door.x + half_angle, TAU))
		for sign_value: float in [-1.0, 1.0]:
			var angle: float = entry_angle + door.x + half_angle * sign_value
			var inner: Vector3 = _radial(angle, INNER_WALL_RADIUS, door.y)
			var outer: Vector3 = _radial(angle, WALL_RADIUS, door.y)
			var lintel: Vector3 = Vector3.UP * (door.z - door.y)
			var tangent := Vector3(-sin(angle), 0, cos(angle))
			if sign_value > 0:
				_quad(surface, inner, outer, outer + lintel, inner + lintel, -tangent, Color.WHITE)
			else:
				_quad(surface, outer, inner, inner + lintel, outer + lintel, tangent, Color.WHITE)
	breaks.sort()
	for index: int in breaks.size() - 1:
		var a: float = breaks[index]
		var b: float = breaks[index + 1]
		var bottom: float = HEIGHT + 0.18
		var top: float = bottom
		for door: Vector3 in doors:
			var half_angle: float = DOOR_HALF_ANGLE if door.y == 0 else WALL_DOOR_HALF_ANGLE
			if absf(wrapf((a + b) * 0.5 - door.x, -PI, PI)) < half_angle:
				bottom = door.y
				top = door.z
				break
		if bottom > 0:
			_shell_section(surface, entry_angle + a, entry_angle + b, 0.0, bottom)
		if top < HEIGHT + 0.18:
			_shell_section(surface, entry_angle + a, entry_angle + b, top, HEIGHT + 0.18)

	var shell: ArrayMesh = surface.commit()
	var mesh := MeshInstance3D.new()
	mesh.mesh = shell
	mesh.material_override = stone
	var body := StaticBody3D.new()
	body.name = "TowerStoneShell"
	add_child(body)
	body.add_child(mesh)
	var shape: ConcavePolygonShape3D = shell.create_trimesh_shape()
	shape.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	var geometry := ArrayOccluder3D.new()
	var arrays: Array = shell.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices := PackedInt32Array()
	indices.resize(vertices.size())
	for index: int in vertices.size():
		indices[index] = index
	geometry.set_arrays(vertices, indices)
	var occluder := OccluderInstance3D.new()
	occluder.occluder = geometry
	body.add_child(occluder)

func _shell_section(surface: SurfaceTool, a: float, b: float, bottom: float, top: float) -> void:
	var outer_a: Vector3 = _radial(a, WALL_RADIUS, bottom)
	var outer_b: Vector3 = _radial(b, WALL_RADIUS, bottom)
	var inner_a: Vector3 = _radial(a, INNER_WALL_RADIUS, bottom)
	var inner_b: Vector3 = _radial(b, INNER_WALL_RADIUS, bottom)
	var height: Vector3 = Vector3.UP * (top - bottom)
	var outward: Vector3 = _radial((a + b) * 0.5, 1.0, 0)
	_quad(surface, outer_a, outer_b, outer_b + height, outer_a + height, outward, Color.WHITE)
	_quad(surface, inner_b, inner_a, inner_a + height, inner_b + height, -outward, Color.WHITE)
	_quad(surface, inner_a + height, outer_a + height, outer_b + height, inner_b + height, Vector3.UP, Color.WHITE)
	if bottom > 0.0:
		_quad(surface, inner_b, outer_b, outer_a, inner_a, Vector3.DOWN, Color.WHITE)

func _build_rails(exit_angle: float, deck_span: float) -> void:
	var wood := Visuals.material(Color("62442d"))
	var rail_body := StaticBody3D.new()
	rail_body.name = "WoodRailings"
	add_child(rail_body)
	const SECTIONS: int = 11
	for index: int in SECTIONS:
		var a: float = exit_angle + deck_span * index / SECTIONS
		var b: float = exit_angle + deck_span * (index + 1) / SECTIONS
		var from: Vector3 = _radial(a, OUTER_RADIUS + 0.02, HEIGHT + 0.72)
		var to: Vector3 = _radial(b, OUTER_RADIUS + 0.02, HEIGHT + 0.72)
		Visuals.rod(rail_body, from, to, 0.065, wood)
		Visuals.rod(rail_body, from - Vector3.UP * 0.72, from + Vector3.UP * 0.10, 0.081, wood)
		var shape := BoxShape3D.new()
		shape.size = Vector3(0.12, 0.85, from.distance_to(to))
		var collider := CollisionShape3D.new()
		collider.shape = shape
		rail_body.add_child(collider)
		collider.position = (from + to) * 0.5 - Vector3.UP * 0.32
		collider.basis = Basis.looking_at(to - from, Vector3.UP)

static func _radial(angle: float, radius: float, height: float) -> Vector3:
	return Vector3(cos(angle) * radius, height, sin(angle) * radius)

func _section(surface: SurfaceTool, a: float, b: float, height: float, inner: float, outer: float, color: Color) -> void:
	_quad(surface, _radial(a, inner, height), _radial(a, outer, height), _radial(b, outer, height), _radial(b, inner, height), Vector3.UP, color)

func _ramp_faces(faces: PackedVector3Array, a: float, b: float, low: float, high: float, inner: float, outer: float) -> void:
	var i0: Vector3 = _radial(a, inner, low)
	var o0: Vector3 = _radial(a, outer, low)
	var i1: Vector3 = _radial(b, inner, high)
	var o1: Vector3 = _radial(b, outer, high)
	faces.append_array(PackedVector3Array([i0, o0, o1, i0, o1, i1]))

func _quad(surface: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, normal: Vector3, color: Color) -> void:
	for point: Vector3 in [p0, p1, p2, p0, p2, p3]:
		surface.set_normal(normal)
		surface.set_color(color)
		surface.add_vertex(point)
