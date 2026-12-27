extends Node3D

const Visuals = preload("res://scripts/visuals.gd")
const Combat = preload("res://scripts/combat.gd")
const LAYER: int = 32
const REFILL_INTERVAL: float = 60.0

var remaining: float = 0.0
var marker: Label3D
var stocked_items: Node3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var wood := Visuals.material(Color("755234"))
	var iron := Visuals.material(Color("3b444d"), 0.35)
	var gold := Visuals.material(Color("c99548"), 0.25)
	Visuals.rod(self, Vector3(0, 0.04, 0), Vector3(0, 0.88, 0), 0.37, wood)
	for height: float in [0.12, 0.42, 0.77]:
		Visuals.rod(self, Vector3.UP * height, Vector3.UP * (height + 0.065), 0.39, iron)
	stocked_items = Node3D.new()
	add_child(stocked_items)
	for index: int in 4:
		var point := Vector3((index - 1.5) * 0.13, 0.82, -0.07)
		var tail := point + Vector3(index * 0.025 - 0.07, 0.63, 0.16)
		Visuals.rod(stocked_items, point, tail, 0.028, gold)
	var area := Area3D.new()
	area.collision_layer = LAYER
	area.collision_mask = 0
	area.monitoring = false
	var collider := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.47
	shape.height = 1.47
	collider.shape = shape
	collider.position.y = 0.70
	area.add_child(collider)
	add_child(area)
	marker = Label3D.new()
	marker.position.y = 1.78
	marker.pixel_size = 0.007
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.font_size = 27
	marker.outline_size = 7
	marker.visibility_range_end = 16.0
	add_child(marker)
	reset_supply()

func is_stocked() -> bool:
	return remaining <= 0

func take(actor: Node3D) -> bool:
	if not is_stocked() or actor.global_position.distance_to(global_position) > 3.0 or not actor.can_restock_arrows():
		return false
	remaining = REFILL_INTERVAL
	actor.begin_arrow_restock()
	_update_marker()
	set_process(true)
	return true

func reset_supply() -> void:
	remaining = 0
	_update_marker()
	set_process(false)

func _process(delta: float) -> void:
	var shown_seconds: int = ceili(remaining)
	remaining = maxf(0, remaining - delta / maxf(Engine.time_scale, 0.001))
	if shown_seconds != ceili(remaining):
		_update_marker()
	if is_stocked():
		set_process(false)

func _update_marker() -> void:
	stocked_items.visible = is_stocked()
	marker.text = "%d ARROWS" % Combat.ARROW_CAPACITY if is_stocked() else "REFILL  %ds" % ceili(remaining)
	marker.modulate = Color("ffdb95") if is_stocked() else Color("abb5bd")
