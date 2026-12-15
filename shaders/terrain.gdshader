shader_type spatial;
// The terrain: its colour comes from the mesh (grass, dirt road, rock; see
// route_terrain.gd), with a bit of fine noise on top so close-up ground isn't
// one flat colour.

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// Vertex colours are written in sRGB (like the Color() values in the scripts);
// lighting works in linear.
vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	float fine = value_noise(world_position.xz * 1.7) * 0.6 + value_noise(world_position.xz * 0.35) * 0.4;
	ALBEDO = to_linear(COLOR.rgb) * (0.86 + 0.24 * fine);
	ROUGHNESS = 0.95;
}
