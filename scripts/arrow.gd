extends Node3D

const Combat = preload("res://scripts/combat.gd")
const Visuals = preload("res://scripts/visuals.gd")
const ReplayPose = preload("res://scripts/replay_pose.gd")
const ArrowContact = preload("res://scripts/arrow_contact.gd")
const ArrowTrail = preload("res://scripts/arrow_trail.gd")
const STUCK_LIFETIME: float = 10.0

var damage_source: Dictionary = {}
var velocity: Vector3
var exclusions: Array[RID] = []
var lifetime: float = 0.0
var shooter: Node
var projectile_kind: String = "arrow"
var shot_pose: Dictionary = {}
var replay_points := PackedVector3Array()
var replay_frames := PackedInt64Array()
var trail: MeshInstance3D
var mesh_root: Node3D
var launched_from_bow: bool = false
var nocked_pose := Transform3D.IDENTITY
var stuck: bool = false
var stuck_age: float = 0.0
var attachment: Node3D
var attachment_offset: Transform3D
var attachment_model: Node3D
var attachment_actor: Node3D
var view_shield: Node3D
var attachment_corpse: bool = false
var sticks_to_entity: bool = false

func _ready() -> void:
	damage_source = Combat.damage_source(shooter, projectile_kind)
	process_mode = Node.PROCESS_MODE_PAUSABLE
	process_priority = 20
	add_to_group("projectiles")
	add_to_group("throwing_knives" if projectile_kind == "throwing_knife" else "arrows")
	mesh_root = Visuals.weapon(projectile_kind)
	add_child(mesh_root)
	if projectile_kind == "arrow":
		mesh_root.position = -Visuals.ARROW_TIP
		trail = ArrowTrail.new()
		add_child(trail)
	set_process(false)

func release_from(nocked: Node3D, launch_velocity: Vector3) -> void:
	launched_from_bow = true
	nocked_pose = nocked.global_transform
	global_position = nocked_pose * Visuals.ARROW_TIP
	velocity = launch_velocity
	mesh_root.global_transform = nocked_pose
	_record_launch()
	nocked.hide()
	trail.sample(nocked_pose * Visuals.ARROW_TAIL)

func _record_launch() -> void:
	var viewer: Node = get_tree().get_first_node_in_group("death_replay_subject")
	if projectile_kind != "arrow" or not is_instance_valid(shooter) or not is_instance_valid(viewer):
		return
	shot_pose = ReplayPose.capture(shooter)
	if not replay_points.is_empty():
		return
	_record_point(global_position)

func _record_point(point: Vector3) -> void:
	if shot_pose.is_empty():
		return
	replay_points.append(point)
	replay_frames.append(Engine.get_physics_frames())

func _physics_process(delta: float) -> void:
	var just_launched: bool = launched_from_bow and lifetime == 0
	lifetime += delta
	if lifetime > 8:
		queue_free()
		return
	velocity.y -= 9.8 * delta
	var from: Vector3 = global_position
	var next_position: Vector3 = from + velocity * delta
	var travel: Vector3 = velocity.normalized()
	var hit: Dictionary = {}
	if just_launched:
		# The visible shaft may already reach nearby cover at full draw.
		hit = _collision(nocked_pose * Visuals.ARROW_TAIL, from, travel)
	if hit.is_empty():
		hit = _collision(from, next_position, travel)
	if hit.is_empty():
		global_position = next_position
		_record_point(next_position)
		look_at(stable_look_target(global_position, travel))
		if projectile_kind == "arrow":
			if launched_from_bow and lifetime - delta < Visuals.ARROW_RELEASE_BLEND:
				if lifetime < Visuals.ARROW_RELEASE_BLEND:
					mesh_root.global_transform = Visuals.arrow_flight_pose(global_position, travel, nocked_pose.basis, lifetime)
				else:
					mesh_root.transform = Transform3D(Basis.IDENTITY, -Visuals.ARROW_TIP)
			trail.sample(mesh_root.to_global(Visuals.ARROW_TAIL))
		return
	_impact(hit, travel)

func _collision(from: Vector3, to: Vector3, travel: Vector3) -> Dictionary:
	var is_arrow: bool = projectile_kind == "arrow"
	var mask: int = 13 | ArrowContact.ACTOR_LAYER if is_arrow else 7
	var query := PhysicsRayQueryParameters3D.create(from, to, mask, exclusions)
	query.collide_with_areas = is_arrow
	query.hit_from_inside = is_arrow
	var space := get_world_3d().direct_space_state
	var ignored: Array[RID] = exclusions.duplicate()
	var closest: Dictionary = {}
	var distance: float = INF
	while true:
		query.exclude = ignored
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			return closest
		if not is_arrow or not hit.collider is Area3D:
			return hit if from.distance_squared_to(hit.position) < distance else closest
		ignored.append(hit.rid)
		var actor: Node3D = hit.collider.get_parent()
		if actor == shooter or not Combat.alive(actor) or actor.get_rid() in exclusions:
			continue
		var contact: Dictionary = ArrowContact.body_contact(actor.projectile_model(), from, to)
		var shield: Node3D = actor.projectile_shield(travel)
		if is_instance_valid(shield):
			var shield_hit: Dictionary = ArrowContact.shield_contact(shield, from, to)
			if not shield_hit.is_empty() and (contact.is_empty() or from.distance_squared_to(shield_hit.position) < from.distance_squared_to(contact.position)):
				contact = shield_hit
			elif not contact.is_empty():
				contact = {"position": ArrowContact.shield_surface(shield, contact.position), "anchor": shield}
		if not contact.is_empty():
			var step: float = from.distance_squared_to(contact.position)
			if step < distance:
				closest = {"collider": actor, "position": contact.position, "anchor": contact.anchor, "shield": shield}
				distance = step
	return closest

func _impact(hit: Dictionary, travel: Vector3) -> void:
	var target: Node3D = hit.collider
	if target is RigidBody3D and not target.is_in_group("corpse_parts"):
		target.apply_impulse(travel * 3.0, hit.position - target.global_position)
	if target.has_method("take_hit"):
		var applied: bool = true
		if target.has_method("take_projectile_contact"):
			var trace: Dictionary = {}
			if not shot_pose.is_empty():
				_record_point(hit.position)
				trace = {"shooter": shot_pose, "points": replay_points, "frames": replay_frames, "flight": lifetime, "nocked_pose": nocked_pose}
			applied = target.take_projectile_contact(hit.position, travel, projectile_kind, shooter, trace, damage_source)
		elif target.has_method("take_projectile_hit"):
			applied = target.take_projectile_hit(hit.position, travel, projectile_kind, shooter, damage_source)
		else:
			target.take_hit(hit.position, travel)
		if applied and is_instance_valid(shooter) and shooter.has_signal("hit_confirmed"):
			shooter.last_hit_critical = false
			shooter.hit_confirmed.emit()
	if projectile_kind != "arrow":
		queue_free()
		return
	global_position = hit.position
	look_at(stable_look_target(global_position, travel))
	mesh_root.transform = Transform3D(Basis.IDENTITY, -Visuals.ARROW_TIP)
	var part: Node3D = hit.get("anchor", target)
	if target.has_method("projectile_model"):
		attachment_actor = target
		attachment_model = target.projectile_model()
		if part == hit.get("shield") and target.has_method("projectile_view_shield"):
			view_shield = target.projectile_view_shield()
		_embed(part, true)
		var corpse: Node3D = target.get("ragdoll")
		if is_instance_valid(corpse):
			transfer_to_corpse(attachment_model, corpse.model)
	else:
		if target.is_in_group("thrown_items") and target.get("kind") == "shield":
			part = target.get_child(0)
		_embed(part, target.is_in_group("corpse_parts"))

func _embed(part: Node3D, persistent: bool) -> void:
	stuck = true
	attachment = part
	attachment_offset = part.global_transform.affine_inverse() * global_transform
	sticks_to_entity = persistent
	remove_from_group("arrows")
	add_to_group("embedded_arrows")
	set_physics_process(false)
	set_process(true)
	if is_instance_valid(trail):
		trail.hide()

func transfer_to_corpse(source: Node3D, corpse: Node3D) -> void:
	if attachment_model != source or not is_instance_valid(attachment) or not source.is_ancestor_of(attachment):
		return
	var part: Node3D = corpse.get_node_or_null(source.get_path_to(attachment))
	if is_instance_valid(part):
		attachment = part
		attachment_model = corpse
		attachment_actor = null
		attachment_corpse = true
		view_shield = null

func transfer_shield(shield: Node3D, next_shield: Node3D, holder: Node3D = null) -> void:
	if attachment != shield:
		return
	attachment = next_shield
	attachment_actor = holder
	attachment_model = holder.projectile_model() if is_instance_valid(holder) else null
	view_shield = holder.projectile_view_shield() if is_instance_valid(holder) else null
	attachment_corpse = false
	sticks_to_entity = is_instance_valid(holder)
	stuck_age = 0

func _process(delta: float) -> void:
	stuck_age += delta / maxf(Engine.time_scale, 0.001)
	if not is_instance_valid(attachment) or not attachment.is_inside_tree() or (not sticks_to_entity and stuck_age >= STUCK_LIFETIME):
		queue_free()
		return
	var shown_part: Node3D = attachment
	if is_instance_valid(view_shield) and is_instance_valid(attachment_actor) and not attachment_actor.third_person and view_shield.is_visible_in_tree():
		shown_part = view_shield
	elif is_instance_valid(attachment_actor) and attachment_actor.has_method("projectile_view_shield") and not attachment_actor.third_person:
		var hand: Node3D = attachment_model.get_node("Upper")
		if hand.get_node("Helmet").is_ancestor_of(attachment) or attachment == hand.get_node("Helmet") or hand.get_node("LeftArm").is_ancestor_of(attachment) or hand.get_node("RightArm").is_ancestor_of(attachment):
			hide()
			return
	visible = shown_part.is_visible_in_tree() and (not attachment_corpse or attachment_model.is_visible_in_tree())
	global_transform = shown_part.global_transform * attachment_offset

static func stable_look_target(from: Vector3, travel: Vector3) -> Vector3:
	return from + (travel if absf(travel.y) < 0.9999 else (travel + Vector3.FORWARD * 0.014).normalized())
