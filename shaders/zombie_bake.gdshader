// Used only by the sprite baker (zombies/sprite_baker.gd). Draws the zombie
// unlit, so the sprites carry no baked lighting and get lit in game instead.
//   colour pass: the texture as it is
//   normal pass: view-space normal in red/green, tint group / 3 in blue
shader_type spatial;
render_mode unshaded;

#include "res://shaders/zombie_tint.gdshaderinc"

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform bool normal_pass = false;
// Forward+ converts the result from linear to sRGB on output, so data is
// encoded in reverse to read back exactly. The Compatibility renderer
// doesn't convert here; the baker measures which one applies.
uniform bool output_to_srgb = true;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void fragment() {
	if (normal_pass) {
		vec3 n = normalize(NORMAL);
		vec3 a = texture(albedo_texture, UV).rgb;
		float group = float(zombie_tint_group(UV, a)) / 3.0;
		vec3 enc = vec3(n.xy * 0.5 + 0.5, group);
		ALBEDO = output_to_srgb ? to_linear(enc) : enc;
	} else {
		ALBEDO = texture(albedo_texture, UV).rgb;
	}
}
