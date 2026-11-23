// Far-distance zombies: one triangle per zombie, carrying a posed zombie
// image (facing you, arms reaching) from the baked sprite sheet. The image
// sits in the bottom half of the triangle; the rest is cut away. Lit and
// tinted like the billboards (the alpha holds the tint group). The top of
// the triangle shifts gently
// so the crowd looks idle but restless. One MultiMesh, one draw call.
//
// Also used for the never-simulated filler crowd beyond the arena, with
// `drift` on: those shuffle slowly toward the centre, fade out, and loop.
//
// Per-instance data (INSTANCE_CUSTOM):
//   r = 0..1, picks the pose variant and the sway phase
//   g = sway speed jitter
//   b = model (texture array layer); its fraction is the share of pixels
//       to leave out during a cross-fade (zombie_dither.gdshaderinc)
//   a = tint seed 0..1 (picks the clothing colours)
// The instance transform is translation + uniform scale only.
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

#include "res://shaders/zombie_tint.gdshaderinc"
#include "res://shaders/zombie_dither.gdshaderinc"

// One layer per zombie model (see zombies/sprite_baker.gd).
uniform sampler2DArray albedo_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray normal_atlas : filter_linear_mipmap, repeat_disable;
uniform float cols = 10.0;
uniform float rows = 2.0;
uniform float pose_col = 8.0;    // first far pose cell
uniform float pose_row = 1.0;
uniform float pose_count = 2.0;
uniform float sprite_width = 1.333;  // metres covered by one cell
uniform float sprite_height = 2.0;
uniform float brightness = 1.0;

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
varying flat float drop;
varying flat float seed;
varying flat vec3 b_right;
varying flat vec3 b_fwd;

void vertex() {
	// Where this vertex sits inside the sprite cell (0..1 inside the image).
	cell_uv = vec2(VERTEX.x / sprite_width + 0.5, 1.0 - VERTEX.y / sprite_height);
	pose = floor(INSTANCE_CUSTOM.r * pose_count);
	layer = zombie_layer(INSTANCE_CUSTOM.b);
	drop = zombie_drop(INSTANCE_CUSTOM.b);
	seed = INSTANCE_CUSTOM.a;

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
	float height01 = VERTEX.y / (2.0 * sprite_height);
	float t_sway = TIME * sway_speed * (0.7 + INSTANCE_CUSTOM.g) + INSTANCE_CUSTOM.r * TAU;
	// two slow sines so the motion never looks like a metronome
	float sway = (sin(t_sway) + 0.4 * sin(t_sway * 2.3 + 1.7)) * sway_amount * height01 * height01;
	VERTEX = (right * (VERTEX.x + sway) + vec3(0.0, VERTEX.y, 0.0)) * grow * fade + offset;
	NORMAL = to_cam;
	b_right = right;
	b_fwd = to_cam;
}

void fragment() {
	if (cell_uv.x < 0.0 || cell_uv.x > 1.0 || cell_uv.y < 0.0 || cell_uv.y > 1.0) {
		discard;
	}
	if (drop > 0.0 && zombie_dither(FRAGCOORD.xy) >= 1.0 - drop) {
		discard;
	}
	vec2 uv = (vec2(pose_col + pose, pose_row) + cell_uv * 0.98 + 0.01) / vec2(cols, rows);
	vec4 c = texture(albedo_atlas, vec3(uv, layer));
	vec3 nm = texture(normal_atlas, vec3(uv, layer)).rgb;
	vec2 nxy = nm.xy * 2.0 - 1.0;
	float nz = sqrt(max(1.0 - dot(nxy, nxy), 0.0));
	vec3 n_world = b_right * nxy.x + vec3(0.0, nxy.y, 0.0) + b_fwd * nz;
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	vec3 albedo = zombie_tint(c.rgb, zombie_sprite_tint_group(c), seed) * brightness;
	ALBEDO = debug_tint ? mix(albedo, debug_color, 0.7) : albedo;
	ROUGHNESS = 0.9;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
