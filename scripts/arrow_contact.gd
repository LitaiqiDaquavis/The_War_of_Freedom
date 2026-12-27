extends RefCounted

# Approximate the visible armor in each animated bone's local space. The
# character's movement capsule only supplies candidates for this narrower test.
const ACTOR_LAYER: int = 128
const BODY := {
	"Upper": AABB(Vector3(-0.30, -0.05, -0.21), Vector3(0.60, 0.66, 0.42)),
	"Upper/Helmet": AABB(Vector3(-0.185, -0.218, -0.18), Vector3(0.37, 0.436, 0.36)),
	"LeftLeg": AABB(Vector3(-0.12, -0.39, -0.13), Vector3(0.24, 0.43, 0.26)),
	"RightLeg": AABB(Vector3(-0.12, -0.39, -0.13), Vector3(0.24, 0.43, 0.26)),
	"LeftLeg/Knee": AABB(Vector3(-0.12, -0.44, -0.27), Vector3(0.24, 0.51, 0.41)),
	"RightLeg/Knee": AABB(Vector3(-0.12, -0.44, -0.27), Vector3(0.24, 0.51, 0.41)),
	"Upper/LeftArm/Sleeve": AABB(Vector3(-0.105, -0.38, -0.105), Vector3(0.21, 0.43, 0.21)),
	"Upper/RightArm/Sleeve": AABB(Vector3(-0.105, -0.38, -0.105), Vector3(0.21, 0.43, 0.21)),
	"Upper/LeftArm/Bracer": AABB(Vector3(-0.11, -0.12, -0.11), Vector3(0.22, 0.24, 0.22)),
	"Upper/RightArm/Bracer": AABB(Vector3(-0.11, -0.12, -0.11), Vector3(0.22, 0.24, 0.22)),
	"Upper/LeftArm/Palm": AABB(Vector3(-0.11, -0.10, -0.10), Vector3(0.22, 0.20, 0.20)),
	"Upper/RightArm/Palm": AABB(Vector3(-0.11, -0.10, -0.10), Vector3(0.22, 0.20, 0.20)),
}

static func add_broad_phase(actor: Node3D) -> void:
	var area := Area3D.new()
	area.name = "ArrowTarget"
	area.position.y = 0.98
	area.collision_layer = ACTOR_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = false
	var collision := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 1.30
	collision.shape = shape
	area.add_child(collision)
	actor.add_child(area)

static func body_contact(model: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	var closest: float = INF
	var contact: Dictionary = {}
	for path: String in BODY:
		var part: Node3D = model.get_node(path)
		var bounds: AABB = part.get_aabb() if part is MeshInstance3D else BODY[path]
		var local_from: Vector3 = part.to_local(from)
		var point: Variant = local_from if bounds.has_point(local_from) else bounds.intersects_segment(local_from, part.to_local(to))
		if point == null:
			continue
		var world_point: Vector3 = part.to_global(point)
		var distance: float = from.distance_squared_to(world_point)
		if distance < closest:
			closest = distance
			contact = {"position": world_point, "anchor": part}
	return contact

static func shield_contact(shield: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	var local_from: Vector3 = shield.to_local(from)
	var local_to: Vector3 = shield.to_local(to)
	var step: Vector3 = local_to - local_from
	if absf(step.z) < 0.00001:
		return {}
	var t: float = (-0.07 - local_from.z) / step.z
	var rim: Vector3 = local_from + step * t
	if t < 0 or t > 1 or Vector2(rim.x, rim.y).length_squared() > 0.32 * 0.32:
		return {}
	return {"position": shield.to_global(rim), "anchor": shield}

static func shield_surface(shield: Node3D, point: Vector3) -> Vector3:
	var local: Vector3 = shield.to_local(point)
	var rim: Vector2 = Vector2(local.x, local.y).limit_length(0.30)
	return shield.to_global(Vector3(rim.x, rim.y, -0.07))
