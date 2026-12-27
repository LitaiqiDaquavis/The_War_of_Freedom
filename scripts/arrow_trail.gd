extends MeshInstance3D

const LENGTH: float = 3.6
const MAX_POINTS: int = 12

var ribbon := ImmediateMesh.new()
var points := PackedVector3Array()

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = ribbon
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	white.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	white.cull_mode = BaseMaterial3D.CULL_DISABLED
	white.vertex_color_use_as_albedo = true
	material_override = white

func sample(point: Vector3) -> void:
	if not points.is_empty() and points[-1].distance_squared_to(point) < 0.0001:
		return
	points.append(point)
	var length: float = 0.0
	for index: int in range(points.size() - 2, -1, -1):
		var segment: float = points[index + 1].distance_to(points[index])
		if length + segment > LENGTH:
			points[index] = points[index + 1].lerp(points[index], (LENGTH - length) / segment)
			points = points.slice(index)
			break
		length += segment
	if points.size() > MAX_POINTS:
		points = points.slice(points.size() - MAX_POINTS)
	ribbon.clear_surfaces()
	if points.size() < 2:
		return
	var view: Camera3D = get_viewport().get_camera_3d()
	if not is_instance_valid(view):
		return
	ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for index: int in points.size():
		var weight: float = float(index) / float(points.size() - 1)
		var tangent: Vector3 = points[mini(points.size() - 1, index + 1)] - points[maxi(0, index - 1)]
		var across: Vector3 = tangent.cross(view.global_position - points[index]).normalized() * lerpf(0.004, 0.033, weight)
		ribbon.surface_set_color(Color(1, 1, 1, weight * 0.55))
		ribbon.surface_add_vertex(points[index] - across)
		ribbon.surface_set_color(Color(1, 1, 1, weight * 0.55))
		ribbon.surface_add_vertex(points[index] + across)
	ribbon.surface_end()
