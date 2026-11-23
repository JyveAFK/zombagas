// Far-distance zombies: one triangle per zombie, carrying a posed zombie
// image (facing you, arms reaching) from the baked atlas's far-pose row.
// The triangle is twice the sprite's size so the whole image fits inside it;
// the rest of the triangle is cut away. The top of the triangle shifts gently
// so the crowd looks idle but restless. One MultiMesh, one draw call.
//
// Also used for the never-simulated filler crowd beyond the arena, with
// `drift` on: those shuffle slowly toward the centre, fade out, and loop.
//
// Per-instance data (INSTANCE_CUSTOM):
//   r = 0..1, picks the pose variant and the sway phase
//   g = sway speed jitter
//   b = model variant (texture array layer)
// The instance transform is translation + uniform scale only.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// One layer per zombie variant (see zombies/sprite_baker.gd).
uniform sampler2DArray atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float frames = 8.0;      // atlas columns
uniform float atlas_rows = 9.0;  // walk directions + 1 far-pose row
uniform float pose_row = 8.0;
uniform float pose_count = 4.0;
uniform float sprite_size = 2.0; // metres covered by one atlas cell
uniform vec3 tint : source_color = vec3(0.7, 0.68, 0.66);

// Gentle idle movement: how far (metres) the triangle's tip drifts sideways.
uniform float sway_amount = 0.22;
uniform float sway_speed = 0.9;
// Far zombies grow with distance so they still read as figures in the fog.
uniform float grow_start = 55.0;
uniform float grow_range = 150.0;
uniform float grow_amount = 0.6;

uniform bool drift = false;
uniform float drift_length = 30.0;
uniform float drift_speed = 0.8;
uniform bool debug_tint = false;
uniform vec3 debug_color : source_color = vec3(0.2, 0.5, 1.0);

varying vec2 cell_uv;
varying flat float pose;
varying flat float layer;

void vertex() {
	// Where this vertex sits inside the sprite cell (0..1 inside the image).
	cell_uv = vec2(VERTEX.x / sprite_size + 0.5, 1.0 - VERTEX.y / sprite_size);
	pose = floor(INSTANCE_CUSTOM.r * pose_count);
	layer = INSTANCE_CUSTOM.b;

	vec3 inst = MODEL_MATRIX[3].xyz;
	vec3 offset = vec3(0.0);
	float fade = 1.0;
	if (drift) {
		vec2 inward = -normalize(inst.xz + vec2(0.0001));
		float t = mod(TIME * drift_speed + INSTANCE_CUSTOM.r * drift_length, drift_length);
		offset = vec3(inward.x, 0.0, inward.y) * t;
		// shrink in and out at the ends of the loop so the reset never pops
		fade = smoothstep(0.0, 3.0, t) * (1.0 - smoothstep(drift_length - 3.0, drift_length, t));
	}
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - (inst + offset);
	to_cam.y = 0.0;
	float dist = length(to_cam);
	to_cam /= max(dist, 0.0001);
	vec3 right = vec3(to_cam.z, 0.0, -to_cam.x);

	float grow = 1.0 + clamp((dist - grow_start) / grow_range, 0.0, 1.0) * grow_amount;
	float height01 = VERTEX.y / (2.0 * sprite_size);
	float t_sway = TIME * sway_speed * (0.7 + INSTANCE_CUSTOM.g) + INSTANCE_CUSTOM.r * TAU;
	// two slow sines so the motion never looks like a metronome
	float sway = (sin(t_sway) + 0.4 * sin(t_sway * 2.3 + 1.7)) * sway_amount * height01 * height01;
	VERTEX = (right * (VERTEX.x + sway) + vec3(0.0, VERTEX.y, 0.0)) * grow * fade + offset;
	NORMAL = to_cam;
}

void fragment() {
	if (cell_uv.x < 0.0 || cell_uv.x > 1.0 || cell_uv.y < 0.0 || cell_uv.y > 1.0) {
		discard;
	}
	vec2 uv = (vec2(pose, pose_row) + cell_uv * 0.98 + 0.01) / vec2(frames, atlas_rows);
	vec4 c = texture(atlas, vec3(uv, layer));
	ALBEDO = debug_tint ? mix(c.rgb, debug_color, 0.7) : c.rgb * tint;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
