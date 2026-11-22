// Far-distance zombies: thin dark triangles that sway, drawn by one MultiMesh.
// At this range a zombie is a few pixels tall, and a swaying silhouette in
// the fog reads as "crowd" for almost no cost.
//
// Also used for the never-simulated filler crowd beyond the arena, with
// `drift` on: those shuffle slowly toward the centre, fade out, and loop.
//
// Per-instance data (INSTANCE_CUSTOM): r = sway phase 0..1, g = sway speed jitter.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 color : source_color = vec3(0.09, 0.1, 0.08);
uniform float sway_amount = 0.12;
uniform float sway_speed = 2.6;
uniform bool drift = false;
uniform float drift_length = 30.0;
uniform float drift_speed = 0.8;
uniform bool debug_tint = false;
uniform vec3 debug_color : source_color = vec3(0.2, 0.5, 1.0);

void vertex() {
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
	to_cam = normalize(to_cam + vec3(0.0001, 0.0, 0.0));
	vec3 right = vec3(to_cam.z, 0.0, -to_cam.x);
	float sway = sin(TIME * sway_speed * (0.7 + INSTANCE_CUSTOM.g) + INSTANCE_CUSTOM.r * TAU)
			* sway_amount * VERTEX.y;
	VERTEX = right * (VERTEX.x + sway) * fade + vec3(0.0, VERTEX.y * fade, 0.0) + offset;
	NORMAL = to_cam;
}

void fragment() {
	ALBEDO = debug_tint ? debug_color : color;
}
