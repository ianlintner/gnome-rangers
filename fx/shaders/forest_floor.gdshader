shader_type spatial;
// Rootfall Hollow forest floor: one continuous world-space surface instead of a plane with
// leaf-litter decals on top. Blends the credited forrest_ground_01 (moss and soil) with
// leaves_forest_ground (litter) using the baked RootfallGroundMask (R trail, G litter, B arena
// calm). No new textures: both sets are the existing Poly Haven files.

uniform sampler2D ground_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ground_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D ground_rough : hint_roughness_r, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D litter_albedo : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D litter_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D litter_rough : hint_roughness_r, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D blend_mask : filter_linear, repeat_disable;

/// World XZ rectangle the mask covers: x, z of the corner, then width and depth.
uniform vec4 mask_rect = vec4(-90.0, -350.0, 180.0, 400.0);
/// Tiles per metre of the ground set; the second sample runs at a rotated, coarser scale.
uniform float ground_scale = 0.18;
uniform float litter_scale = 0.14;
uniform vec3 ground_tint : source_color = vec3(0.8, 0.74, 0.62);
uniform vec3 litter_tint : source_color = vec3(0.75, 0.62, 0.45);
uniform vec3 trail_tint : source_color = vec3(0.44, 0.34, 0.24);
/// Normal-map strength near the camera, and the share of it kept far away / in the arena.
uniform float normal_near = 1.0;
uniform float normal_far_share = 0.2;
uniform float normal_fade_begin = 12.0;
uniform float normal_fade_end = 45.0;
uniform float arena_normal_share = 0.35;
/// Browser tier only (see WebAtmosphere): dappled shade under the crowns, over `mask_rect`.
/// Zero leaves the surface exactly as it was.
uniform float crown_shade_strength = 0.0;
uniform sampler2D crown_shade_mask : hint_default_white, filter_linear, repeat_disable;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec2 rotate30(vec2 p) {
	return vec2(0.866 * p.x - 0.5 * p.y, 0.5 * p.x + 0.866 * p.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 xz = world_pos.xz;
	vec2 mask_uv = (xz - mask_rect.xy) / mask_rect.zw;
	vec3 mask = texture(blend_mask, mask_uv).rgb;
	float trail = mask.r;
	float litter = mask.g;
	float calm = mask.b;

	// Two scales per set, mixed by a very low-frequency noise: breaks the repeat without
	// adding any hard edge.
	float macro = smoothstep(0.25, 0.75, value_noise(xz * 0.045));
	vec2 g1 = xz * ground_scale;
	vec2 g2 = rotate30(xz) * ground_scale * 0.37;
	vec2 l1 = xz * litter_scale;
	vec2 l2 = rotate30(xz) * litter_scale * 0.43;

	vec3 ground = mix(texture(ground_albedo, g1).rgb, texture(ground_albedo, g2).rgb, macro) * ground_tint;
	vec3 leaves = mix(texture(litter_albedo, l1).rgb, texture(litter_albedo, l2).rgb, macro) * litter_tint;
	// Bare earth: the same ground texture pulled toward a flat soil colour, so the trail reads
	// as a calm brown ribbon rather than a second pattern.
	float ground_luma = dot(ground, vec3(0.299, 0.587, 0.114));
	vec3 earth = mix(vec3(ground_luma), ground, 0.55) * trail_tint * 1.9;

	vec3 albedo = mix(ground, leaves, litter * 0.85);
	albedo = mix(albedo, earth, trail);
	// Quiet arena: even the base texture is pulled toward its own average luma.
	albedo = mix(albedo, mix(vec3(dot(albedo, vec3(0.299, 0.587, 0.114))), albedo, 0.7), calm);

	vec3 n_ground = mix(texture(ground_normal, g1).rgb, texture(ground_normal, g2).rgb, macro);
	vec3 n_leaves = mix(texture(litter_normal, l1).rgb, texture(litter_normal, l2).rgb, macro);
	vec3 n_mix = mix(n_ground, n_leaves, litter);
	// Trail is smoother: flatten its normal toward straight up.
	n_mix = mix(n_mix, vec3(0.5, 0.5, 1.0), trail * 0.5);

	float dist = length(VERTEX);
	float far_share = mix(1.0, normal_far_share, smoothstep(normal_fade_begin, normal_fade_end, dist));
	float depth = normal_near * far_share * mix(1.0, arena_normal_share, calm);

	float rough_ground = mix(texture(ground_rough, g1).r, texture(ground_rough, g2).r, macro);
	float rough_leaves = mix(texture(litter_rough, l1).r, texture(litter_rough, l2).r, macro);

	if (crown_shade_strength > 0.0) {
		float shade = 1.0 - texture(crown_shade_mask, mask_uv).r;
		float dapple = smoothstep(0.35, 0.7, value_noise(xz * 0.55) * 0.65 + value_noise(xz * 1.7) * 0.35);
		float amount = crown_shade_strength * shade * (1.0 - 0.8 * dapple);
		albedo *= mix(vec3(1.0), vec3(0.42, 0.52, 0.5), amount);
	}

	ALBEDO = albedo;
	ROUGHNESS = clamp(mix(rough_ground, rough_leaves, litter), 0.0, 1.0);
	NORMAL_MAP = n_mix;
	NORMAL_MAP_DEPTH = depth;
}
