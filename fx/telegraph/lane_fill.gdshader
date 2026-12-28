shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, blend_mix, depth_draw_opaque;
// The filling part of a lane telegraph: the mesh covers the whole lane and everything past
// `reach` metres (UV.x) is discarded. Colours match the lane edge's StandardMaterial3D.

uniform vec4 albedo : source_color = vec4(1.0);
uniform vec3 emission : source_color = vec3(0.0);
uniform float energy = 1.8;
uniform float reach = 0.01;

void fragment() {
	if (UV.x > reach) {
		discard;
	}
	ALBEDO = albedo.rgb;
	ALPHA = albedo.a;
	EMISSION = emission * energy;
}
