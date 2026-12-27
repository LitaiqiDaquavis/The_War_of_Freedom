extends StaticBody3D

const SECTIONS: int = 64
const FALL_LIMIT: float = -67.0
const CREST_Z: float = 46.0
const CAMP_HEIGHT: float = -24.0
const CAMP_Z: float = 100.0
const APPROACH_Z: Array[float] = [CREST_Z, 55.0, 68.0, 82.0, 96.0, 116.0, 137.0]
const APPROACH_Y: Array[float] = [0.0, -4.0, -10.0, -17.0, CAMP_HEIGHT, CAMP_HEIGHT, -49.0]

func build() -> void:
	name = "Mountain"
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	var layers: Array[Vector3] = [
		Vector3(40, 0, 61), Vector3(45, -4, 64), Vector3(49, -12, 68),
		Vector3(58, -25, 73), Vector3(66, -32, 82), Vector3(78, -44, 95),
		Vector3(91, -55, 112),
	]
	var vertices: Array[PackedVector3Array] = []
	for layer: int in layers.size():
		var ring := PackedVector3Array()
		for index: int in SECTIONS:
			var angle: float = TAU * index / SECTIONS
			var ridge: float = sin(angle * 7) * 3.1 + cos(angle * 13 + 0.7) * 1.6 + sin(angle * 3 - 0.5) * 4.5
			var roughness: float = minf(float(layer) * 0.3, 1.0)
			var radius: Vector3 = layers[layer]
			var point := Vector3(
				signf(cos(angle)) * pow(absf(cos(angle)), 0.72) * (radius.x + ridge * roughness),
				radius.y + (sin(angle * 9 - layer * 0.83) * 1.7 + cos(angle * 5) * 1.9) * roughness,
				signf(sin(angle)) * pow(absf(sin(angle)), 0.72) * (radius.z + ridge * roughness)
			)
			# The southern approach is a wide, continuous grade with a level camp below it.
			var approach: float = smoothstep(0.79, 0.965, sin(angle))
			point.y = lerpf(point.y, APPROACH_Y[layer], approach)
			point.z = lerpf(point.z, APPROACH_Z[layer], approach)
			ring.append(point)
		vertices.append(ring)
	var grass := Color("746f53")
	for index: int in SECTIONS:
		var next: int = (index + 1) % SECTIONS
		_triangle(surface, Vector3.ZERO, vertices[0][index], vertices[0][next], grass)
		for layer: int in range(1, layers.size()):
			var inner: PackedVector3Array = vertices[layer - 1]
			var outer: PackedVector3Array = vertices[layer]
			var rock := Color("8e8475").lerp(Color("4e565a"), layer / float(layers.size()))
			var weathering: float = 0.8 + 0.2 * sin(index * 1.8 + layer * 2.1)
			var tint: Color = grass.lerp(rock * weathering, minf(1.0, layer * 0.57))
			_triangle(surface, inner[index], outer[index], outer[next], tint)
			_triangle(surface, inner[index], outer[next], inner[next], tint.lightened(0.04))
	surface.generate_normals()
	var terrain: ArrayMesh = surface.commit()
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/mountain.gdshader")
	var mesh := MeshInstance3D.new()
	mesh.mesh = terrain
	mesh.material_override = material
	add_child(mesh)
	var collision := CollisionShape3D.new()
	var shape: ConcavePolygonShape3D = terrain.create_trimesh_shape()
	shape.backface_collision = true
	collision.shape = shape
	add_child(collision)

func _triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	surface.set_color(color)
	surface.add_vertex(a)
	surface.set_color(color)
	surface.add_vertex(b)
	surface.set_color(color)
	surface.add_vertex(c)
