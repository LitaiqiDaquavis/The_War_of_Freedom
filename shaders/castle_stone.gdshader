shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 stone_color : source_color = vec3(0.52, 0.50, 0.46);
uniform vec3 mortar_color : source_color = vec3(0.32, 0.31, 0.29);
uniform vec2 block_size = vec2(1.4, 0.72);
varying vec3 world_position;
varying vec3 world_normal;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 plane = world_position.xy;
	if (n.x > n.z && n.x > n.y) {
		plane = world_position.zy;
	} else if (n.y > n.z) {
		plane = world_position.xz;
	}
	vec2 p = plane / block_size;
	float row = floor(p.y);
	p.x += mod(row, 2.0) * 0.5;
	vec2 cell = floor(p);
	vec2 local = fract(p);
	vec2 distance_to_edge = min(local, 1.0 - local);
	float edge = min(distance_to_edge.x, distance_to_edge.y);
	float stone = smoothstep(0.012, 0.035, edge);
	float bevel = mix(0.76, 1.0, smoothstep(0.03, 0.085, edge));
	float variation = mix(0.84, 1.15, hash(cell));
	float speckle = mix(0.92, 1.06, hash(floor(plane * 12.0)));
	vec3 color = stone_color * variation * speckle * bevel;
	ALBEDO = mix(mortar_color, color, stone);
	ROUGHNESS = 0.93;
}
