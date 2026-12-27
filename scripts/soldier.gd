extends "res://scripts/dummy.gd"

const Arrow = preload("res://scripts/arrow.gd")
const Quiver = preload("res://scripts/quiver.gd")
const ARCHER_PROBE_INTERVAL: float = 0.13
const ARCHER_SIDE_SPEED: float = 2.1
const ARROW_SPEED: float = 32.0
const SIGHT_RANGE: float = 55.0
const CLIMB_SIGHT_RANGE: float = 31.5
var team_id: int = 1
var slot: int = 0
var role: String = "melee"
var weapon: String = "longsword"
var has_shield: bool = false
var blocking: bool = false
var sprinting: bool = false
var scan_remaining: float = 0
var threat_remaining: float = 0
var retaliation_remaining: float = 0
var damage_bearing: Vector3 = Vector3.ZERO
var damage_turn_remaining: float = 0
var firing_step: Vector3 = Vector3.ZERO
var firing_probe_remaining: float = 0
var bow_elapsed: float = 0
var arrows_left: int = Combat.ARROW_CAPACITY
var current_tower: Node3D
var tower_destination: Node3D
var tower_step: int = 0
var tower_position_reached: bool = false
var tower_route_refresh: float = 0.0
var tower_waypoint: Vector3 = Vector3.ZERO
var supply_scan: float = 0
var stair_alert: float = 0
var wall_step: int = 0
var active_ladder: Node3D
var ladder_kick_target: Node3D
var ladder_attempted: bool = false
var lifting_ladder: Node3D
var climb_phase: float = 0
var wall_position_reached: bool = false
var patrol_goal := Vector3.INF
var patrol_rest: float = 0.0
var wall_path := PackedVector3Array()
var wall_path_index: int = 0
var wall_path_goal := Vector3.INF
var last_seen: Vector3 = Vector3.ZERO
var pursue_remaining: float = 0
var investigate_remaining: float = 0
var investigate_point: Vector3 = Vector3.ZERO
var bow_stance: float = 0
var bow_recovery_elapsed: float = INF
var shield_blend: float = 0
var spear_carry: float = 0
var spear_switch_remaining: float = 0
var spear_switch_from: float = 0
var kick_elapsed: float = -1
var kick_pending: bool = false
var shots_fired: int = 0
var blocks: int = 0
var rear_reactions: int = 0
var bow: Node3D
var shield: Node3D
var quiver: Node3D
var refill_bundle: Node3D
var restock_remaining: float = 0
var restock_previous: int = 0
var shield_jolt := Vector3.ZERO
var separation: Vector3 = Vector3.ZERO
var separation_remaining: float = 0
var navigation_map: Node3D
var route_goal: Vector3 = Vector3.INF
var route_refresh: float = 0.0
var route_waypoint: Vector3 = Vector3.ZERO
var using_route: bool = false
var blocked_time: float = 0.0
var detour_point := Vector3.INF
var detour_time: float = 0.0
var bypass_id: int = 0
var bypass_direction := Vector3.ZERO
var bypass_remaining: float = 0.0
var pass_remaining: float = 0.0
var pass_offset := Vector3.ZERO
var pass_origin := Vector3.ZERO
var facing_start: float = NAN

func _ready() -> void:
	super._ready()
	# Replace training red armor with team-colored armor, keep the same rig.
	model.queue_free()
	remove_child(model)
	model = Visuals.humanoid(Color("277cce") if team_id == 0 else Color("ce3543"))
	add_child(model)
	upper = model.get_node("Upper")
	if role == "archer":
		bow = Visuals.weapon("bow")
		upper.get_node("LeftArm/Hand").add_child(bow)
		quiver = Quiver.new()
		upper.add_child(quiver)
		refill_bundle = Quiver.arrow_bundle()
		upper.add_child(refill_bundle)
	else:
		upper.get_node("RightArm/Hand").add_child(Visuals.weapon(weapon))
	if has_shield:
		shield = Visuals.weapon("shield")
		upper.get_node("LeftArm/Hand").add_child(shield)
	animation_frame_offset = (slot + team_id) % 3
	scan_remaining = float(slot % 7) * 0.09
	bow_elapsed = float(slot % 5) * 0.17
	floor_snap_length = 0.3

func _terrain_visible(point: Vector3) -> bool:
	var eye: Vector3 = global_position + Vector3.UP * 1.55
	var query := PhysicsRayQueryParameters3D.create(eye, point, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _climbing_tower() -> bool:
	return is_instance_valid(current_tower) and tower_step > 0 and not _on_tower_deck()

func _choose_target() -> void:
	var candidates: Array[Node3D] = []
	var forward: Vector3 = -global_basis.z
	var range_limit: float = CLIMB_SIGHT_RANGE if _climbing_tower() else SIGHT_RANGE
	var elevated: bool = role == "melee" and is_instance_valid(navigation_map) and navigation_map.on_elevated_walk(global_position)
	for actor: Node in get_tree().get_nodes_in_group("combat_actors"):
		if actor == self or actor.get("team_id") == null or actor.team_id == team_id or not Combat.alive(actor):
			continue
		var offset: Vector3 = actor.global_position - global_position
		var distance: float = offset.length_squared()
		var elevated_enemy: bool = elevated and navigation_map.on_elevated_walk(actor.global_position)
		if distance > range_limit * range_limit or (role == "melee" and not elevated_enemy and absf(offset.y) > 2.6):
			continue
		if elevated and not elevated_enemy and distance > _melee_reach() * _melee_reach():
			continue
		var attacking: Variant = actor.get("attack_elapsed")
		var close_threat: bool = distance < 16.0 and attacking != null and attacking >= 0 and (-actor.global_basis.z).dot(-offset.normalized()) > 0.4
		if actor == target or distance < 5.0 or close_threat or elevated_enemy or forward.dot(offset.normalized()) > 0.2:
			candidates.append(actor)
	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool: return global_position.distance_squared_to(a.global_position) < global_position.distance_squared_to(b.global_position))
	# Preserve a visible target. When contact is lost, only its last seen point remains.
	if target in candidates and _terrain_visible(target.get_combat_aim_point()):
		if retaliation_remaining > 0 or global_position.distance_squared_to(target.global_position) < global_position.distance_squared_to(candidates[0].global_position) + 35.0:
			_remember_target(target)
			return
	target = null
	var visible: Array[Node3D] = []
	for actor: Node3D in candidates:
		if _terrain_visible(actor.get_combat_aim_point()):
			visible.append(actor)
			if visible.size() >= 3:
				break
	if not visible.is_empty():
		_remember_target(visible[0] if elevated or _climbing_tower() else visible[(slot + team_id) % visible.size()])

func _remember_target(actor: Node3D) -> void:
	target = actor
	last_seen = actor.global_position
	pursue_remaining = 6.0

func _incoming_arrow_shooter(locked_only: bool) -> Node3D:
	for arrow: Node in get_tree().get_nodes_in_group("arrows"):
		if not Combat.alive(arrow.shooter) or arrow.shooter == self or Combat.friendly(self, arrow.shooter) or arrow.velocity.length_squared() < 1.0:
			continue
		if locked_only and arrow.shooter != target:
			continue
		var offset: Vector3 = get_combat_aim_point() - arrow.global_position
		var time: float = offset.dot(arrow.velocity) / arrow.velocity.length_squared()
		if time < 0 or time > 0.9 or offset.length_squared() > 30.0 * 30.0:
			continue
		if (arrow.global_position + arrow.velocity * time).distance_to(get_combat_aim_point()) > 1.6:
			continue
		if (not locked_only or (-global_basis.z).dot(offset.normalized()) <= -0.15) and _terrain_visible(arrow.global_position):
			return arrow.shooter
	return null

func _observe_arrow() -> bool:
	return has_shield and role != "archer" and Combat.alive(target) and is_instance_valid(_incoming_arrow_shooter(true))

func _watch_stair_threats() -> void:
	var shooter: Node3D = _incoming_arrow_shooter(false)
	if not is_instance_valid(shooter):
		return
	var offset: Vector3 = shooter.global_position - global_position
	offset.y = 0
	if not Combat.friendly(self, shooter) and _terrain_visible(shooter.get_combat_aim_point()):
		_remember_target(shooter)
		retaliation_remaining = 2.0
		bow_elapsed = maxf(bow_elapsed, 1.5)
	else:
		damage_bearing = offset.normalized()
		damage_turn_remaining = 0.18

func _physics_process(delta: float) -> void:
	Combat.regen_tick(self, delta)
	if defeated:
		return
	if not ai_enabled:
		return
	pass_remaining = maxf(0.0, pass_remaining - delta)
	shield_jolt *= exp(-17.0 * delta)
	if restock_remaining > 0:
		restock_remaining = maxf(0, restock_remaining - delta)
		velocity.x = move_toward(velocity.x, 0, 35 * delta)
		velocity.z = move_toward(velocity.z, 0, 35 * delta)
		if not is_on_floor():
			velocity.y -= 18 * delta
		_move_with_fall_damage()
		if not defeated:
			_update_fighter_animation(delta)
		return
	if is_instance_valid(active_ladder):
		detour_point = Vector3.INF
		blocked_time = 0.0
		climb_phase += delta * 8.5
		active_ladder.advance(self, 1.0, delta)
		fall_tracker.reset(global_position.y)
		_update_fighter_animation(delta)
		return
	scan_remaining -= delta
	threat_remaining = maxf(0, threat_remaining - delta)
	retaliation_remaining = maxf(0, retaliation_remaining - delta)
	damage_turn_remaining = maxf(0, damage_turn_remaining - delta)
	pursue_remaining = maxf(0, pursue_remaining - delta)
	investigate_remaining = maxf(0, investigate_remaining - delta)
	supply_scan = maxf(0, supply_scan - delta)
	stair_alert = maxf(0, stair_alert - delta)
	var castle_battle: bool = is_instance_valid(navigation_map)
	var wall_axis: Vector3 = navigation_map.wall_walk_axis(global_position) if castle_battle and role == "melee" else Vector3.ZERO
	var elevated: bool = castle_battle and role == "melee" and navigation_map.on_elevated_walk(global_position)
	var watching_wall: bool = wall_step > 0 or elevated
	if scan_remaining <= 0:
		scan_remaining = (0.13 if _climbing_tower() or watching_wall else 0.40) + float(slot % 4) * 0.028
		_choose_target()
		if elevated:
			_watch_wall_threats()
		elif _observe_arrow():
			threat_remaining = 0.9
	if _climbing_tower() and stair_alert <= 0:
		stair_alert = 0.10
		_watch_stair_threats()
	blocking = has_shield and threat_remaining > 0 and attack_elapsed < 0
	stagger_timer = maxf(0, stagger_timer - delta)
	attack_cooldown = maxf(0, attack_cooldown - delta)
	velocity.x = 0
	velocity.z = 0
	sprinting = false
	var target_direction := Vector3.ZERO
	if damage_turn_remaining > 0:
		_face_direction(damage_bearing, delta)
	elif stagger_timer <= 0:
		var visible_enemy: bool = Combat.alive(target)
		var fight_on_stairs: bool = _climbing_tower() and visible_enemy and (arrows_left > 0 or global_position.distance_squared_to(target.global_position) < 4.0)
		var stayed_at_post: bool = wall_position_reached and investigate_remaining <= 0
		var same_walk: bool = visible_enemy and not wall_axis.is_zero_approx() and navigation_map.shares_wall_walk(global_position, target.global_position, wall_axis)
		var close_on_wall: bool = visible_enemy and watching_wall and absf(target.global_position.y - global_position.y) < 1.15
		var close_reach: float = _melee_reach() - 0.22
		close_on_wall = close_on_wall and global_position.distance_squared_to(target.global_position) <= close_reach * close_reach
		if castle_battle and role == "melee" and _ladder_task(delta, wall_axis):
			pass
		elif same_walk:
			wall_position_reached = false
			target_direction = _engage(delta, true, wall_axis)
		elif attack_elapsed >= 0 or kick_elapsed >= 0 or fight_on_stairs or close_on_wall:
			target_direction = _engage(delta, _climbing_tower() or watching_wall)
		elif elevated and _follow_elevated_enemy(delta):
			pass
		elif castle_battle and role == "archer" and _tower_task(delta):
			pass
		elif castle_battle and role == "melee" and _wall_task(delta):
			pass
		elif elevated:
			_patrol_wall(wall_axis, delta)
		elif visible_enemy:
			target_direction = _engage(delta, stayed_at_post)
		elif investigate_remaining > 0:
			if not _navigate_to(investigate_point, 4.5, delta):
				investigate_remaining = 0
			elif Vector2(investigate_point.x - global_position.x, investigate_point.z - global_position.z).length_squared() < 1.6:
				investigate_remaining = 0
				pursue_remaining = 0
		elif castle_battle and not stayed_at_post and not _on_tower_deck():
			var goal: Vector3 = last_seen if pursue_remaining > 0 else navigation_map.battle_goal(team_id, slot)
			if not _navigate_to(goal, 5.0, delta):
				pursue_remaining = 0
		elif not castle_battle:
			_navigate_to(last_seen if pursue_remaining > 0 else Vector3.ZERO, 4.0, delta)
	if not is_on_floor():
		velocity.y -= 18 * delta
	separation_remaining -= delta
	if separation_remaining <= 0:
		separation_remaining = 0.16 + float(slot % 3) * 0.02
		separation = Vector3.ZERO
		for actor: Node in get_tree().get_nodes_in_group("combat_actors"):
			if actor == self or not Combat.alive(actor):
				continue
			var away: Vector3 = global_position - actor.global_position
			if absf(away.y) > 1.45:
				continue
			away.y = 0
			var distance: float = away.length()
			if distance < 1.5 and distance > 0.001:
				separation += away / distance * (1.5 - distance)
		separation = separation.limit_length(1.25)
	var spacing: Vector3 = separation
	if role == "archer":
		spacing -= target_direction * minf(0, spacing.dot(target_direction))
		if is_instance_valid(current_tower) and tower_step > 0:
			spacing = spacing.limit_length(0.32)
	if watching_wall:
		spacing = spacing.limit_length(0.25)
	var desired := Vector3(velocity.x, 0, velocity.z)
	velocity += spacing
	var before_move: Vector3 = global_position
	_steer_around_obstacle(desired, delta)
	_follow_head_turn(delta)
	_move_with_fall_damage()
	if defeated:
		return
	_check_blocked_movement(before_move, desired, delta)
	if attack_elapsed < 0:
		spear_switch_remaining = 0
		spear_switch_from = 0
	var carrying: bool = weapon == "spear" and sprinting and role == "melee"
	spear_carry = move_toward(spear_carry, 1.0 if carrying else 0.0, delta / 0.18)
	shield_blend = move_toward(shield_blend, 1.0 if blocking else 0.0, delta / (0.16 if blocking else 0.20))
	bow_recovery_elapsed += delta
	_update_fighter_animation(delta)
	var fall_limit: float = navigation_map.FALL_LIMIT if castle_battle else -20.0
	if global_position.y < fall_limit:
		defeat()

func _steer_around_obstacle(desired: Vector3, delta: float) -> void:
	bypass_remaining = maxf(0.0, bypass_remaining - delta)
	if pass_remaining > 0:
		# Let both archers clear the center before resuming their own waypoints.
		if pass_remaining > 0.90:
			var step: Vector3 = pass_origin + pass_offset - global_position
			velocity.x = clampf(step.x * 7.0, -2.8, 2.8)
			velocity.z = clampf(step.z * 7.0, -2.8, 2.8)
			if step.x * step.x + step.z * step.z > 0.01:
				_face_direction(pass_offset, delta)
		elif desired.is_zero_approx():
			velocity.x = 0.0
			velocity.z = 0.0
		return
	if not detour_point.is_finite():
		return
	detour_time -= delta
	var step: Vector3 = detour_point - global_position
	step.y = 0.0
	if detour_time <= 0 or step.length_squared() < 0.04 or desired.is_zero_approx():
		detour_point = Vector3.INF
		route_refresh = 0.0
		return
	var pace: float = minf(desired.length(), 3.2)
	var steering: Vector3 = step.normalized() * pace
	velocity.x = steering.x
	velocity.z = steering.z
	sprinting = false
	_face_direction(steering, delta)

func _check_blocked_movement(before: Vector3, desired: Vector3, delta: float) -> void:
	if pass_remaining > 0 or desired.length_squared() < 0.25 or not is_on_floor():
		blocked_time = 0.0
		return
	# Measure progress in the commanded direction, including when sliding along a wall.
	var forward: Vector3 = desired.normalized()
	if detour_point.is_finite():
		var offset: Vector3 = detour_point - before
		offset.y = 0
		forward = offset.normalized()
	if (global_position - before).dot(forward) >= desired.length() * delta * 0.25:
		blocked_time = 0.0
		return
	blocked_time += delta
	if blocked_time < 0.32:
		return
	blocked_time = 0.0
	route_refresh = 0.0
	detour_point = Vector3.INF
	var normal := Vector3.ZERO
	var blocker: Object
	for index: int in get_slide_collision_count():
		var hit: KinematicCollision3D = get_slide_collision(index)
		var face: Vector3 = hit.get_normal()
		if face.y < 0.65 and face.dot(forward) < normal.dot(forward):
			normal = face
			blocker = hit.get_collider()
	if not is_instance_valid(blocker):
		return
	if role == "archer" and is_instance_valid(current_tower) and Combat.friendly(self, blocker) and _try_tower_pass(blocker, forward):
		return
	_find_detour(forward, normal, blocker)

func _try_tower_pass(ally: Node, forward: Vector3) -> bool:
	if not ally is CharacterBody3D or not ally.has_method("_begin_tower_pass") or ally.role != "archer":
		return false
	if ally.current_tower != current_tower or not ally.ai_enabled or not ally.is_physics_processing() or ally.pass_remaining > 0:
		return false
	if ally.restock_remaining > 0 or ally.kick_elapsed >= 0 or not ally.is_on_floor():
		return false
	var side: Vector3 = Vector3.UP.cross(forward) * 0.72
	for offset: Vector3 in [side, -side]:
		if _safe_step(offset) and ally._safe_step(-offset):
			_begin_tower_pass(offset)
			ally._begin_tower_pass(-offset)
			return true
	return false

func _begin_tower_pass(offset: Vector3) -> void:
	pass_origin = global_position
	pass_offset = offset
	pass_remaining = 1.25
	detour_point = Vector3.INF
	blocked_time = 0.0

func _safe_step(step: Vector3) -> bool:
	# Sweep the full capsule, then check for a walkable surface under the destination.
	var probe: Vector3 = step.slide(get_floor_normal()) if is_on_floor() else step
	if test_move(global_transform, probe):
		return false
	var end: Vector3 = global_position + probe
	var floor_ray := PhysicsRayQueryParameters3D.create(end + Vector3.UP * 0.65, end - Vector3.UP * 0.85, 1)
	var floor_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(floor_ray)
	return not floor_hit.is_empty() and floor_hit.normal.y >= 0.65

func _find_detour(forward: Vector3, normal: Vector3, blocker: Object) -> void:
	var crowded: bool = blocker is CharacterBody3D
	var same_obstacle: bool = bypass_remaining > 0 and blocker.get_instance_id() == bypass_id
	normal.y = 0.0
	normal = normal.normalized()
	var side: Vector3 = Vector3.UP.cross(forward if crowded else normal)
	if (slot + team_id) % 2 == 0:
		side = -side
	var best_score: float = -INF
	for direction: Vector3 in [side, -side, -forward]:
		var step: Vector3 = (direction + normal * 0.18).normalized() * 1.55
		if not _safe_step(step):
			continue
		var score: float = forward.dot(step)
		# Stay on the same side of a wide obstacle until we have cleared its edge.
		if same_obstacle:
			score += 1.5 * bypass_direction.dot(step)
		if score > best_score:
			best_score = score
			detour_point = global_position + step
			detour_time = 1.6
	if detour_point.is_finite():
		bypass_id = blocker.get_instance_id()
		bypass_direction = (detour_point - global_position).normalized()
		bypass_remaining = 2.5

func can_restock_arrows() -> bool:
	return not defeated and role == "archer" and arrows_left < Combat.ARROW_CAPACITY and restock_remaining <= 0

func begin_arrow_restock() -> void:
	restock_previous = arrows_left
	restock_remaining = Quiver.RESTOCK_TIME
	bow_elapsed = 0
	bow_stance = 0
	bow_recovery_elapsed = INF
	sprinting = false
	refill_arrows()

func refill_arrows() -> void:
	arrows_left = Combat.ARROW_CAPACITY

func _on_tower_deck() -> bool:
	return is_instance_valid(current_tower) and tower_step >= current_tower.route.size()

func _tower_task(delta: float) -> bool:
	var assigned: Node3D = navigation_map.archer_tower(team_id, slot)
	if investigate_remaining > 0:
		return _leave_tower(delta)
	if not is_instance_valid(current_tower):
		var next: Node3D = assigned
		if arrows_left == 0 and supply_scan <= 0:
			supply_scan = 0.45
			next = navigation_map.stocked_tower(global_position, self)
		if not is_instance_valid(next) or not navigation_map.tower_available(next, self):
			return false
		current_tower = next
		tower_destination = next
		tower_route_refresh = 0
	if not is_instance_valid(assigned) and arrows_left > 0:
		return _leave_tower(delta)
	if arrows_left == 0 and supply_scan <= 0 and not tower_destination.supply.is_stocked():
		supply_scan = 0.45
		var available: Node3D = navigation_map.stocked_tower(global_position, self)
		tower_destination = available if is_instance_valid(available) else current_tower
	if current_tower != tower_destination:
		return _leave_tower(delta, tower_destination)

	var path: Array[Vector3] = current_tower.route
	if tower_step >= 3 and global_position.y < path[tower_step - 1].y - 1.4:
		tower_step = 0
		tower_position_reached = false
		tower_route_refresh = 0
	if tower_step == 0:
		tower_route_refresh -= delta
		if tower_route_refresh <= 0:
			tower_route_refresh = 0.25 + float(slot % 4) * 0.04
			tower_waypoint = navigation_map.get_travel_target(global_position, current_tower.approach, slot)
		var approach_offset: Vector3 = current_tower.approach - global_position
		approach_offset.y = 0
		if approach_offset.length_squared() < 0.70:
			tower_step = 1
			scan_remaining = 0
			# The climb uses its own, shorter vision range.
			target = null
		else:
			_walk_tower_point(tower_waypoint, 4.0, delta, false)
		return true
	if tower_step < path.size():
		if _walk_tower_point(path[tower_step], 2.7, delta):
			tower_step += 1
		return true
	if arrows_left == 0 and current_tower.supply.is_stocked():
		if _walk_tower_point(current_tower.supply.global_position, 2.4, delta) and current_tower.supply.take(self):
			tower_position_reached = false
		return true
	if not tower_position_reached:
		var station: Vector3 = current_tower.stations[1 + 2 * (floori(float(slot - (1 if team_id == 0 else 0)) * 0.5) % 2)]
		tower_position_reached = _walk_tower_point(station, 2.4, delta)
		return not tower_position_reached
	return false

func _leave_tower(delta: float, next: Node3D = null) -> bool:
	if not is_instance_valid(current_tower):
		return false
	if tower_step >= 3 and global_position.y < current_tower.route[tower_step - 1].y - 1.4:
		tower_step = 0
	if tower_step > 0:
		if _walk_tower_point(current_tower.route[tower_step - 1], 2.7, delta):
			tower_step -= 1
		return true
	current_tower = next
	tower_destination = next
	tower_route_refresh = 0
	tower_position_reached = false
	return is_instance_valid(next)

func _ladder_task(delta: float, wall_axis: Vector3) -> bool:
	if is_instance_valid(ladder_kick_target):
		var point: Vector3 = ladder_kick_target.base if global_position.y < 3.0 else ladder_kick_target.landing - ladder_kick_target.inward * 2.0
		var direction: Vector3 = point - global_position
		direction.y = 0
		_face_direction(direction.normalized(), delta)
		kick_elapsed += delta
		if kick_pending and Timing.stage("kick", kick_elapsed) == "active" and Timing.kick_motion(kick_elapsed).y >= 0.7:
			ladder_kick_target.lower_by_kick(self)
			kick_pending = false
		if Timing.stage("kick", kick_elapsed) == "done":
			kick_elapsed = -1
			ladder_kick_target = null
			attack_cooldown = 0.5
		return true
	if attack_elapsed >= 0 or investigate_remaining > 0:
		return false
	if (wall_position_reached or not wall_axis.is_zero_approx()) and attack_cooldown <= 0:
		var threatened: Node3D = navigation_map.ladder_to_defend(self)
		if is_instance_valid(threatened):
			ladder_kick_target = threatened
			kick_elapsed = 0
			kick_pending = true
			return true
	if ladder_attempted or (Combat.alive(target) and global_position.distance_squared_to(target.global_position) < 49.0):
		return false
	var ladder: Node3D = navigation_map.assault_ladder(team_id, slot)
	if not is_instance_valid(ladder):
		return false
	if ladder.interaction_distance(self) > 1.4:
		_navigate_to(ladder.base, 4.5, delta)
		return true
	var approach: Vector3 = ladder.inward
	_face_direction(approach, delta)
	if not ladder.raised:
		if ladder.raise_ladder(self):
			lifting_ladder = ladder
	elif ladder.try_mount(self):
		lifting_ladder = null
		ladder_attempted = true
	return true

func _watch_wall_threats() -> void:
	var shooter: Node3D = _incoming_arrow_shooter(false)
	if not is_instance_valid(shooter) or Combat.friendly(self, shooter):
		return
	if has_shield:
		threat_remaining = 0.9
	if shooter.get("role") == "archer" and navigation_map.on_elevated_walk(shooter.global_position):
		_remember_target(shooter)
		retaliation_remaining = 5.0
		pursue_remaining = 18.0

func _follow_elevated_enemy(delta: float) -> bool:
	var goal: Vector3 = last_seen if pursue_remaining > 0 else investigate_point
	if Combat.alive(target) and navigation_map.on_elevated_walk(target.global_position):
		goal = target.global_position
	elif pursue_remaining <= 0 and investigate_remaining <= 0:
		return false
	if not navigation_map.on_elevated_walk(goal):
		return false
	if not wall_path_goal.is_finite() or goal.distance_squared_to(wall_path_goal) > 1.2 * 1.2:
		wall_path = navigation_map.elevated_route(global_position, goal)
		wall_path_index = 0
		wall_path_goal = goal
	if wall_path_index >= wall_path.size():
		return false
	if _walk_tower_point(wall_path[wall_path_index], 2.65, delta):
		wall_path_index += 1
	return true

func _patrol_wall(axis: Vector3, delta: float) -> void:
	if axis.is_zero_approx():
		return
	if patrol_rest > 0:
		patrol_rest -= delta
		return
	if not patrol_goal.is_finite() or not navigation_map.shares_wall_walk(global_position, patrol_goal, axis):
		var coordinate: float = global_position.dot(axis)
		var heading: float = -signf(coordinate) if absf(coordinate) > 6.0 else (-1.0 if rng.randf() < 0.5 else 1.0)
		var across: Vector3 = Vector3.RIGHT if axis == Vector3.BACK else Vector3.BACK
		var wall_sign: float = signf(global_position.dot(across))
		var lateral: Vector3 = across * wall_sign * navigation_map.HALF_SIDE + Vector3.UP * navigation_map.WALL_LEVEL
		patrol_goal = lateral + axis * clampf(coordinate + heading * rng.randf_range(5.5, 12.0), -14.0, 14.0)
	if _walk_tower_point(patrol_goal, 1.85, delta):
		patrol_goal = Vector3.INF
		patrol_rest = rng.randf_range(0.55, 1.55)

func _wall_task(delta: float) -> bool:
	var post: Vector3 = navigation_map.wall_post(team_id, slot)
	if post.is_zero_approx():
		return false
	var path: Array = navigation_map.wall_access[team_id]
	if wall_step > 1 and global_position.y < path[wall_step - 1].y - 1.55:
		wall_step = 0
		wall_position_reached = false
	if investigate_remaining > 0:
		if wall_position_reached:
			wall_position_reached = false
		if wall_step > 0:
			if _walk_tower_point(path[wall_step - 1], 2.85, delta):
				wall_step -= 1
			return true
		return false
	if wall_step == 0:
		if not _navigate_to(path.front(), 4.0, delta):
			wall_step = 1
		return true
	if wall_step < path.size():
		if _walk_tower_point(path[wall_step], 2.7, delta):
			wall_step += 1
		return true
	if not wall_position_reached:
		wall_position_reached = _walk_tower_point(post, 2.7, delta)
		return not wall_position_reached
	return false

func _walk_tower_point(point: Vector3, speed: float, delta: float, check_height: bool = true) -> bool:
	if pass_remaining > 0 and is_instance_valid(current_tower):
		# Follow the curve on the chosen side instead of cutting back across a teammate.
		var radial: Vector3 = point - current_tower.global_position
		radial.y = 0.0
		var start_radial: Vector3 = pass_origin - current_tower.global_position
		start_radial.y = 0.0
		if tower_step > 1 and tower_step < current_tower.route.size() and radial.length() < 4.0:
			point += radial.normalized() * signf(start_radial.dot(pass_offset)) * pass_offset.length()
		else:
			point += pass_offset
	var offset: Vector3 = point - global_position
	var vertical: float = absf(offset.y)
	offset.y = 0
	var distance: float = offset.length()
	if distance < 0.39 and (not check_height or vertical < 0.49):
		return true
	var direction: Vector3 = offset.normalized()
	_face_direction(direction, delta)
	velocity += direction * minf(minf(speed, 2.6) if blocking else speed, distance / maxf(delta, 0.001))
	return false

func _navigate_to(goal: Vector3, speed: float, delta: float) -> bool:
	route_refresh -= delta
	var step: Vector3 = route_waypoint - global_position
	step.y = 0
	if route_refresh <= 0 or goal.distance_squared_to(route_goal) > 2.25 or (using_route and step.length_squared() < 0.76):
		route_goal = goal
		route_refresh = 0.24 + float(slot % 4) * 0.035
		route_waypoint = navigation_map.get_travel_target(global_position, goal, slot) if is_instance_valid(navigation_map) else goal
		step = route_waypoint - global_position
		step.y = 0
		using_route = Vector2(route_waypoint.x - goal.x, route_waypoint.z - goal.z).length_squared() > 0.08
	if step.length_squared() < 0.48:
		# A graph query may return our own position beside an inflated wall.
		# Keep the destination active so physical contacts can guide the next step.
		step = goal - global_position
		step.y = 0.0
		if step.length_squared() < 0.48:
			return false
	var direction: Vector3 = step.normalized()
	_face_direction(direction, delta)
	var pace: float = minf(speed, 2.6) if blocking else speed
	sprinting = pace >= 4.0
	velocity += direction * minf(pace, step.length() / maxf(delta, 0.001))
	return true

func _engage(delta: float, hold_position: bool, wall_axis: Vector3 = Vector3.ZERO) -> Vector3:
	if not Combat.alive(target):
		if role == "melee" and attack_elapsed >= 0:
			_melee_tick(delta, Vector3.ZERO, 0.0, true)
		elif kick_elapsed >= 0:
			_archer_tick(delta, Vector3.ZERO, 0.0, true)
		return Vector3.ZERO
	var offset: Vector3 = target.global_position - global_position
	offset.y = 0
	var direction: Vector3 = offset.normalized()
	var distance: float = offset.length()
	var rooted: bool = hold_position or _on_tower_deck()
	var blocked_route: bool = not rooted and is_instance_valid(navigation_map) and not navigation_map._clear_segment(global_position, last_seen)
	var can_shoot_across: bool = role == "archer" and arrows_left > 0 and distance > 2.0 and distance < 32.0
	if blocked_route and not can_shoot_across and attack_elapsed < 0 and kick_elapsed < 0:
		_navigate_to(last_seen, 1.1 if blocking else (5.0 if distance > 9.0 else 2.6), delta)
		return direction
	_face_direction(direction, delta)
	if role == "archer":
		_archer_tick(delta, direction, distance, hold_position or blocked_route)
	else:
		_melee_tick(delta, direction, distance, hold_position)
		if not wall_axis.is_zero_approx() and distance > _melee_reach() - 0.5:
			velocity += direction * (1.1 if blocking else 2.6)
	return direction

func _face_direction(direction: Vector3, delta: float) -> void:
	if direction.is_zero_approx():
		return
	# A later detour replaces the route heading without adding a second turn.
	if is_nan(facing_start):
		facing_start = rotation.y
	rotation.y = lerp_angle(facing_start, atan2(-direction.x, -direction.z), minf(1, delta * 9))

func _melee_reach() -> float:
	return 3.6 if weapon == "spear" else (1.9 if weapon == "dagger" else 2.5)

func _melee_tick(delta: float, direction: Vector3, distance: float, hold_position: bool = false) -> void:
	var reach: float = _melee_reach()
	if attack_elapsed >= 0:
		var switch_step: float = minf(delta, spear_switch_remaining)
		spear_switch_remaining -= switch_step
		attack_elapsed += delta - switch_step
		if attack_pending and Timing.stage(weapon, attack_elapsed) == "active":
			_strike(reach, false)
		if Timing.stage(weapon, attack_elapsed) == "done":
			attack_elapsed = -1
			attack_cooldown = 0.22 + float(slot % 3) * 0.1
	elif distance < reach - 0.2 and attack_cooldown <= 0 and not blocking:
		attack_elapsed = 0
		if weapon == "spear" and spear_carry > 0.01:
			spear_switch_from = spear_carry
			if spear_carry < 0.75:
				spear_switch_remaining = Poses.SPEAR_SWITCH_TIME
		struck_ids.clear()
		attack_pending = true
	if not hold_position and distance > reach - 0.5:
		sprinting = distance > 9 and not blocking and attack_elapsed < 0
		velocity += direction * (5.0 if sprinting else (1.1 if blocking else 2.6))
		# Deterministic lane offset prevents all 39 combatants occupying one point.
		velocity += Vector3(-direction.z, 0, direction.x) * sin(float(slot) * 2.3) * minf(0.7, distance * 0.04)

func _archer_tick(delta: float, direction: Vector3, distance: float, hold_position: bool = false) -> void:
	if kick_elapsed >= 0:
		kick_elapsed += delta
		if kick_pending and Timing.stage("kick", kick_elapsed) == "active":
			var reach: float = Combat.KICK_REACH * Timing.kick_motion(kick_elapsed).y
			if reach > 0:
				_strike(reach, true)
		if Timing.stage("kick", kick_elapsed) == "done":
			kick_elapsed = -1
			attack_cooldown = 0.65
	elif distance < Combat.KICK_REACH - 0.18 and attack_cooldown <= 0:
		kick_elapsed = 0
		kick_pending = true
	if kick_elapsed >= 0:
		bow_elapsed = 0
		firing_step = Vector3.ZERO
		firing_probe_remaining = 0
		return
	var ready_time: float = 1.7 + float(slot % 3) * 0.13
	bow_elapsed = minf(ready_time, bow_elapsed + delta)
	if not hold_position and not _on_tower_deck() and distance > 23 and firing_step.is_zero_approx():
		sprinting = distance > 30
		velocity += direction * (5.0 if sprinting else 2.6)
	if not Combat.alive(target) or distance <= 2.0 or distance >= 32.0 or bow_elapsed < ready_time or arrows_left <= 0:
		firing_step = Vector3.ZERO
		firing_probe_remaining = 0
		return

	firing_probe_remaining -= delta
	if firing_probe_remaining <= 0:
		firing_probe_remaining = ARCHER_PROBE_INTERVAL
		var nocked: Node3D = _aim_bow_for_shot()
		var origin: Vector3 = nocked.to_global(Visuals.ARROW_TIP)
		var first := _shot_blocker(origin, target.get_combat_aim_point())
		if Combat.friendly(self, first):
			firing_step = _choose_firing_step(direction, origin)
		else:
			if first == target and Combat.can_shoot(get_tree(), self) and (-global_basis.z).dot(direction) > 0.8:
				if _fire_arrow(nocked):
					bow_elapsed = 0
					firing_step = Vector3.ZERO
				else:
					firing_step = _choose_firing_step(direction, origin)
			else:
				firing_step = Vector3.ZERO
	if not hold_position:
		velocity += firing_step * ARCHER_SIDE_SPEED

func _shot_blocker(origin: Vector3, destination: Vector3) -> Node:
	var query := PhysicsRayQueryParameters3D.create(origin, destination, 3, [get_rid()])
	query.hit_from_inside = true
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider")

func _choose_firing_step(direction: Vector3, arrow_origin: Vector3) -> Vector3:
	var side := Vector3(-direction.z, 0, direction.x)
	if firing_step.dot(side) < -0.1 or (firing_step.is_zero_approx() and (slot + team_id) % 2 == 1):
		side = -side
	var fallback := Vector3.ZERO
	for step: Vector3 in [side, -side]:
		if test_move(global_transform, step * 0.8):
			continue
		var peek: Vector3 = step * 2.2
		var feet: Vector3 = global_position + peek
		var floor_ray := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.6, feet - Vector3.UP * 1.4, 1)
		var space := get_world_3d().direct_space_state
		if space.intersect_ray(floor_ray).is_empty():
			continue
		if _shot_blocker(arrow_origin + peek, target.get_combat_aim_point()) == target:
			return step
		if fallback.is_zero_approx():
			fallback = step
	return fallback

func _aim_bow_for_shot() -> Node3D:
	bow_stance = 1.0
	var speed: float = Vector2(velocity.x, velocity.z).length()
	_animate_archer(0.0, speed, sin(walk_phase) * minf(speed / 3.0, 1.5))
	return bow.get_node("NockedArrow")

func _fire_arrow(nocked: Node3D = null) -> bool:
	if arrows_left <= 0 or restock_remaining > 0 or not Combat.alive(target):
		return false
	if not is_instance_valid(nocked):
		nocked = _aim_bow_for_shot()
	var origin: Vector3 = nocked.to_global(Visuals.ARROW_TIP)
	var shaft_blocker: Node = _shot_blocker(nocked.to_global(Visuals.ARROW_TAIL), origin)
	if is_instance_valid(shaft_blocker) and shaft_blocker != target:
		return false
	var aim: Vector3 = target.get_combat_aim_point()
	var flight: float = origin.distance_to(aim) / ARROW_SPEED
	# Predict modest movement; the sweep uses the actual randomized launch.
	aim += target.velocity * flight * 0.65
	aim += Vector3(rng.randf_range(-0.3, 0.3), 4.9 * flight * flight, rng.randf_range(-0.3, 0.3))
	var launch_velocity: Vector3 = (aim - origin).normalized() * ARROW_SPEED
	if _ally_on_arrow_path(origin, launch_velocity, flight):
		return false
	var arrow := Arrow.new()
	arrow.shooter = self
	arrow.exclusions = [get_rid()]
	get_parent().add_child(arrow)
	arrow.release_from(nocked, launch_velocity)
	arrows_left -= 1
	shots_fired += 1
	bow_recovery_elapsed = 0
	return true

func _ally_on_arrow_path(origin: Vector3, launch_velocity: Vector3, flight: float) -> bool:
	var start: Vector3 = origin
	var space := get_world_3d().direct_space_state
	for segment: int in range(1, 5):
		var time: float = (flight + 0.05) * segment / 4.0
		var end: Vector3 = origin + launch_velocity * time + Vector3.DOWN * 4.9 * time * time
		var query := PhysicsRayQueryParameters3D.create(start, end, 3, [get_rid()])
		query.hit_from_inside = true
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			return Combat.friendly(self, hit.collider)
		start = end
	return false

func _strike(reach: float, kicking: bool) -> void:
	var origin: Vector3 = get_combat_aim_point()
	if not kicking and Combat.uses_aoe(weapon):
		Combat.sweep(self, origin, -global_basis.z, reach, Combat.MELEE, false, struck_ids)
		return
	if not Combat.alive(target):
		return
	var direction: Vector3 = (target.get_combat_aim_point() - origin).normalized()
	if (-global_basis.z).dot(direction) < 0.55:
		return
	if not kicking and weapon == "spear":
		Combat.pierce(self, origin, direction, reach, Combat.MELEE, false, struck_ids)
		return
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * reach, 3, [get_rid()])
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	if kicking:
		kick_pending = false
	else:
		attack_pending = false
	if hit.collider.has_method("take_melee_hit"):
		if kicking:
			hit.collider.take_kick(hit.position, direction, self)
		else:
			hit.collider.take_melee_hit(hit.position, direction, Combat.MELEE, false, self)

func _animate_fighter(delta: float) -> void:
	var speed: float = Vector2(velocity.x, velocity.z).length()
	var turn: float = angle_difference(last_gait_yaw, rotation.y)
	last_gait_yaw = rotation.y
	var turn_speed: float = minf(2.4, absf(turn) * 0.65 / maxf(delta, 0.001))
	walk_phase += maxf(speed * delta * 2, absf(turn) * 4.8)
	for side: float in [-1.0, 1.0]:
		var leg: Node3D = model.get_node("RightLeg" if side > 0 else "LeftLeg")
		var step: float = sin(walk_phase) * side * minf(1, maxf(speed, turn_speed) / 3)
		leg.rotation.y = side * signf(turn) * sin(walk_phase) * turn_speed * 0.055
		leg.rotation.x = step * (0.65 if sprinting else 0.42)
		leg.get_node("Knee").rotation.x = maxf(0, -step) * 0.5
	if kick_elapsed >= 0:
		Visuals.pose_kick_leg(model.get_node("RightLeg"), Timing.kick_motion(kick_elapsed))
	var arm_swing: float = sin(walk_phase) * minf(speed / 3.0, 1.5)
	if role == "archer":
		_animate_archer(delta, speed, arm_swing)
		return
	var attacking: bool = attack_elapsed >= 0
	var two_handed: bool = not has_shield and weapon in ["longsword", "spear"]
	var pose: Dictionary = Poses.sample(weapon, Timing.pose_phase(weapon, maxf(0, attack_elapsed)), attacking, false, 1, false, false, two_handed)
	if not attacking:
		if weapon == "spear":
			pose = Poses.blend(pose, Poses.spear_carry(), spear_carry)
		pose.hand = Poses.idle_weapon_hand(pose.hand, arm_swing, weapon, spear_carry)
	elif spear_switch_from > 0 and Timing.stage(weapon, attack_elapsed) == "windup":
		var ready: Dictionary = Poses.sample("spear", Timing.ready_pose("spear"), true)
		var carry: Dictionary = Poses.blend(Poses.sample("spear", 0, false), Poses.spear_carry(), spear_switch_from)
		var weight: float = 1 - smoothstep(0, Poses.SPEAR_SWITCH_TIME, spear_switch_remaining)
		if spear_switch_from >= 0.75:
			weight = smoothstep(0, Timing.durations(weapon).x, attack_elapsed)
		pose = Poses.blend(carry, ready, weight)
	Visuals.pose_weapon_arm(upper.get_node("RightArm"), pose.hand, pose.wrist, 1)
	var raised: float = smoothstep(0.0, 1.0, shield_blend)
	var left_hand: Vector3 = Poses.off_hand(0 if blocking else arm_swing, has_shield, raised)
	var left_arm: Node3D = upper.get_node("LeftArm")
	if two_handed:
		var grip: Vector3 = upper.to_local(upper.get_node("RightArm/Hand").to_global(Poses.support_grip(weapon)))
		Visuals.pose_support_arm(left_arm, grip, pose.wrist + Vector3(0, 0, -0.22))
	elif has_shield:
		var shield_wrist: Vector3 = Poses.shield_guard(raised).wrist
		shield_wrist += Vector3(-shield_jolt.z * 0.65, -shield_jolt.x * 1.55, shield_jolt.x * 0.6)
		Visuals.pose_shield_arm(left_arm, left_hand + shield_jolt, shield_wrist, raised)
	else:
		Visuals.pose_weapon_arm(left_arm, left_hand, Vector3.ZERO, -1)
	_aim_ai_head()
	if is_instance_valid(active_ladder):
		Visuals.pose_climb(model, climb_phase)
	elif is_instance_valid(lifting_ladder) and lifting_ladder.raised and lifting_ladder.is_moving():
		Visuals.pose_ladder_lift(model, lifting_ladder.lift_progress)
	else:
		upper.get_node("RightArm/Hand").show()
		upper.get_node("LeftArm/Hand").show()

func _animate_archer(delta: float, speed: float, arm_swing: float) -> void:
	var packing: bool = restock_remaining > 0
	var aiming: bool = arrows_left > 0 and not packing and kick_elapsed < 0 and Combat.alive(target) and stagger_timer <= 0 and damage_turn_remaining <= 0
	bow_stance = move_toward(bow_stance, 1.0 if aiming else 0.0, delta / 0.16)
	var pitch: float = 0
	if aiming:
		var offset: Vector3 = target.get_combat_aim_point() - get_combat_aim_point()
		pitch = atan2(offset.y, Vector2(offset.x, offset.z).length())
	var nock_progress: float = smoothstep(0.0, 0.4, bow_elapsed)
	var draw: float = smoothstep(0.4, 1.2, bow_elapsed)
	var arrow_visible: bool = aiming and bow_elapsed > 0.0
	if bow_recovery_elapsed < Visuals.BOW_RELEASE_TIME + Visuals.BOW_STRING_TIME:
		arrow_visible = false
		nock_progress = 1.0
		if bow_recovery_elapsed < Visuals.BOW_RELEASE_TIME:
			draw = Visuals.bow_release_draw(bow_recovery_elapsed / Visuals.BOW_RELEASE_TIME)
		else:
			draw = Visuals.bow_string_draw((bow_recovery_elapsed - Visuals.BOW_RELEASE_TIME) / Visuals.BOW_STRING_TIME)
	if not aiming:
		draw = 0
	var footing: float = Visuals.bow_footing(bow_stance, speed, draw, bow_recovery_elapsed) if is_on_floor() and kick_elapsed < 0 else 0.0
	model.position.y = 0
	Visuals.pose_bow_stance(model, bow_stance, pitch, footing)
	var reaching: bool = aiming and nock_progress < 1.0 and arrow_visible
	Visuals.pose_body_bow(bow, bow_stance, pitch, draw, arrow_visible, nock_progress, arm_swing, true, quiver if reaching else null)
	var phase: float = 1.0 - restock_remaining / Quiver.RESTOCK_TIME if packing else 0.0
	quiver.pose_restock(phase)
	quiver.set_amount(restock_previous if packing and phase < 0.57 else arrows_left)
	Quiver.pose_bundle(refill_bundle, quiver, phase)
	bow.visible = not packing
	if packing:
		quiver.pose_restock_arms(model, phase)
	_aim_ai_head()

func _head_heading() -> Vector3:
	if damage_turn_remaining > 0 and not damage_bearing.is_zero_approx():
		return damage_bearing
	if Combat.alive(target):
		return target.get_head_position() - get_head_position()
	return -global_basis.z

func _aim_ai_head() -> void:
	Visuals.aim_head(model, _head_heading())

func _follow_head_turn(delta: float) -> void:
	# Travel and combat already set a facing direction. Only an idle body follows the gaze.
	if is_nan(facing_start) and velocity.length_squared() < 0.10:
		var heading: Vector3 = _head_heading()
		if Vector2(heading.x, heading.z).length_squared() >= 0.001:
			_face_direction(heading, delta)
	facing_start = NAN

func projectile_shield(travel: Vector3) -> Node3D:
	var incoming := Vector3(-travel.x, 0, -travel.z).normalized()
	return shield if not defeated and blocking and has_shield and (-global_basis.z).dot(incoming) > 0.35 else null

func _incoming(direction: Vector3, attacker: Node) -> bool:
	if defeated:
		return false
	if is_instance_valid(projectile_shield(direction)):
		shield_jolt = (global_basis.inverse() * direction.normalized()) * 0.11
		blocks += 1
		return false
	return true

func _notice_damage(direction: Vector3, attacker: Node, ranged: bool = false) -> void:
	damage_bearing = Combat.damage_bearing(self, direction, attacker)
	if not damage_bearing.is_zero_approx():
		damage_turn_remaining = 0.25
	if not Combat.alive(attacker) or Combat.friendly(self, attacker) or attacker == self:
		return
	if (-global_basis.z).dot(damage_bearing) < -0.15:
		rear_reactions += 1
	if _terrain_visible(attacker.get_combat_aim_point()):
		_remember_target(attacker)
		retaliation_remaining = 3
	elif ranged:
		target = null
		investigate_point = attacker.global_position
		investigate_remaining = 28.0
		pursue_remaining = 0
		var toward_source: Vector3 = investigate_point - global_position
		toward_source.y = 0
		if not toward_source.is_zero_approx():
			damage_bearing = toward_source.normalized()
			damage_turn_remaining = 0.35
	firing_step = Vector3.ZERO
	firing_probe_remaining = 0

func take_melee_hit(point: Vector3, direction: Vector3, damage: float, critical: bool, attacker: Node = null, source: Dictionary = {}) -> bool:
	if not _incoming(direction, attacker):
		return false
	_notice_damage(direction, attacker)
	return super.take_melee_hit(point, direction, damage, critical, attacker, source)

func take_projectile_hit(point: Vector3, direction: Vector3, kind: String, attacker: Node = null, source: Dictionary = {}) -> bool:
	if not _incoming(direction, attacker):
		return false
	_notice_damage(direction, attacker, true)
	return super.take_projectile_hit(point, direction, kind, attacker, source)

func take_thrown_hit(direction: Vector3, attacker: Node, source: Dictionary = {}) -> bool:
	if not _incoming(direction, attacker):
		return false
	_notice_damage(direction, attacker, true)
	return super.take_melee_hit(get_combat_aim_point(), direction, Combat.MELEE, false, attacker, source)

func take_kick(point: Vector3, direction: Vector3, attacker: Node = null) -> bool:
	return take_melee_hit(point, direction, Combat.KICK, false, attacker, Combat.damage_source(attacker, "kick"))

func take_shield_hit(point: Vector3, direction: Vector3, attacker: Node = null) -> bool:
	return take_melee_hit(point, direction, Combat.SHIELD, false, attacker, Combat.damage_source(attacker, "shield"))

func defeat(attacker: Node = null) -> void:
	if is_instance_valid(active_ladder):
		active_ladder.dismount(self)
	super.defeat(attacker)

func reset_for_match() -> void:
	if is_instance_valid(active_ladder):
		active_ladder.dismount(self)
	super.reset_for_match()
	ladder_attempted = false
	ladder_kick_target = null
	lifting_ladder = null
	climb_phase = 0
	target = null
	blocking = false
	threat_remaining = 0
	retaliation_remaining = 0
	damage_bearing = Vector3.ZERO
	damage_turn_remaining = 0
	firing_step = Vector3.ZERO
	firing_probe_remaining = 0
	bow_elapsed = float(slot % 5) * 0.17
	bow_stance = 0
	bow_recovery_elapsed = INF
	shield_blend = 0
	shield_jolt = Vector3.ZERO
	restock_remaining = 0
	if is_instance_valid(quiver):
		quiver.pose_restock(0)
		quiver.set_amount(Combat.ARROW_CAPACITY)
		refill_bundle.hide()
		bow.show()
	sprinting = false
	spear_carry = 0
	spear_switch_remaining = 0
	spear_switch_from = 0
	kick_elapsed = -1
	kick_pending = false
	separation = Vector3.ZERO
	separation_remaining = 0
	route_goal = Vector3.INF
	pursue_remaining = 0
	investigate_remaining = 0
	supply_scan = 0
	stair_alert = 0
	wall_step = 0
	wall_position_reached = false
	patrol_goal = Vector3.INF
	patrol_rest = 0
	wall_path.clear()
	wall_path_index = 0
	wall_path_goal = Vector3.INF
	route_refresh = 0
	blocked_time = 0.0
	detour_point = Vector3.INF
	detour_time = 0.0
	bypass_remaining = 0.0
	pass_remaining = 0.0
	facing_start = NAN
	using_route = false
	refill_arrows()
	current_tower = null
	tower_destination = null
	tower_step = 0
	tower_position_reached = false
	tower_route_refresh = 0.0
