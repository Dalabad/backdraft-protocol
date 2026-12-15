// One cloud field over the whole town, shared by the ground and building shaders (cloud
// shadows) and by cloud_layer.gdshader (the see-through clouds above the town).
// scripts/fx/cloud_fx.gd sets the global values every frame:
//   cloud_noise_tex  seamless fbm noise (noise_tex.gd), one tile = CLOUD_PERIOD metres
//   cloud_offset     how far the wind has carried the field (m, wrapped to CLOUD_PERIOD)
//   cloud_cover      0 = fair sky (scattered clouds) .. 1 = overcast storm sky
//   cloud_dark       how much a full cloud darkens what lies in its shadow (0 = no shadows)
//   cloud_sun_shift  ground -> cloud offset along the light, so each shadow lies under its cloud
global uniform sampler2D cloud_noise_tex : repeat_enable, filter_linear_mipmap;
global uniform vec2 cloud_offset;
global uniform float cloud_cover;
global uniform float cloud_dark;
global uniform vec2 cloud_sun_shift;

const float CLOUD_PERIOD = 512.0;  // keep equal to cloud_fx.gd PERIOD

// 0 = clear sky, 1 = inside a thick cloud, at world position xz. A slow warp of the
// coordinates (the same noise, shifted and turned) gives the cells soft, billowing outlines.
float cloud_density(vec2 xz) {
	vec2 uv = (xz + cloud_offset) / CLOUD_PERIOD;
	// Whole-tile scales only, so the field still tiles when cloud_offset wraps.
	vec2 warp = vec2(texture(cloud_noise_tex, uv + vec2(0.37, 0.11)).r,
		texture(cloud_noise_tex, vec2(uv.y, -uv.x) + vec2(0.71, 0.53)).r) - 0.5;
	float n = texture(cloud_noise_tex, uv + warp * 0.012).r;
	float lo = mix(0.56, 0.18, cloud_cover);
	return smoothstep(lo, lo + 0.26, n);
}

// Brightness factor for a surface at xz: 1 in the open, lower in a cloud's shadow.
float cloud_shade(vec2 xz) {
	return 1.0 - cloud_dark * cloud_density(xz + cloud_sun_shift);
}
