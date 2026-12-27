extends RefCounted

var highest: float = NAN

func reset(height: float) -> void:
	highest = height

func move_and_measure(actor: CharacterBody3D) -> float:
	var before: float = actor.global_position.y
	if is_nan(highest) or actor.is_on_floor():
		highest = before
	else:
		highest = maxf(highest, before)
	actor.move_and_slide()
	var after: float = actor.global_position.y
	if actor.is_on_floor():
		var damage: float = maxf(0.0, highest - after - 2.0) * 5.0
		highest = after
		return damage
	highest = maxf(highest, after)
	return 0.0
