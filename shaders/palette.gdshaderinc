// Looks supplies raw sRGB swatches for the texture arrays before tex_to_lin.
uniform vec3 grass_leaf;
uniform vec3 dry_grass;

// Preserve the fine pattern around the leaf midtone as the grass dries.
vec3 grass_color(vec3 c, float patch, float dryness) {
	float season = dry_season * mix(0.35, 0.75, patch);
	return mix(c, dry_grass * (c.g / grass_leaf.g), mix(dryness, 1.0, season));
}
