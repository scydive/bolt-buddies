// Simple world-space checkerboard so you can see movement and speed.
shader_type spatial;

uniform vec3 color_a : source_color = vec3(0.36, 0.56, 0.31);
uniform vec3 color_b : source_color = vec3(0.31, 0.50, 0.27);
uniform float tile_size = 2.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = floor(world_pos.xz / tile_size);
	float checker = mod(cell.x + cell.y, 2.0);
	ALBEDO = mix(color_a, color_b, checker);
	ROUGHNESS = 0.95;
}
