// Blob shadows: a soft dark disc on the ground under every zombie, in every
// tier. One MultiMesh of flat 1 m squares; horde.gd only writes where each
// one is (x, z) and its size. This shader looks up the ground there in the
// level's ground grid (FlowField.ground_texture(): height and slope per
// 1 m cell) and lays the disc on that plane, so it sits flat on ramps and on
// each stair. The zombies themselves cast no real shadows, so near and far
// zombies match exactly.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform sampler2D ground_map : filter_nearest, repeat_disable;
uniform vec2 ground_origin = vec2(-80.0);
uniform float ground_cell_size = 1.0;
uniform vec3 shadow_color : source_color = vec3(0.0);
// Darkness at the centre, 0..1.
uniform float strength = 0.65;
// Where the edge starts to soften, as a share of the radius.
uniform float softness_start = 0.3;
// Height above the ground, so the disc never flickers into it.
uniform float lift = 0.03;

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	ivec2 map_size = textureSize(ground_map, 0);
	vec2 cell_f = (inst.xz - ground_origin) / ground_cell_size;
	ivec2 cell = clamp(ivec2(floor(cell_f)), ivec2(0), map_size - 1);
	vec3 g = texelFetch(ground_map, cell, 0).rgb;
	vec3 n = vec3(g.g, sqrt(max(1.0 - g.g * g.g - g.b * g.b, 0.25)), g.b);
	// height of the cell's ground plane under the zombie
	vec2 from_centre = (cell_f - (vec2(cell) + 0.5)) * ground_cell_size;
	float ground = g.r - (n.x * from_centre.x + n.z * from_centre.y) / n.y;
	// lay the square on that plane: x along the slope's level line
	vec3 x_axis = normalize(vec3(n.y, -n.x, 0.0));
	vec3 z_axis = cross(x_axis, n);
	vec3 world_offset = x_axis * VERTEX.x * size + z_axis * VERTEX.z * size
			+ vec3(0.0, ground - inst.y, 0.0) + n * lift;
	// back into the instance's (translation + uniform scale) space
	VERTEX = world_offset / size;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	ALBEDO = shadow_color;
	ALPHA = strength * (1.0 - smoothstep(softness_start, 1.0, r));
}
