extends RefCounted

const Timing = preload("res://scripts/attack_timing.gd")
const SPEAR_SWITCH_TIME: float = 0.3

static func idle_weapon_hand(hand: Vector3, arm_swing: float, kind: String, spear_carry_weight: float) -> Vector3:
	var swing_weight: float = 1 - spear_carry_weight
	var swing_length: float = 0.16 if kind in ["fists", "dagger", "mace"] else 0.045
	hand.z += arm_swing * swing_length * swing_weight
	hand.y += absf(arm_swing) * 0.045 * swing_weight
	return hand

static func off_hand(arm_swing: float, has_item: bool, guard_weight: float) -> Vector3:
	var hand := Vector3(-0.43, -0.06, -0.10) if has_item else Vector3(-0.31, -0.08, -0.10)
	hand.z -= arm_swing * (0.10 if has_item else 0.16)
	hand.y += absf(arm_swing) * 0.04
	return hand.lerp(Vector3(-0.015, 0.51, -0.335), guard_weight)

static func shield_guard(raised: float) -> Dictionary:
	var wrist: Vector3 = Vector3(0.12, -0.22, -0.14).lerp(Vector3(0, 0.05, 0), raised)
	return {
		"position": Vector3(-0.62, -0.66, -0.63).lerp(Vector3(-0.55, -0.34, -0.75), raised),
		"rotation": wrist, "hand": off_hand(0.0, true, raised), "wrist": wrist
	}

static func support_grip(kind: String) -> Vector3:
	return Vector3(0, 0, -0.33 if kind == "spear" else 0.103)

static func combo_guard() -> Dictionary:
	return {"position": Vector3(0, 0, -0.72), "rotation": Vector3(1.24, 0, 0), "hand": Vector3(0.13, 0.27, -0.37), "wrist": Vector3(1.24, 0, 0)}

static func view_scale(kind: String) -> Vector3:
	match kind:
		"longsword": return Vector3(0.8, 0.8, 0.62)
		"spear": return Vector3(0.75, 0.75, 0.32)
		"mace": return Vector3.ONE * 0.75
		_: return Vector3.ONE

static func contact_anchor(kind: String, direction: int = 1) -> Vector3:
	match kind:
		"longsword": return Vector3(0.046 * direction, 0, -0.56)
		"dagger": return Vector3(0, 0, -0.72)
		"mace": return Vector3(0, 0, -0.65)
		"spear": return Vector3(0, 0, -2.30)
		_: return Vector3(0, 0.022, -0.066)

# Choose the closest point of the authored strike path, so a sideways swing
# still crosses the view and a downward chop still travels down.
static func strike_motion(kind: String, reverse_grip: bool, direction: int, heavy: bool, chained: bool) -> Vector3:
	var before: Dictionary = sample(kind, Timing.ready_pose(kind, heavy), true, reverse_grip, direction, heavy, chained)
	var after: Dictionary = sample(kind, hit_phase(kind, heavy), true, reverse_grip, direction, heavy, chained)
	return (after.position - before.position).normalized()

static func contact_path(kind: String, reverse_grip: bool, direction: int, heavy: bool, chained: bool) -> Dictionary:
	var ready: float = Timing.ready_pose(kind, heavy)
	var peak: float = hit_phase(kind, heavy)
	var anchor: Vector3 = contact_anchor(kind, direction) * view_scale(kind)
	var best: float = INF
	var result: Dictionary = {}
	for index: int in range(25):
		var phase: float = lerpf(ready, peak, lerpf(0.12, 1.0, index / 24.0))
		var pose: Dictionary = sample(kind, phase, true, reverse_grip, direction, heavy, chained)
		var point: Vector3 = pose.position + Basis.from_euler(pose.rotation) * anchor
		var error: float = Vector2(point.x, point.y).length_squared() / maxf(0.09, point.z * point.z)
		if error < best:
			best = error
			result = {"phase": phase, "point": point}
	return result

static func translation_weight(kind: String, phase: float, reverse_grip: bool, heavy: bool) -> float:
	# Keep one translation through the strike and its authored follow-through.
	var ready: float = Timing.ready_pose(kind, heavy)
	var sweeping: bool = kind in ["longsword", "dagger", "mace"] and not reverse_grip and not heavy
	var follow: float = 0.7 if sweeping else hit_phase(kind, heavy)
	return smoothstep(0, ready, phase) * (1.0 - smoothstep(follow, 1.0, phase))

# Hand-authored key poses in camera space and in the torso's local space.
# Interpolation shares the same attack phase in first and third person.
static func sample(kind: String, phase: float, attacking: bool, reverse_grip: bool = false, direction: int = 1, heavy: bool = false, _chained: bool = false, two_handed: bool = false) -> Dictionary:
	var rest := {"position": Vector3(0.82, -0.38, -0.65), "rotation": Vector3(1.5, 0, 0), "hand": Vector3(0.31, -0.04, -0.14), "wrist": Vector3(1.5, 0, 0)}
	var wind: Dictionary = rest.duplicate()
	var strike: Dictionary = rest.duplicate()
	match kind:
		"fists":
			rest.rotation = Vector3.ZERO
			rest.wrist = Vector3.ZERO
			wind = rest.duplicate()
			wind.position = Vector3(0.58, -0.34, -0.48)
			strike = {"position": Vector3(0, 0, -0.94), "rotation": Vector3.ZERO, "hand": Vector3(0.05, 0.62, -0.43), "wrist": Vector3.ZERO}
		"dagger", "longsword", "mace":
			rest.hand = Vector3(0.37, 0.10, -0.25)
			rest.position = Vector3(0.69, -0.43, -0.65)
			if kind == "longsword" and two_handed:
				rest = combo_guard()
				rest.position = Vector3(0.84, -0.30, -0.72)
				rest.rotation = Vector3(1.40, 0, 0)
				rest.hand.y = 0.19
			var top: float = 0.28 if kind == "dagger" else (0.12 if kind == "mace" else 0.05)
			var body_height: float = 0.90 if kind == "dagger" else (0.82 if kind == "mace" else 0.74)
			var wind_wrist := Vector3(1.20, -0.46, -0.16)
			var strike_wrist := Vector3(-0.25, 1.24, -0.35)
			wind = {"position": Vector3(0.58, top, -0.53), "rotation": wind_wrist, "hand": Vector3(0.33 if two_handed else 0.48, body_height, -0.17), "wrist": wind_wrist}
			strike = {"position": Vector3(-0.39, -0.43, -0.84), "rotation": strike_wrist, "hand": Vector3(-0.14, 0.13, -0.54), "wrist": strike_wrist}
		"spear":
			rest = {"position": Vector3(0.65, -0.52, -0.68), "rotation": Vector3(1.28, 0, 0.06), "hand": Vector3(0.39, 0.05, -0.23), "wrist": Vector3(1.28, 0, 0.06)}
			wind = {"position": Vector3(0.55, -0.28, -0.66), "rotation": Vector3.ZERO, "hand": Vector3(0.36, 0.18, -0.28), "wrist": Vector3.ZERO}
			strike = {"position": Vector3(0.5, -0.28, -0.98), "rotation": Vector3.ZERO, "hand": Vector3(0.36, 0.13, -0.5), "wrist": Vector3.ZERO}
	if kind == "dagger" and reverse_grip:
		rest.position = Vector3(0.78, 0.06, -0.82)
		rest.hand = Vector3(0.36, 0.28, -0.16)
		rest.rotation = Vector3(-1.5, 0, 0)
		rest.wrist = rest.rotation
		wind = {"position": Vector3(0.34, 0.17, -0.54), "rotation": Vector3(-1.55, 0, -0.1), "hand": Vector3(0.35, 0.65, -0.2), "wrist": Vector3(-1.55, 0, -0.1)}
		strike = {"position": Vector3(0.03, -0.38, -0.82), "rotation": Vector3(-1.1, 0, 0), "hand": Vector3(0.12, 0.12, -0.46), "wrist": Vector3(-1.1, 0, 0)}
	if direction < 0 and kind in ["dagger", "longsword", "mace"] and not reverse_grip and not heavy:
		for key: String in ["position", "hand"]:
			wind[key].x *= -1
			strike[key].x *= -1
		for key: String in ["rotation", "wrist"]:
			wind[key].y *= -1
			wind[key].z *= -1
			strike[key].y *= -1
			strike[key].z *= -1
	if heavy:
		match kind:
			"fists":
				wind = {"position": Vector3(0.65, 0.03, -0.35), "rotation": Vector3(0, 0, -1.0), "hand": Vector3(0.43, 0.56, 0), "wrist": Vector3(0, 0, -1.0)}
				strike = {"position": Vector3(0.18, -0.08, -0.48), "rotation": Vector3(0, 0.35, -1.3), "hand": Vector3(0.15, 0.48, -0.05), "wrist": Vector3(0, 0.35, -1.3)}
			"mace":
				wind = {"position": Vector3(0.47, 0.36, -0.49), "rotation": Vector3(1.80, 0.10, 0), "hand": Vector3(0.41, 0.96, -0.10), "wrist": Vector3(1.80, 0.10, 0)}
				strike = {"position": Vector3(0.15, -0.54, -0.92), "rotation": Vector3(-0.50, 0.06, 0), "hand": Vector3(0.19, 0.08, -0.52), "wrist": Vector3(-0.50, 0.06, 0)}
			"spear":
				wind.position.z = -0.52
				wind.hand.z = -0.16
				strike.position = Vector3(0.35, -0.25, -1.25)
				strike.hand = Vector3(0.28, 0.25, -0.52)
			_:
				wind.position.y += 0.14
				wind.hand.y += 0.08
				strike.position.z -= 0.12
	if not attacking:
		return rest
	var peak: float = hit_phase(kind, heavy)
	var ready: float = 0.42 if heavy else (0.25 if kind == "spear" else 0.18)
	if phase < ready:
		return blend(rest, wind, smoothstep(0, ready * 0.8 if kind == "spear" else ready, phase))
	if phase <= peak:
		return blend(wind, strike, smoothstep(ready, peak, phase))
	if kind in ["dagger", "longsword", "mace"] and not reverse_grip and not heavy:
		var follow: Dictionary = strike.duplicate()
		follow.position.x = -0.5 * direction
		follow.hand.x = -0.12 * direction
		if phase < 0.7:
			return blend(strike, follow, smoothstep(peak, 0.7, phase))
		return blend(follow, rest, smoothstep(0.7, 1.0, phase))
	return blend(strike, rest, smoothstep(peak, 1.0, phase))

static func spear_carry() -> Dictionary:
	var across_chest := Vector3(0.04, 0.91, 0.04)
	return {
		"position": Vector3(-0.13, -0.51, -0.62),
		"rotation": across_chest,
		"hand": Vector3(0.19, 0.38, -0.30),
		"wrist": across_chest
	}

static func hit_phase(kind: String, heavy: bool = false) -> float:
	return Timing.contact_pose(kind, heavy)

static func shield_bash(elapsed: float, initial: Dictionary = {}) -> Dictionary:
	var times: Vector3 = Timing.durations("shield")
	var rest: Dictionary = shield_guard(1.0)
	var pull := {"position": Vector3(-0.4, -0.09, -0.49), "rotation": Vector3(0.04, -0.5, -0.2), "hand": Vector3(-0.32, 0.45, -0.19), "wrist": Vector3(0.04, -0.5, -0.2)}
	var push := {"position": Vector3(-0.12, -0.04, -1.08), "rotation": Vector3(-0.05, 0.5, 0.13), "hand": Vector3(-0.06, 0.5, -0.56), "wrist": Vector3(-0.05, 0.5, 0.13)}
	if elapsed < times.x:
		return blend(rest if initial.is_empty() else initial, pull, smoothstep(0, times.x, elapsed))
	if elapsed < times.x + times.y:
		return blend(pull, push, smoothstep(times.x, times.x + times.y, elapsed))
	return blend(push, rest, smoothstep(times.x + times.y, times.x + times.y + times.z, elapsed))

static func blend(from: Dictionary, to: Dictionary, weight: float) -> Dictionary:
	var result: Dictionary = {}
	for key: String in from:
		result[key] = (from[key] as Vector3).lerp(to[key], weight)
	return result
