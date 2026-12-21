// Ambient light inside a generated tree's crown (item-183, 2026-12-20).
// Generated trees (tools/trees/glb.py) carry UV2 = (sky, 1): `sky` is the share
// of open sky a vertex sees through the crown's leaves, baked offline. 0.3.1's
// trees were a few flat sheets lit by the sky term alone. A real crown is lit
// from inside by light passing through and between its leaves, so the inner
// leaves are a warm, darker green rather than the blue-gray of open sky, and the
// crown reads as one mass from above instead of a gray clutter of cards.
// Included by zig_model.gdshaderinc. Uses hemi() and the globals of common.

const float CROWN_MIN = 0.42;  // ambient left at the heart of a crown

// Mip level of the albedo texture at `uv`. Call it in uniform control flow:
// derivatives taken inside a branch that differs between neighboring pixels
// are undefined. crown_alpha used to take them under `if (leaf)`, a per-texel
// test, and Intel's driver gave the depth prepass and the color pass different
// answers there. A leaf pixel the prepass kept and the color pass cut out left
// a hole showing the clear color: the cream (by day) and blue-gray (evening)
// specks Matt saw sparkle in the crowns (2026-12-20).
float tree_lod(vec2 uv) {
	vec2 size = vec2(textureSize(albedo_tex, 0));
	vec2 dx = dFdx(uv * size);
	vec2 dy = dFdy(uv * size);
	return max(0.0, 0.5 * log2(max(max(dot(dx, dx), dot(dy, dy)), 1e-8)));
}

// Leaf cards are cut out at a fixed alpha. Plain mipmaps average the card's
// gaps into its leaves, so a distant crown loses its leaves to the cutoff and
// shows its branches, a lavender-gray skeleton. Raise alpha with the mip level
// so the leaves keep their cover (Golus's coverage fix in the shader).
float crown_alpha(float alpha, float lod) {
	return alpha * (1.0 + lod * 0.3);
}

// A generated tree's texture holds the leaf card in its left half and bark in
// its right (tools/trees/glb.py), and the sampler repeats. At the coarse mip
// levels of a distant crown, bilinear filtering at a card's edge reached across
// the seam (or wrapped round) into bark, which passed the cutoff as thin brown
// lines along the cards. Keep each sample half a coarse texel inside its own
// half. The card's own margin is transparent, so nothing of the leaf is lost.
vec4 tree_dye(vec2 uv) {
	vec2 du = dFdx(uv);
	vec2 dv = dFdy(uv);
	float lod = tree_lod(uv);
	if (surf_uv2.y <= 0.5) return textureGrad(albedo_tex, uv, du, dv);
	vec2 size = vec2(textureSize(albedo_tex, 0));
	float h = min(0.035, (0.5 * exp2(lod) + 0.5) / size.x);
	float lo = uv.x < 0.5 ? 0.0 : 0.5;
	vec2 q = vec2(clamp(uv.x, lo + h, lo + 0.5 - h), uv.y);
	return textureGrad(albedo_tex, q, du, dv);
}

void crown_light(inout vec3 ambient, inout float alpha, float lod, vec3 wn, float sky, bool leaf) {
	if (leaf) alpha = crown_alpha(alpha, lod);
	sky = clamp(sky, 0.0, 1.0);
	// Leaves are thin: shade them by where they sit in the crown, mostly upward,
	// not by which way each little card happens to face.
	vec3 n = leaf ? normalize(wn * 0.45 + vec3(0.0, 0.8, 0.0)) : wn;
	vec3 open = hemi(n);
	// Light that comes through leaves: the sky's brightness, warmed and greened.
	float sky_level = dot(amb_sky, vec3(0.30, 0.55, 0.15));
	vec3 through = amb_ground * 0.55 + vec3(0.78, 0.92, 0.55) * sky_level * 0.55;
	ambient = mix(through, open, smoothstep(0.15, 0.9, sky)) * mix(CROWN_MIN, 1.0, sky);
}
