// Mid-distance zombies: upright billboards showing a frame of the baked
// sprite sheet. One MultiMesh draws all of them in a single draw call.
//
// The sheet (see zombies/sprite_baker.gd) has five views. Which one shows
// depends on how the zombie is turned relative to the camera:
//   facing you         front walk cycle
//   slightly turned    off-angle walk cycle, mirrored for the other side
//   side on            one still frame, mirrored for the other side
//   facing away        one still frame
// The sprites are lit in game from a baked normal map, and get the same
// per-zombie clothing colours as the 3D zombies (zombie_tint.gdshaderinc).
// The colour sheet's alpha holds the tint group (see sprite_baker.gd).
//
// Per-instance data (INSTANCE_CUSTOM), written by horde.gd every frame:
//   r = walk-cycle frame index (0..frames-1), or 1000 for a zombie lying
//       on its back: then the quad lies flat on the ground, head behind
//       it, showing the lying_cell image (the reaching pose: arms over head)
//   g = zombie heading (yaw, radians; 0 faces -Z)
//   b = model (texture array layer); its fraction is the share of pixels
//       to leave out during a cross-fade (zombie_dither.gdshaderinc)
//   a = tint seed 0..1 (picks the clothing colours)
// The instance transform is translation + uniform scale only.
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

#include "res://shaders/zombie_tint.gdshaderinc"
#include "res://shaders/zombie_dither.gdshaderinc"

uniform sampler2DArray albedo_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray normal_atlas : filter_linear_mipmap, repeat_disable;
uniform float frames = 8.0;
uniform float cols = 10.0;
uniform float rows = 2.0;
// Angle limits (radians away from facing the camera) between the views.
uniform float front_limit = 0.3;
uniform float off_limit = 1.09;
uniform float side_limit = 2.36;
uniform vec2 lying_cell = vec2(8.0, 1.0);
uniform float brightness = 1.0;
uniform bool debug_tint = false;
uniform vec3 debug_color : source_color = vec3(1.0, 0.8, 0.1);

varying vec2 atlas_uv;
varying flat float layer;
varying flat float drop;
varying flat float seed;
varying flat float mirror;
varying flat vec3 b_right;
varying flat vec3 b_fwd;
varying flat vec3 b_up;

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	layer = zombie_layer(INSTANCE_CUSTOM.b);
	drop = zombie_drop(INSTANCE_CUSTOM.b);
	seed = INSTANCE_CUSTOM.a;
	if (INSTANCE_CUSTOM.r > 999.5) {
		// lying on its back: feet at the zombie's position, head behind it
		float yaw = INSTANCE_CUSTOM.g;
		vec3 back = vec3(sin(yaw), 0.0, cos(yaw));
		vec3 side = vec3(back.z, 0.0, -back.x);
		VERTEX = side * VERTEX.x + back * VERTEX.y + vec3(0.0, 0.06, 0.0);
		NORMAL = vec3(0.0, 1.0, 0.0);
		atlas_uv = (lying_cell + (UV * 0.98 + 0.01)) / vec2(cols, rows);
		mirror = 0.0;
		b_right = side;
		b_up = back;
		b_fwd = vec3(0.0, 1.0, 0.0);
	} else {
		vec3 to_cam = INV_VIEW_MATRIX[3].xyz - inst;
		to_cam.y = 0.0;
		to_cam = normalize(to_cam + vec3(0.0001, 0.0, 0.0));
		// Turn around the vertical axis only, so zombies stay upright when the
		// camera looks down on them.
		vec3 right = vec3(to_cam.z, 0.0, -to_cam.x);
		VERTEX = right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
		NORMAL = to_cam;

		// a = how far the zombie is turned away from facing us, -PI..PI
		float view_angle = atan(to_cam.x, to_cam.z);
		float a = mod(INSTANCE_CUSTOM.g - view_angle, TAU) - PI;
		float aa = abs(a);
		float frame = mod(floor(INSTANCE_CUSTOM.r + 0.5), frames);
		vec2 cell;
		mirror = a < 0.0 ? 1.0 : 0.0;
		if (aa < front_limit) {
			cell = vec2(frame, 0.0);
			mirror = 0.0;
		} else if (aa < off_limit) {
			cell = vec2(frame, 1.0);
		} else if (aa < side_limit) {
			cell = vec2(frames, 0.0);
		} else {
			cell = vec2(frames + 1.0, 0.0);
			mirror = 0.0;
		}
		// inset a touch so linear filtering never samples the neighbouring cell
		vec2 cell_uv = UV * 0.98 + 0.01;
		if (mirror > 0.5) {
			cell_uv.x = 1.0 - cell_uv.x;
		}
		atlas_uv = (cell + cell_uv) / vec2(cols, rows);
		b_right = right;
		b_up = vec3(0.0, 1.0, 0.0);
		b_fwd = to_cam;
	}
}

void fragment() {
	if (drop > 0.0 && zombie_dither(FRAGCOORD.xy) < drop) {
		discard;
	}
	vec4 c = texture(albedo_atlas, vec3(atlas_uv, layer));
	vec3 nm = texture(normal_atlas, vec3(atlas_uv, layer)).rgb;
	vec2 nxy = nm.xy * 2.0 - 1.0;
	if (mirror > 0.5) {
		nxy.x = -nxy.x;
	}
	float nz = sqrt(max(1.0 - dot(nxy, nxy), 0.0));
	vec3 n_world = b_right * nxy.x + b_up * nxy.y + b_fwd * nz;
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);
	vec3 albedo = zombie_tint(c.rgb, zombie_sprite_tint_group(c), seed) * brightness;
	ALBEDO = debug_tint ? mix(albedo, debug_color, 0.65) : albedo;
	ROUGHNESS = 0.9;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
