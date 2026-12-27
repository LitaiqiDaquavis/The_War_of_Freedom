shader_type spatial;

varying vec3 world_position;
varying vec3 world_normal;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

float noise3(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(
		mix(hash(cell), hash(cell + vec3(1, 0, 0)), u.x),
		mix(hash(cell + vec3(0, 1, 0)), hash(cell + vec3(1, 1, 0)), u.x),
		u.y);
	float b = mix(
		mix(hash(cell + vec3(0, 0, 1)), hash(cell + vec3(1, 0, 1)), u.x),
		mix(hash(cell + vec3(0, 1, 1)), hash(cell + vec3(1, 1, 1)), u.x),
		u.y);
	return mix(a, b, u.z);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	float grass = smoothstep(0.55, 0.90, world_normal.y) * smoothstep(-9.0, -1.0, world_position.y);
	float patches = noise3(world_position * 0.23);
	float grain = noise3(world_position * 6.0);
	vec3 lawn = mix(vec3(0.17, 0.22, 0.11), vec3(0.40, 0.42, 0.22), patches);
	float seams = sin(world_position.y * 2.3 + patches * 7.0);
	float trail = (1.0 - smoothstep(5.0, 8.4, abs(world_position.x) + patches * 1.4));
	trail *= smoothstep(40.0, 47.0, world_position.z) * (1.0 - smoothstep(110.0, 116.0, world_position.z));
	vec3 rock = COLOR.rgb * (0.84 + seams * 0.09);
	vec3 soil = mix(vec3(0.29, 0.22, 0.14), vec3(0.43, 0.35, 0.25), patches);
	ALBEDO = mix(mix(rock, lawn, grass), soil, trail) * (0.86 + grain * 0.24);
	ROUGHNESS = 0.94;
}
