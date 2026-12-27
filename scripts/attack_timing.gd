extends RefCounted

# Seconds: wind-up, active strike, recovery. Shared by player, bot and poses.
const LIGHT: Dictionary = {
	"longsword": Vector3(0.20, 0.25, 0.25),
	"spear": Vector3(0.25, 0.10, 0.30),
	"dagger": Vector3(0.20, 0.20, 0.20),
	"mace": Vector3(0.20, 0.20, 0.30),
	"fists": Vector3(0.30, 0.30, 0.20),
	"kick": Vector3(0.10, 0.30, 0.25),
	"shield": Vector3(0.20, 0.20, 0.45)
}
const HEAVY: Dictionary = {
	"longsword": Vector3(0.45, 0.25, 0.30),
	"spear": Vector3(0.50, 0.20, 0.30),
	"dagger": Vector3(0.40, 0.20, 0.20),
	"mace": Vector3(0.40, 0.30, 0.20),
	"fists": Vector3(0.40, 0.30, 0.20)
}

static func durations(kind: String, heavy: bool = false, recovery_scale: float = 1.0) -> Vector3:
	var times: Vector3 = HEAVY[kind] if heavy and HEAVY.has(kind) else LIGHT[kind]
	times.z *= recovery_scale
	return times

static func total(kind: String, heavy: bool = false, recovery_scale: float = 1.0) -> float:
	var times: Vector3 = durations(kind, heavy, recovery_scale)
	return times.x + times.y + times.z

static func stage(kind: String, elapsed: float, heavy: bool = false, recovery_scale: float = 1.0) -> String:
	var times: Vector3 = durations(kind, heavy, recovery_scale)
	if elapsed + 0.000001 < times.x:
		return "windup"
	if elapsed + 0.000001 < times.x + times.y:
		return "active"
	if elapsed + 0.000001 < times.x + times.y + times.z:
		return "cooldown"
	return "done"

static func ready_pose(kind: String, heavy: bool = false) -> float:
	return 0.42 if heavy else (0.25 if kind == "spear" else 0.18)

static func contact_pose(kind: String, heavy: bool = false) -> float:
	return 0.64 if heavy else (0.42 if kind == "fists" else (0.52 if kind == "spear" else (0.5 if kind == "mace" else 0.48)))

static func pose_phase(kind: String, elapsed: float, heavy: bool = false, recovery_scale: float = 1.0) -> float:
	var times: Vector3 = durations(kind, heavy, recovery_scale)
	var ready: float = ready_pose(kind, heavy)
	var contact: float = contact_pose(kind, heavy)
	if elapsed < times.x:
		return lerpf(0, ready, clampf(elapsed / times.x, 0, 1))
	if elapsed < times.x + times.y:
		return lerpf(ready, contact, clampf((elapsed - times.x) / times.y, 0, 1))
	return lerpf(contact, 1, clampf((elapsed - times.x - times.y) / times.z, 0, 1))

static func kick_motion(elapsed: float) -> Vector3:
	var times: Vector3 = LIGHT["kick"]
	var lift: float = smoothstep(0.0, times.x, elapsed)
	# Finish the extension in the wind-up and hold it through the active window.
	var extension: float = smoothstep(times.x * 0.35, times.x, elapsed)
	var recovery: float = 1.0 - smoothstep(times.x + times.y, times.x + times.y + times.z, elapsed)
	return Vector3(lift, extension, recovery)
