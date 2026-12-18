// Corrugated metal sheets (the garage's walls and the yard fence): ribs that
// run up and down, with a little rust and grime towards the bottom. The ribs
// follow the wall's direction in the world, so one material fits any wall.
shader_type spatial;

uniform vec3 color : source_color = vec3(0.6, 0.62, 0.64);
uniform vec3 rust : source_color = vec3(0.62, 0.38, 0.2);
uniform float rib_spacing = 0.25;
uniform float rustiness = 0.35;

varying vec3 world_pos;
varying vec3 world_normal;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Along the wall: x for walls facing z, z for walls facing x.
	float along = abs(world_normal.x) > abs(world_normal.z) ? world_pos.z : world_pos.x;
	float rib = sin(along / rib_spacing * 6.2832);
	float up = abs(world_normal.y) < 0.7 ? 1.0 : 0.0; // Ribs on the sides, not on top.
	vec2 spot = vec2(along, world_pos.y);
	float grime = noise(spot * 1.3) * 0.6 + noise(spot * 4.0) * 0.4;
	float low = 1.0 - smoothstep(0.0, 1.6, world_pos.y);
	float rusty = smoothstep(0.55, 0.85, grime * rustiness * 1.6 + low * rustiness) * 0.8;
	vec3 base = mix(color, rust, rusty * up);
	ALBEDO = base * (0.88 + 0.12 * rib * up);
	ROUGHNESS = mix(0.45, 0.9, rusty);
	METALLIC = mix(0.2, 0.0, rusty);
	// Tilt the normal across each rib, so the light catches them.
	vec3 across = abs(world_normal.x) > abs(world_normal.z) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec3 n = normalize(world_normal + across * cos(along / rib_spacing * 6.2832) * 0.35 * up);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
}
