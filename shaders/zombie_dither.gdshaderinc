// Dithered cross-fade between zombie tiers (3D body, billboard, far
// triangle). No alpha blending: during a fade a zombie is drawn by two
// tiers at once, and each pixel is kept by exactly one of them, chosen by
// this fixed fine screen pattern (interleaved gradient noise). Depth stays
// correct and nothing needs sorting; at these sizes the pattern reads as a
// smooth fade. horde.gd sets how far along each fade is.
//
// The pairs use complementary tests on the same value:
//   3D body    keeps pixels where zombie_dither() <  fade (share shown)
//   billboard  keeps pixels where zombie_dither() >= drop (share left out)
//   far        keeps pixels where zombie_dither() <  1.0 - drop

float zombie_dither(vec2 frag_coord) {
	return fract(52.9829189 * fract(dot(floor(frag_coord), vec2(0.06711056, 0.00583715))));
}

// The sprite tiers carry the share to leave out in the fraction of the
// model index (INSTANCE_CUSTOM.b), scaled by 0.998 (DROP_SCALE in horde.gd).
float zombie_layer(float packed) {
	return floor(packed);
}

float zombie_drop(float packed) {
	return fract(packed) / 0.998;
}
