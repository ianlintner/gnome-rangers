shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// Living mist across Rootfall's boss gate: two noise layers scrolling against each other.
// Unshaded and independent of volumetric fog, so DEV and HIGH read the same.
// Colours are supplied by fog_curtain.gd from Palette.

uniform vec3 haze_color : source_color;
uniform vec3 moss_color : source_color;
uniform float opacity : hint_range(0.0, 1.0) = 0.42;
uniform vec2 noise_scale = vec2(5.0, 3.0);
uniform float scroll_speed = 0.35;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	return mix(
		mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
		mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	float t = TIME * scroll_speed;
	float slow = value_noise(UV * noise_scale + vec2(t * 0.6, t));
	float fine = value_noise(UV * noise_scale * 2.3 + vec2(-t, t * 0.7));
	float mist = smoothstep(0.2, 0.8, slow * 0.65 + fine * 0.35);
	// UV.y runs 0 (top) to 1 (ground).
	float edges = smoothstep(0.0, 0.12, UV.x) * smoothstep(0.0, 0.12, 1.0 - UV.x);
	float ends = smoothstep(0.0, 0.18, UV.y) * smoothstep(0.0, 0.08, 1.0 - UV.y);
	// Mostly pale haze with mossy eddies, so it stands out against the dark gate rocks.
	ALBEDO = mix(moss_color, haze_color, 0.35 + 0.65 * mist) * 1.2;
	ALPHA = clamp(opacity * (1.1 + 0.5 * mist) * edges * ends, 0.0, 1.0);
}
