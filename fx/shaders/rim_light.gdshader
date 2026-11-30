shader_type spatial;
render_mode blend_add, cull_back, depth_draw_never, specular_disabled;
// Shared rim-light next pass for dark actors (black cat, orc). Scene-lit grazing
// sheen: the additive pass is modulated by lighting, and a small emission floor
// keeps the edge readable in canopy shadow. A shadow-independent additive rim
// washes a near-black albedo pale; do not use one here.

uniform vec4 rim_color : source_color = vec4(0.8863, 0.9020, 0.8353, 1.0); // Palette.RIM_LIGHT
uniform float rim_strength : hint_range(0.0, 2.0) = 0.18;
uniform float rim_power : hint_range(0.5, 8.0) = 4.0;
uniform float rim_shadow_floor : hint_range(0.0, 1.0) = 0.4;

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	vec3 rim = rim_color.rgb * fresnel * rim_strength;
	// The default light() path modulates ALBEDO by scene light; EMISSION supplies
	// only a small floor so the outline survives deep canopy shadow.
	ALBEDO = rim;
	EMISSION = rim * rim_shadow_floor;
}
