shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled, fog_disabled, ambient_light_disabled;
// Dedicated black-cat fur. The HIGH-tier sky/SDFGI/volumetric fog lifts a plain
// StandardMaterial3D to ~0.3-0.4 luminance even with a black albedo, which reads
// as tan leather. Scene-lit diffuse plus a small in-material rim keeps the cat
// black while preserving the silhouette against the pale ground.

uniform sampler2D albedo : source_color;
uniform vec3 tint : source_color = vec3(0.10, 0.11, 0.13);
uniform vec3 rim_color : source_color = vec3(0.62, 0.75, 0.80);
uniform float rim_strength : hint_range(0.0, 1.0) = 0.42;
uniform float rim_power : hint_range(0.5, 8.0) = 4.0;

void fragment() {
	vec3 base = texture(albedo, UV).rgb * tint;
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), rim_power);
	ALBEDO = base;
	EMISSION = rim_color * fresnel * rim_strength;
}
