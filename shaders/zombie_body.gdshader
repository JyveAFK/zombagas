// Full 3D zombies (zombies/zombie.tscn). One texture for every zombie;
// clothing colours vary per zombie through `tint_seed`, set by
// Zombie.set_tint_seed(). See zombie_tint.gdshaderinc.
// `fade` (Zombie.set_fade()) is how much of the body shows while it
// cross-fades with its billboard, see zombie_dither.gdshaderinc.
shader_type spatial;

#include "res://shaders/zombie_tint.gdshaderinc"
#include "res://shaders/zombie_dither.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform float roughness = 0.9;
instance uniform float tint_seed = 0.0;
instance uniform float fade = 1.0;

void fragment() {
	if (fade < 1.0 && zombie_dither(FRAGCOORD.xy) >= fade) {
		discard;
	}
	vec3 a = texture(albedo_texture, UV).rgb;
	ALBEDO = zombie_tint(a, zombie_tint_group(UV, a), tint_seed);
	ROUGHNESS = roughness;
}
