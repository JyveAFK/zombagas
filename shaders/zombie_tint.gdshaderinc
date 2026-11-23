// Per-zombie clothing colours, shared by the 3D zombies (zombie_body), the
// sprite baker (zombie_bake) and the sprite tiers (zombie_billboard,
// zombie_far), so a zombie keeps its colours when it changes tier.
//
// All zombies use one texture. tools/zombie_importer.gd compares it with
// the other textures in zombies/textures/ to find "tint groups": flat
// colour areas the model uses that change colour between textures (for the
// biker: trousers, shirt, vest). It stores each group's colour in the base
// texture and the colours the other textures use, and writes `tint_ids`, a
// small map of where in the texture each group is. Each zombie then picks
// its own colour per group from a random seed. Areas that only get lighter
// or darker between textures (the skin) are left alone.

const int TINT_MAX_GROUPS = 3;
const int TINT_MAX_COLORS = 4;

// Group number (1..3) per texture area, 0 elsewhere. Only the 3D zombies
// and the baker read it; the sprites carry the group in their normal sheet.
uniform sampler2D tint_ids : filter_nearest, repeat_enable;
uniform int tint_group_count = 0;
// Linear colour of each group in the base texture.
uniform vec3 tint_base[3];
// Up to TINT_MAX_COLORS linear colours per group, group-major.
uniform vec3 tint_colors[12];
uniform float tint_color_count[3];
// How far each zombie's colours drift from the texture colours.
uniform float tint_variation = 0.12;

// The colours above are linear. Forward+ and Mobile sample source_color
// textures as linear too; the Compatibility renderer works in sRGB, so
// compare and tint in sRGB there.
vec3 tint_space(vec3 lin) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return mix(lin * 12.92, 1.055 * pow(lin, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), lin));
#else
	return lin;
#endif
}

// True if `albedo` is (close to) group's base colour. Keeps decals inside a
// group's area (like the skull on the vest) and blended edges untinted.
bool tint_matches(vec3 albedo, int group, float tolerance) {
	if (group < 1 || group > tint_group_count) {
		return false;
	}
	return distance(sqrt(albedo), sqrt(tint_space(tint_base[group - 1]))) <= tolerance;
}

// Which group a 3D/baked texel belongs to: the id map says roughly where
// groups are, and the colour check trims them to the exact texels.
int zombie_tint_group(vec2 uv, vec3 albedo) {
	int id = int(round(texture(tint_ids, uv).r * 255.0));
	return tint_matches(albedo, id, 0.06) ? id : 0;
}

// Sprites: the group comes from the baked sheet's alpha. Filtering blends
// groups at their borders, so check the colour too (a little looser, for
// the sheet's compression).
int zombie_sprite_tint_group(vec4 sheet) {
	int id = clamp(int(round((sheet.a - 0.55) / 0.15)), 0, 3);
	return tint_matches(sheet.rgb, id, 0.14) ? id : 0;
}

float tint_hash(float x) {
	return fract(sin(x * 78.233) * 43758.5453);
}

// seed: 0..1 per zombie. group: 0 = untinted, 1..3.
vec3 zombie_tint(vec3 albedo, int group, float seed) {
	if (group < 1 || group > tint_group_count) {
		return albedo;
	}
	int g = group - 1;
	int n = max(int(tint_color_count[g]), 1);
	float h1 = tint_hash(seed * 13.7 + float(g) * 3.1);
	float h2 = tint_hash(h1 + 0.37);
	float h3 = tint_hash(h2 + 0.71);
	vec3 a = tint_space(tint_colors[g * TINT_MAX_COLORS + min(int(h1 * float(n)), n - 1)]);
	vec3 b = tint_space(tint_colors[g * TINT_MAX_COLORS + min(int(h2 * float(n)), n - 1)]);
	// a blend of two of the texture colours, a little lighter or darker
	vec3 target = mix(a, b, h3 * 0.4) * (1.0 + (h3 * 2.0 - 1.0) * tint_variation);
	return albedo * target / max(tint_space(tint_base[g]), vec3(0.002));
}
