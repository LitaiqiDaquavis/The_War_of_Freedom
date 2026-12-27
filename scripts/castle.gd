extends "res://scripts/battlefield.gd"

const STONE_SHADER = preload("res://shaders/castle_stone.gdshader")
const SpiralTower = preload("res://scripts/spiral_tower.gd")
const Mountain = preload("res://scripts/mountain.gd")
const SiegeLadder = preload("res://scripts/siege_ladder.gd")
const Combat = preload("res://scripts/combat.gd")
const FALL_LIMIT: float = Mountain.FALL_LIMIT
const KEEP_FLAG := Vector3(0, 0, -12)
const FIELD_FLAG := Vector3(0, Mountain.CAMP_HEIGHT, Mountain.CAMP_Z + 12.5)
const HALF_SIDE: float = 21.0
const CAMP_DISTANCE: float = 45.0
const WALL_LEVEL: float = SpiralTower.WALL_LEVEL
const WALL_STAIR_LENGTH: float = 13.5
const WALL_STAIR_FOOT_Z: float = 14.0
const STAIR_LANDING_RUN: float = 0.9
const GATE_IN := Vector3(0, 0, 16.5)
const GATE_OUT := Vector3(0, 0, 26.0)
const BACK_GATE_IN := Vector3(0, 0, -16.5)
const BACK_GATE_OUT := Vector3(0, 0, -26.0)
const LANES: Array[float] = [0.0, -0.95, 0.95, -1.9, 1.9, -2.85, 2.85]
const SPAWN_COLUMNS: Array[int] = [0, -1, 1, -2, 2]

var walls: Array[Rect2] = []
var stair_towers: Array[Node3D] = []
var ladders: Array[Node3D] = []
var wall_access: Array = []
var guards: Array[Node] = []
var routes := AStar3D.new()
var wall_routes := AStar3D.new()
var wall_exits: Array[int] = []
var tower_waypoints: Dictionary = {}
var wall_slots: Array = [[11, 12], [10, 11]]
var wall_random := RandomNumberGenerator.new()
var stone: Material
var trim: Material
var paving: Material
var wood: Material
var battlements: Array[Vector3] = []

func build() -> void:
	if _built:
		return
	_built = true
	wall_random.randomize()
	name = "Castle"
	stone = _stone_material(Color("837d72"), Color("4f4b44"), Vector2(1.53, 0.69))
	trim = _stone_material(Color("737167"), Color("514e47"), Vector2(1.23, 0.58))
	paving = _stone_material(Color("938775"), Color("655e51"), Vector2(1.24, 0.88))
	wood = _plain_material(Color("493329"))
	var mountain := Mountain.new()
	add_child(mountain)
	mountain.build()
	_build_castle()
	_build_ladders()
	_build_routes()
	_build_wall_routes()
	_make_flag("BlueFlag", KEEP_FLAG, Color("1e59dc"), 0.26)
	_make_flag("RedFlag", FIELD_FLAG, Color("de272f"), -0.44)

func get_spawn_transform(team_id: int, slot: int) -> Transform3D:
	var blue: bool = team_id == 0
	var row: int = floori(slot / 5.0)
	var side: float = -1.0 if blue else 1.0
	var distance: float = CAMP_DISTANCE if blue else Mountain.CAMP_Z
	var height: float = 0.0 if blue else Mountain.CAMP_HEIGHT
	var point := Vector3(SPAWN_COLUMNS[slot % 5] * 3.0, height + 0.1, side * (distance + row * 2.25))
	var toward_gate := Vector3(-point.x * 0.18, 0, side * HALF_SIDE - point.z).normalized()
	return Transform3D(Basis.looking_at(toward_gate, Vector3.UP), point)

func _build_castle() -> void:
	_build_gate(HALF_SIDE)
	_build_gate(-HALF_SIDE)
	_block("CourtyardPaving", Vector3(42.0, 0.035, 42.0), Vector3(0, 0.003, 0), paving)
	for side: float in [-1.0, 1.0]:
		var axis: float = side * HALF_SIDE
		_curtain(Vector3(axis, 0, 0), HALF_SIDE * 2.0 - 9.0, true)
		_wall_deck(Vector3(axis, WALL_LEVEL, 0), HALF_SIDE * 2.0 - 7.6, true)
		var exit_z: float = side * (WALL_STAIR_FOOT_Z - WALL_STAIR_LENGTH - STAIR_LANDING_RUN)
		var rail_end: float = HALF_SIDE - 3.8
		var rail_x: float = axis - side * 1.45
		for segment: Vector2 in [Vector2(-rail_end, exit_z - 1.45), Vector2(exit_z + 1.45, rail_end)]:
			_wall_rail(Vector3(rail_x, WALL_LEVEL, (segment.x + segment.y) * 0.5), segment.y - segment.x, true)
		_build_wall_stairs(side)
		var road_end: float = 54.45 if side < 0 else Mountain.CREST_Z
		_block("GateRoad", Vector3(8.6, 0.026, road_end - 19.0), Vector3(0, 0.001, side * (road_end + 19.0) * 0.5), paving)
		for x: float in [-HALF_SIDE, HALF_SIDE]:
			var tower := SpiralTower.new()
			tower.name = "CornerTower%d" % (stair_towers.size() + 1)
			add_child(tower)
			tower.position = Vector3(x, 0, axis)
			tower.build(-tower.position.normalized(), stone)
			stair_towers.append(tower)
	_build_battlements()

func _build_ladders() -> void:
	for side: float in [-1.0, 1.0]:
		for offset: float in [-7.7, 7.7]:
			_add_ladder(Vector3(side * 25.65, 0.08, offset), Vector3(side * 21.08, WALL_LEVEL, offset))
	for offset: float in [-11.7, 11.7]:
		_add_ladder(Vector3(offset, 0.08, 25.65), Vector3(offset, WALL_LEVEL, 21.08))

func _add_ladder(base: Vector3, landing: Vector3) -> void:
	var ladder := SiegeLadder.new()
	ladder.name = "SiegeLadder%d" % (ladders.size() + 1)
	add_child(ladder)
	ladder.build(base, landing)
	ladders.append(ladder)

func assault_ladder(team: int, slot: int) -> Node3D:
	var index: int = slot - (1 if team == 0 else 0)
	if index == 12:
		return ladders[3 if team == 0 else 4]
	if index == 13:
		return ladders[0 if team == 0 else 5]
	return null

func ladder_to_defend(actor: Node) -> Node3D:
	for ladder: Node3D in ladders:
		if ladder.raised and Combat.alive(ladder.climber) and ladder.climber.team_id != actor.team_id and ladder.interaction_distance(actor) <= SiegeLadder.USE_DISTANCE:
			return ladder
	return null

func _build_gate(z: float) -> void:
	var outward: float = signf(z)
	for side: float in [-1.0, 1.0]:
		_curtain(Vector3(side * 10.6, 0, z), 11.8, false)
		var pier := Vector3(side * 4.8, 0, z)
		_block("GatePier", Vector3(1.45, WALL_LEVEL - 0.18, 2.65), pier + Vector3.UP * (WALL_LEVEL - 0.18) * 0.5, trim, true)
	_block("GateLintel", Vector3(9.1, 1.43, 2.7), Vector3(0, WALL_LEVEL - 0.89, z), stone, true)
	for index: int in 13:
		var angle: float = PI * index / 12.0
		var x: float = cos(angle) * 4.3
		var y: float = 2.85 + sin(angle) * 1.66
		for offset: float in [-1.40, 1.40]:
			var arch: MeshInstance3D = _block("ArchStone", Vector3(0.94, 0.55, 0.25), Vector3(x, y, z + offset), trim)
			arch.rotation.z = atan2(1.66 * cos(angle), -4.3 * sin(angle))
	for x: float in [-3.5, -1.15, 1.15, 3.5]:
		battlements.append(Vector3(x, WALL_LEVEL + 0.43, z + outward * 1.12))
	_wall_deck(Vector3(0, WALL_LEVEL, z), HALF_SIDE * 2.0 - 7.6, false)
	_wall_rail(Vector3(0, WALL_LEVEL, z - outward * 1.45), 33.8, false)

func _curtain(base: Vector3, length: float, vertical: bool) -> void:
	var height: float = WALL_LEVEL - 0.18
	var size := Vector3(2.23, height, length) if vertical else Vector3(length, height, 2.23)
	_block("CurtainWall", size, base + Vector3.UP * height * 0.5, stone, true)
	var outward: float = signf(base.x if vertical else base.z)
	for index: int in floori(length / 2.2):
		var offset: float = (index - (floori(length / 2.2) - 1) * 0.5) * 2.2
		var local := Vector3(outward * 1.13, WALL_LEVEL + 0.43, offset) if vertical else Vector3(offset, WALL_LEVEL + 0.43, outward * 1.13)
		battlements.append(base + local)

func _wall_deck(at: Vector3, length: float, vertical: bool) -> void:
	const WIDTH: float = 2.9
	var body := StaticBody3D.new()
	body.name = "WallWalk"
	add_child(body, true)
	body.position = at - Vector3.UP * 0.12
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(WIDTH, 0.24, length) if vertical else Vector3(length, 0.24, WIDTH)
	collider.shape = shape
	body.add_child(collider)
	# Split the plank mesh into short batches so hidden wall sections can be culled.
	var batches: int = ceili(length / 8.0)
	var batch_length: float = length / batches
	var plank_count: int = ceili(batch_length / 0.48)
	var plank_step: float = batch_length / plank_count
	var plank := BoxMesh.new()
	plank.size = Vector3(WIDTH, 0.24, plank_step - 0.013) if vertical else Vector3(plank_step - 0.013, 0.24, WIDTH)
	plank.material = wood
	for batch: int in batches:
		var tiles := MultiMesh.new()
		tiles.transform_format = MultiMesh.TRANSFORM_3D
		tiles.use_colors = true
		tiles.mesh = plank
		tiles.instance_count = plank_count
		for index: int in plank_count:
			var offset: float = -batch_length * 0.5 + (index + 0.5) * plank_step
			tiles.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3(0, 0, offset) if vertical else Vector3(offset, 0, 0)))
			tiles.set_instance_color(index, Color.WHITE.darkened(0.08 * ((index + batch) % 3)))
		var group := MultiMeshInstance3D.new()
		group.multimesh = tiles
		body.add_child(group)
		var offset: float = -length * 0.5 + (batch + 0.5) * batch_length
		group.position = Vector3(0, -0.012, offset) if vertical else Vector3(offset, -0.012, 0)

func _wall_rail(at: Vector3, length: float, vertical: bool) -> void:
	var along: Vector3 = Vector3.BACK if vertical else Vector3.RIGHT
	var rail: MeshInstance3D = _block("WallRail", Vector3(0.13, 0.12, length) if vertical else Vector3(length, 0.12, 0.13), at + Vector3.UP * 0.85, wood, true, false)
	var rail_shape: CollisionShape3D = rail.get_parent().get_child(1)
	rail_shape.shape.size.y = 0.88
	rail_shape.position.y = -0.37
	for index: int in ceili(length / 2.3) + 1:
		var offset: float = minf(index * 2.3, length) - length * 0.5
		_block("RailPost", Vector3(0.16, 0.91, 0.16), at + along * offset + Vector3.UP * 0.46, wood)

func _build_wall_stairs(side: float) -> void:
	const STEP_COUNT: int = 32
	var ascent: float = -side
	var low := Vector3(side * 18.0, 0, side * WALL_STAIR_FOOT_Z)
	var high := Vector3(low.x, WALL_LEVEL, low.z + ascent * WALL_STAIR_LENGTH)
	var ramp := StaticBody3D.new()
	ramp.name = "WallStairRamp"
	add_child(ramp, true)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.75, 0.2, low.distance_to(high))
	collider.shape = shape
	ramp.add_child(collider)
	collider.basis = Basis.looking_at(high - low)
	collider.position = (high + low) * 0.5 - collider.basis.y * 0.1
	for index: int in STEP_COUNT:
		var step: Vector3 = low.lerp(high, float(index) / STEP_COUNT)
		_block("WallStairTread", Vector3(2.75, WALL_LEVEL / STEP_COUNT + 0.045, WALL_STAIR_LENGTH / STEP_COUNT), step + Vector3(0, -0.10, ascent * WALL_STAIR_LENGTH / STEP_COUNT * 0.5), wood)
	var bridge := Vector3(side * 19.5, WALL_LEVEL, high.z + ascent * 1.30)
	var landing: MeshInstance3D = _block("WallStairLanding", Vector3(4.0, 0.25, 2.6), bridge - Vector3.UP * 0.125, wood, true, false)
	landing.position.y -= 0.026
	var path: Array[Vector3] = [low - Vector3.BACK * ascent * 1.25, low]
	for index: int in range(1, 11):
		path.append(low.lerp(high, index / 10.0))
	path.append(high + Vector3.BACK * ascent * STAIR_LANDING_RUN)
	path.append(Vector3(side * HALF_SIDE, WALL_LEVEL, high.z + ascent * STAIR_LANDING_RUN))
	wall_access.append(path)

func _block(label: String, size: Vector3, at: Vector3, material: Material, solid: bool = false, occludes: bool = true) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	box.material = material
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	if not solid:
		mesh.name = label
		add_child(mesh, true)
		mesh.position = at
		return mesh
	var body := StaticBody3D.new()
	body.name = label
	add_child(body, true)
	body.position = at
	body.add_child(mesh)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	if occludes:
		var occluder := OccluderInstance3D.new()
		var volume := BoxOccluder3D.new()
		volume.size = size - Vector3.ONE * 0.04
		occluder.occluder = volume
		body.add_child(occluder)
	if at.y - size.y * 0.5 < 1.2:
		var extent := Vector2(size.x, size.z)
		walls.append(Rect2(Vector2(at.x, at.z) - extent * 0.5, extent).grow(0.72))
	return mesh

func _build_battlements() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(1.02, 0.92, 0.82)
	box.material = trim
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.mesh = box
	mesh.instance_count = battlements.size()
	for index: int in battlements.size():
		mesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, battlements[index]))
	var group := MultiMeshInstance3D.new()
	group.name = "Battlements"
	group.multimesh = mesh
	add_child(group)

func _stone_material(color: Color, mortar: Color, size: Vector2) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = STONE_SHADER
	material.set_shader_parameter("stone_color", color)
	material.set_shader_parameter("mortar_color", mortar)
	material.set_shader_parameter("block_size", size)
	return material

func _plain_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.94
	return material

func _build_routes() -> void:
	var points: Array[Vector3] = [
		GATE_IN, GATE_OUT, BACK_GATE_IN, BACK_GATE_OUT,
		Vector3(-29, 0, 28), Vector3(29, 0, 28), Vector3(-29, 0, -28), Vector3(29, 0, -28),
		Vector3(-9, 0, 12), Vector3(9, 0, 12), Vector3(-9, 0, -12), Vector3(9, 0, -12),
		Vector3(0, 0, 3), Vector3(0, 0, -3),
		Vector3(-27, 0, -16), Vector3(-27, 0, 16), Vector3(27, 0, -16), Vector3(27, 0, 16),
	]
	for tower: Node3D in stair_towers:
		points.append(tower.approach)
	for path: Array in wall_access:
		points.append(path.front())
	for index: int in points.size():
		routes.add_point(index, points[index])
		for previous: int in range(index):
			if _clear_segment(points[index], points[previous]):
				routes.connect_points(index, previous)

func archer_tower(team: int, slot: int) -> Node3D:
	var index: int = slot - (1 if team == 0 else 0)
	return stair_towers[team * 2 + index % 2] if index >= 0 and index < 4 else null

func tower_available(tower: Node3D, actor: Node) -> bool:
	var occupants: int = 0
	for soldier: Node in guards:
		if soldier != actor and not soldier.defeated and (soldier.current_tower == tower or soldier.tower_destination == tower):
			occupants += 1
	return occupants < 2

func stocked_tower(origin: Vector3, actor: Node = null) -> Node3D:
	var best: Node3D
	var best_distance: float = INF
	for tower: Node3D in stair_towers:
		if not tower.supply.is_stocked() or (is_instance_valid(actor) and not tower_available(tower, actor)):
			continue
		var distance: float = origin.distance_squared_to(tower.supply.global_position)
		if distance < best_distance:
			best = tower
			best_distance = distance
	return best

func wall_walk_axis(point: Vector3) -> Vector3:
	if absf(point.y - WALL_LEVEL) > 0.68:
		return Vector3.ZERO
	var half_length: float = HALF_SIDE - 3.75
	if absf(absf(point.x) - HALF_SIDE) <= 1.58 and absf(point.z) <= half_length:
		return Vector3.BACK
	if absf(absf(point.z) - HALF_SIDE) <= 1.58 and absf(point.x) <= half_length:
		return Vector3.RIGHT
	return Vector3.ZERO

func shares_wall_walk(origin: Vector3, destination: Vector3, axis: Vector3) -> bool:
	if axis.is_zero_approx() or axis != wall_walk_axis(destination):
		return false
	return origin.x * destination.x > 0 if axis == Vector3.BACK else origin.z * destination.z > 0

func randomize_wall_posts() -> void:
	for team: int in 2:
		var slots: Array[int] = []
		for index: int in range(10, 19 if team == 0 else 20):
			# Leave the designated assault ladder crews on their own assignment.
			if index not in [12, 13]:
				slots.append(index + (1 if team == 0 else 0))
		var first: int = slots.pop_at(wall_random.randi_range(0, slots.size() - 1))
		wall_slots[team] = [first, slots[wall_random.randi_range(0, slots.size() - 1)]]

func _build_wall_routes() -> void:
	for tower: Node3D in stair_towers:
		var ids: Array[int] = []
		for point: Vector3 in tower.route:
			if point.y < WALL_LEVEL - 0.05:
				continue
			var waypoint: int = _add_wall_waypoint(point)
			if not ids.is_empty():
				wall_routes.connect_points(ids.back(), waypoint)
			ids.append(waypoint)
		tower_waypoints[tower] = ids
		var inward: Vector3 = -tower.position.normalized()
		for side: float in [-1.0, 1.0]:
			var door_direction: Vector3 = inward.rotated(Vector3.UP, side * PI / 4.0)
			var doorway: Vector3 = tower.position + Vector3.UP * WALL_LEVEL
			var inside: int = _add_wall_waypoint(doorway + door_direction * 3.35)
			var outside: int = _add_wall_waypoint(doorway + door_direction * 5.7)
			wall_routes.connect_points(_nearest_wall_waypoint(ids, wall_routes.get_point_position(inside)), inside)
			wall_routes.connect_points(inside, outside)
			var wall: Vector3 = wall_routes.get_point_position(outside)
			for other: int in wall_exits:
				if shares_wall_walk(wall, wall_routes.get_point_position(other), wall_walk_axis(wall)):
					wall_routes.connect_points(outside, other)
			wall_exits.append(outside)
			ids.append(inside)

func _add_wall_waypoint(point: Vector3) -> int:
	var id: int = wall_routes.get_available_point_id()
	wall_routes.add_point(id, point)
	return id

func _nearest_wall_waypoint(ids: Array, point: Vector3) -> int:
	var nearest: int = -1
	var shortest: float = INF
	for id: int in ids:
		var offset: Vector3 = point - wall_routes.get_point_position(id)
		offset.y *= 2.5
		var distance: float = offset.length_squared()
		if distance < shortest:
			shortest = distance
			nearest = id
	return nearest

func _elevated_tower(point: Vector3) -> Node3D:
	if point.y < WALL_LEVEL - 0.60:
		return null
	for tower: Node3D in stair_towers:
		if Vector2(point.x - tower.position.x, point.z - tower.position.z).length_squared() < 5.45 * 5.45:
			return tower
	return null

func on_elevated_walk(point: Vector3) -> bool:
	return not wall_walk_axis(point).is_zero_approx() or is_instance_valid(_elevated_tower(point))

func _wall_route_entries(point: Vector3) -> Array[int]:
	var axis: Vector3 = wall_walk_axis(point)
	if not axis.is_zero_approx():
		var matching: Array[int] = []
		for id: int in wall_exits:
			if shares_wall_walk(point, wall_routes.get_point_position(id), axis):
				matching.append(id)
		return matching
	var tower: Node3D = _elevated_tower(point)
	return tower_waypoints[tower] if is_instance_valid(tower) else []

func elevated_route(origin: Vector3, destination: Vector3) -> PackedVector3Array:
	if shares_wall_walk(origin, destination, wall_walk_axis(origin)):
		return PackedVector3Array([destination])
	var starts: Array[int] = _wall_route_entries(origin)
	var ends: Array[int] = _wall_route_entries(destination)
	if starts.is_empty() or ends.is_empty():
		return PackedVector3Array()
	# A fighter inside a tower must join its nearest stair or landing.
	if wall_walk_axis(origin).is_zero_approx():
		starts = [_nearest_wall_waypoint(starts, origin)]
	if wall_walk_axis(destination).is_zero_approx():
		ends = [_nearest_wall_waypoint(ends, destination)]
	var best := PackedVector3Array()
	var shortest: float = INF
	for start: int in starts:
		for finish: int in ends:
			var path: PackedVector3Array = wall_routes.get_point_path(start, finish)
			if path.is_empty():
				continue
			var length: float = origin.distance_to(path[0]) + path[-1].distance_to(destination)
			for index: int in range(1, path.size()):
				length += path[index - 1].distance_to(path[index])
			if length < shortest:
				shortest = length
				best = path
	if not best.is_empty():
		best.append(destination)
	return best

func wall_post(team: int, slot: int) -> Vector3:
	var index: int = wall_slots[team].find(slot)
	if index < 0:
		return Vector3.ZERO
	var side: float = -1.0 if team == 0 else 1.0
	return Vector3(side * (HALF_SIDE - 0.62 + 1.24 * index), WALL_LEVEL, side * (7.5 + index * 3.5))

func battle_goal(team: int, slot: int) -> Vector3:
	return Vector3(LANES[slot % LANES.size()] * 2.5, 0, (5.0 if team == 0 else -5.0))

func reset_supplies() -> void:
	for tower: Node3D in stair_towers:
		tower.supply.reset_supply()
	for ladder: Node3D in ladders:
		ladder.reset_ladder()

func get_travel_target(origin: Vector3, destination: Vector3, slot: int) -> Vector3:
	# Stay on a walkable lane while crossing between the lower camp and the summit.
	var approach_lane: float = LANES[slot % LANES.size()] * 1.75
	var crest := Vector3(approach_lane, 0, Mountain.CREST_Z - 1.8)
	if origin.z > Mountain.CREST_Z and destination.z <= Mountain.CREST_Z:
		return crest
	if destination.z > Mountain.CREST_Z and origin.z < crest.z - 0.8:
		destination = crest
	# The route graph connects both gates, the courtyard, and the outer corners.
	if _clear_segment(origin, destination):
		return destination
	var start_id: int = routes.get_available_point_id()
	routes.add_point(start_id, Vector3(origin.x, 0, origin.z))
	var finish_id: int = routes.get_available_point_id()
	routes.add_point(finish_id, Vector3(destination.x, 0, destination.z))
	for id: int in routes.get_point_ids():
		if id == start_id or id == finish_id:
			continue
		var waypoint: Vector3 = routes.get_point_position(id)
		if _clear_segment(origin, waypoint):
			routes.connect_points(start_id, id)
		if _clear_segment(waypoint, destination):
			routes.connect_points(id, finish_id)
	var path: PackedInt64Array = routes.get_id_path(start_id, finish_id)
	routes.remove_point(start_id)
	routes.remove_point(finish_id)
	for index: int in range(1, path.size() - 1):
		var id: int = path[index]
		var waypoint: Vector3 = routes.get_point_position(id)
		if id < 4:
			var lane: Vector3 = waypoint + Vector3.RIGHT * LANES[slot % LANES.size()]
			if _clear_segment(origin, lane):
				waypoint = lane
		if Vector2(waypoint.x - origin.x, waypoint.z - origin.z).length_squared() > 0.80:
			return Vector3(waypoint.x, origin.y, waypoint.z)
	# Outside the route graph, steer toward a visible connection instead of a wall.
	var best: Vector3 = origin
	var best_distance: float = INF
	for id: int in routes.get_point_ids():
		var point: Vector3 = routes.get_point_position(id)
		if origin.distance_squared_to(point) > 1.0 and _clear_segment(origin, point):
			var distance: float = point.distance_squared_to(destination)
			if distance < best_distance:
				best = point
				best_distance = distance
	return best

func _clear_segment(origin: Vector3, destination: Vector3) -> bool:
	var a := Vector2(origin.x, origin.z)
	var b := Vector2(destination.x, destination.z)
	var bounds := Rect2(a, Vector2.ZERO).expand(b)
	for wall: Rect2 in walls:
		if not bounds.intersects(wall, true):
			continue
		if wall.has_point(a) or wall.has_point(b):
			return false
		var top_right := Vector2(wall.end.x, wall.position.y)
		var bottom_left := Vector2(wall.position.x, wall.end.y)
		if Geometry2D.segment_intersects_segment(a, b, wall.position, top_right) != null 			or Geometry2D.segment_intersects_segment(a, b, top_right, wall.end) != null 			or Geometry2D.segment_intersects_segment(a, b, wall.end, bottom_left) != null 			or Geometry2D.segment_intersects_segment(a, b, bottom_left, wall.position) != null:
			return false
	var tower_clearance: float = SpiralTower.WALL_RADIUS + 0.46
	for tower: Node3D in stair_towers:
		var center := Vector2(tower.position.x, tower.position.z)
		var nearest := Geometry2D.get_closest_point_to_segment(center, a, b)
		if center.distance_squared_to(nearest) < tower_clearance * tower_clearance:
			return false
	return true
