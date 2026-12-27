extends Node3D

const Visuals = preload("res://scripts/visuals.gd")
const LAYER: int = 64
const USE_DISTANCE: float = 2.45
const CLIMB_SPEED: float = 2.0
const RAISE_TIME: float = 3.0

var raised: bool = false
var climber: CharacterBody3D
var base: Vector3
var landing: Vector3
var inward: Vector3
var tip: Vector3
var outside: Vector3
var rail_length: float
var climb_length: float
var tip_progress: float
var pivot: Node3D
var use_area: Area3D
var motion: Tween
var progress: float = 0
var lift_progress: float = 0

func build(foot: Vector3, platform: Vector3) -> void:
	base = foot
	landing = platform
	inward = (Vector3(landing.x, base.y, landing.z) - base).normalized()
	tip = Vector3(landing.x, platform.y + 0.37, landing.z) - inward * 1.50
	outside = base - inward * 0.21
	rail_length = base.distance_to(tip) + 0.21
	var outside_tip: Vector3 = tip - inward * 0.23
	var rail_travel: float = outside.distance_to(outside_tip)
	climb_length = rail_travel + outside_tip.distance_to(landing + Vector3.UP * 0.025)
	tip_progress = rail_travel / climb_length
	pivot = Node3D.new()
	add_child(pivot)
	pivot.global_position = base
	var oak := Visuals.material(Color("795635"))
	var rung := Visuals.material(Color("a37c4f"))
	for side: float in [-1.0, 1.0]:
		Visuals.box(pivot, Vector3(0.11, rail_length, 0.16), Vector3(side * 0.44, rail_length * 0.5, 0), oak)
	for index: int in range(1, floori(rail_length / 0.32)):
		Visuals.box(pivot, Vector3(0.93, 0.09, 0.10), Vector3(0, index * 0.32, 0), rung)
	use_area = Area3D.new()
	use_area.collision_layer = LAYER
	use_area.collision_mask = 0
	use_area.monitoring = false
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.17, rail_length, 0.34)
	collider.shape = shape
	collider.position.y = rail_length * 0.5
	use_area.add_child(collider)
	pivot.add_child(use_area)
	add_to_group("siege_ladders")
	reset_ladder()

func interaction_distance(actor: Node3D) -> float:
	return minf(actor.global_position.distance_to(base), actor.global_position.distance_to(landing) if raised else INF)

func raise_ladder(actor: Node3D) -> bool:
	if raised or is_moving() or actor.global_position.distance_to(base) > USE_DISTANCE + 1.0:
		return false
	raised = true
	_play_motion(1.0, RAISE_TIME)
	return true

func lower_by_kick(actor: Node3D) -> bool:
	if not raised or is_moving() or interaction_distance(actor) > USE_DISTANCE:
		return false
	_release(true)
	raised = false
	_play_motion(0.0, 0.40)
	return true

func is_moving() -> bool:
	return is_instance_valid(motion) and motion.is_running()

func try_mount(actor: CharacterBody3D) -> bool:
	if not raised or is_moving() or is_instance_valid(climber) or is_instance_valid(actor.active_ladder) or interaction_distance(actor) > USE_DISTANCE:
		return false
	climber = actor
	climber.active_ladder = self
	climber.velocity = Vector3.ZERO
	climber.rotation.y = atan2(-inward.x, -inward.z)
	climber.fall_tracker.reset(climber.global_position.y)
	progress = 0 if actor.global_position.distance_squared_to(base) < actor.global_position.distance_squared_to(landing) else 1
	return true

func advance(actor: CharacterBody3D, drive: float, delta: float, dismount_at_ends: bool = true) -> void:
	if actor != climber or not raised:
		return
	var step: float = CLIMB_SPEED * delta
	var current_point: Vector3 = _climb_point(progress)
	var offset: Vector3 = current_point - actor.global_position
	if offset.length() > 0.095:
		actor.move_and_collide(offset.limit_length(step))
		return
	var next: float = clampf(progress + drive * step / climb_length, 0, 1)
	var point: Vector3 = _climb_point(next)
	actor.move_and_collide(point - actor.global_position)
	if actor.global_position.distance_squared_to(point) <= 0.07 * 0.07:
		progress = next
		if dismount_at_ends and ((drive > 0 and progress >= 1) or (drive < 0 and progress <= 0)):
			_release(false)

func leave_climb(actor: CharacterBody3D) -> void:
	if actor != climber:
		return
	var at_bottom: bool = actor.global_position.distance_to(_climb_point(0.0)) < 0.32
	var at_top: bool = actor.global_position.distance_to(_climb_point(1.0)) < 0.32
	_release(not (at_bottom or at_top))

func dismount(actor: CharacterBody3D, drop: bool = false) -> void:
	if actor == climber:
		_release(drop)

func reset_ladder() -> void:
	if is_moving():
		motion.kill()
	_release(false)
	raised = false
	_pose(0)

func _climb_point(at: float) -> Vector3:
	var outside_tip: Vector3 = tip - inward * 0.23
	if at <= tip_progress:
		return outside.lerp(outside_tip, at / tip_progress)
	return outside_tip.lerp(landing + Vector3.UP * 0.025, (at - tip_progress) / (1 - tip_progress))

func _release(drop: bool) -> void:
	if is_instance_valid(climber):
		climber.active_ladder = null
		climber.fall_tracker.reset(climber.global_position.y)
		climber.velocity = -inward * 1.9 if drop else Vector3.ZERO
	climber = null

func _play_motion(pose: float, duration: float) -> void:
	motion = create_tween()
	motion.set_trans(Tween.TRANS_CUBIC)
	motion.set_ease(Tween.EASE_IN_OUT)
	motion.tween_method(_pose, 1.0 - pose, pose, duration)

func _pose(amount: float) -> void:
	lift_progress = amount
	var upright: Vector3 = (landing - inward * 1.18 + Vector3.UP * 0.40 - base).normalized()
	var axis: Vector3 = (-inward).slerp(upright, amount).normalized()
	var lateral: Vector3 = Vector3.UP.cross(inward).normalized()
	pivot.basis = Basis(lateral, axis, lateral.cross(axis).normalized())
