shader_type canvas_item;
// Red edges when the player is hurt (GameHud's HurtFlash). intensity is set
// from code; low_health adds a slow pulse when health is low.

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float low_health : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(0.55, 0.0, 0.0, 1.0);

void fragment() {
	vec2 offset = (UV - 0.5) * vec2(1.6, 1.0);
	float edge = smoothstep(0.35, 0.95, length(offset));
	float pulse = low_health * (0.55 + 0.45 * sin(TIME * 4.0));
	COLOR = vec4(tint.rgb, edge * clamp(intensity + pulse * 0.6, 0.0, 1.0));
}
