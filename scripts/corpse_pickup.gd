extends Area3D

const PICKUP_LAYER: int = 16
const KINDS: Array[String] = ["dagger", "longsword", "spear", "mace", "shield", "bow"]

var kind: String
var corpse: Node3D
var prop: Node3D
var claimed: bool = false

func setup(owner_corpse: Node3D, weapon: Node3D, item_kind: String) -> void:
	corpse = owner_corpse
	prop = weapon
	kind = item_kind
	add_to_group("corpse_loot")
	collision_layer = PICKUP_LAYER
	collision_mask = 0
	monitoring = false
	transform = Transform3D(prop.basis.orthonormalized(), prop.position)

	# Pickup targets follow the visual wrist, with no physical impact on corpses or arrows.
	var target := CollisionShape3D.new()
	if kind == "shield":
		var disc := CylinderShape3D.new()
		disc.radius = 0.34 * absf(prop.scale.x)
		disc.height = 0.19 * absf(prop.scale.z)
		target.shape = disc
		target.rotation.x = PI / 2.0
	else:
		var box := BoxShape3D.new()
		var size: Vector3
		var center_z: float
		match kind:
			"dagger":
				size = Vector3(0.25, 0.18, 0.87)
				center_z = -0.23
			"longsword":
				size = Vector3(0.29, 0.20, 1.37)
				center_z = -0.46
			"spear":
				size = Vector3(0.18, 0.18, 3.08)
				center_z = -0.82
			"mace":
				size = Vector3(0.33, 0.33, 1.13)
				center_z = -0.39
			_: # Bow
				size = Vector3(0.19, 1.15, 0.64)
				center_z = 0.25
		box.size = size * prop.scale.abs()
		target.shape = box
		target.position.z = center_z * prop.scale.z
	add_child(target)

func is_pickup_available() -> bool:
	return not claimed and is_instance_valid(prop) and prop.is_visible_in_tree()

func claim() -> bool:
	if not is_pickup_available():
		return false
	claimed = true
	collision_layer = 0
	prop.get_parent().remove_child(prop)
	prop.queue_free()
	return true
