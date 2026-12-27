extends Node3D

const Visuals = preload("res://scripts/visuals.gd")
const RESTOCK_TIME: float = 1.45
const REST := Vector3(0.13, 0.35, 0.25)
const ANGLE := Vector3(-0.18, 0, -0.44)
const FEED := Vector3(-0.12, -0.04, -0.40)
const LIP := Vector3(0, 0.34, 0)
var stock: Array[Node3D] = []
var stock_model: Node3D

func _ready() -> void:
	name = "Quiver"
	stock_model = get_node_or_null("Stock")
	if is_instance_valid(stock_model):
		# Ragdoll duplicates already carry the quiver geometry and its ammunition pose.
		stock.assign(stock_model.get_children())
		return
	stock_model = Node3D.new()
	stock_model.name = "Stock"
	add_child(stock_model)
	var leather := Visuals.material(Color("604030"))
	var trim := Visuals.material(Color("b18c54"), 0.26)
	var mouth := Visuals.material(Color("2d211c"))
	Visuals.rod(self, Vector3.DOWN * 0.32, Vector3.UP * 0.29, 0.105, leather)
	for height: float in [-0.28, 0.14, 0.27]:
		Visuals.rod(self, Vector3.UP * height, Vector3.UP * (height + 0.035), 0.113, trim)
	Visuals.rod(self, Vector3.UP * 0.305, Vector3.UP * 0.307, 0.09, mouth)
	for index: int in 6:
		var arrow: Node3D = Visuals.weapon("arrow")
		arrow.position = Vector3(cos(index * TAU / 6.0) * 0.062, 0.28 + float(index % 3) * 0.038, sin(index * TAU / 6.0) * 0.062)
		arrow.rotation.x = -PI / 2
		stock_model.add_child(arrow)
		stock.append(arrow)
	set_amount(42)
	pose_restock(0)

func set_amount(amount: int) -> void:
	var visible_count: int = ceili(float(maxi(0, amount)) / 7)
	for index: int in stock.size():
		stock[index].visible = index < visible_count

func set_distant_detail(distant: bool) -> void:
	stock_model.visible = not distant

func pose_restock(phase: float) -> void:
	var take_off: float = restock_weight(phase)
	var lift: float = sin(smoothstep(0.09, 0.35, phase) * PI) + sin(smoothstep(0.70, 1.0, phase) * PI)
	position = REST.lerp(FEED, take_off) + Vector3.UP * lift * 0.22
	rotation = ANGLE.lerp(Vector3(0.20, 0, 0.22), take_off)
	position.x += lift * 0.28

func right_grip(phase: float) -> Vector3:
	var insert: float = smoothstep(0.36, 0.56, phase) * (1.0 - smoothstep(0.63, 0.82, phase))
	return position + basis * (LIP + Vector3(0.10, 0.32, -0.10) * insert)

func pose_restock_arms(model: Node3D, phase: float) -> void:
	var upper: Node3D = model.get_node("Upper")
	var support: float = restock_weight(phase)
	var right: float = smoothstep(0, 0.12, phase) * (1.0 - smoothstep(0.91, 1.0, phase))
	var left_grip: Vector3 = Vector3(-0.40, 0.00, -0.16).lerp(position + basis * Vector3(-0.07, -0.19, 0.02), support)
	var right_target: Vector3 = Vector3(0.35, 0.05, -0.16).lerp(right_grip(phase), right)
	Visuals.pose_weapon_arm(upper.get_node("LeftArm"), left_grip, Vector3(-0.36, 0.15, -0.15), -1.0)
	Visuals.pose_weapon_arm(upper.get_node("RightArm"), right_target, Vector3(0.3, -0.16, 0.4), 1.0)

static func restock_weight(phase: float) -> float:
	return smoothstep(0.12, 0.38, phase) * (1.0 - smoothstep(0.68, 0.98, phase))

static func draw_reach(progress: float) -> float:
	return 1.0 - smoothstep(0.30, 1.0, progress)

static func arrow_bundle() -> Node3D:
	var bundle := Node3D.new()
	bundle.name = "RefillArrows"
	for index: int in 3:
		var arrow: Node3D = Visuals.weapon("arrow")
		arrow.position = Vector3((index - 1) * 0.047, 0.05 * index, 0)
		arrow.rotation.x = -PI / 2
		bundle.add_child(arrow)
	bundle.hide()
	return bundle

static func pose_bundle(bundle: Node3D, quiver: Node3D, phase: float) -> void:
	bundle.visible = phase >= 0.38 and phase < 0.59 and quiver.is_visible_in_tree()
	if bundle.visible:
		bundle.position = quiver.right_grip(phase) + Vector3(0, 0.08, -0.05)
		bundle.rotation = quiver.rotation

static func pose_draw_pickup(bow: Node3D, grip: Vector3, ready: float, nock_progress: float) -> void:
	var arrow: Node3D = bow.get_node("NockedArrow")
	arrow.position = arrow.position.lerp(bow.to_local(grip), ready)
	arrow.quaternion = arrow.quaternion.slerp(Quaternion(Vector3.RIGHT, -1.10), ready)
	arrow.visible = arrow.visible and nock_progress > 0.25
