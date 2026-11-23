// Mid-distance zombies: upright billboards showing a frame of the baked
// flipbook atlas. One MultiMesh draws all of them in a single draw call.
//
// Per-instance data (INSTANCE_CUSTOM), written by horde.gd every frame:
//   r = walk-cycle frame index (0..FRAMES-1)
//   g = zombie heading (yaw, radians; 0 faces -Z)
//   b = model variant (texture array layer)
// The instance transform is translation + uniform scale only.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// One layer per zombie variant (see zombies/sprite_baker.gd).
uniform sampler2DArray atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float frames = 8.0;
uniform float directions = 8.0;
uniform float atlas_rows = 9.0; // walk directions + 1 far-pose row
uniform vec3 tint : source_color = vec3(0.82, 0.8, 0.78);
uniform bool debug_tint = false;
uniform vec3 debug_color : source_color = vec3(1.0, 0.8, 0.1);

varying vec2 atlas_uv;
varying flat float layer;

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - inst;
	to_cam.y = 0.0;
	to_cam = normalize(to_cam + vec3(0.0001, 0.0, 0.0));
	// Turn around the vertical axis only, so zombies stay upright when the
	// camera looks down on them.
	vec3 right = vec3(to_cam.z, 0.0, -to_cam.x);
	VERTEX = right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
	NORMAL = to_cam;

	// Which baked view angle matches how this zombie is turned relative to us.
	float view_angle = atan(to_cam.x, to_cam.z);
	float rel = INSTANCE_CUSTOM.g - view_angle;
	float row = mod(round(rel / (TAU / directions)), directions);
	float frame = mod(floor(INSTANCE_CUSTOM.r + 0.5), frames);
	// inset a touch so linear filtering never samples the neighbouring cell
	vec2 cell_uv = UV * 0.98 + 0.01;
	atlas_uv = (vec2(frame, row) + cell_uv) / vec2(frames, atlas_rows);
	layer = INSTANCE_CUSTOM.b;
}

void fragment() {
	vec4 c = texture(atlas, vec3(atlas_uv, layer));
	ALBEDO = debug_tint ? mix(c.rgb, debug_color, 0.65) : c.rgb * tint;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
