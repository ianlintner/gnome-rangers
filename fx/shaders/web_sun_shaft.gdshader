shader_type spatial;
// Browser tier: a soft flat shaft of sunlight. Fades at its edges, when seen edge-on and close
// to the camera, so it never reads as a card.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 shaft_color : source_color = vec4(1.0, 0.86, 0.55, 0.12);

void fragment() {
	float across = smoothstep(0.0, 0.5, 0.5 - abs(UV.x - 0.5));
	float along = smoothstep(0.0, 0.45, UV.y) * (1.0 - smoothstep(0.8, 1.0, UV.y));
	float facing = smoothstep(0.1, 0.6, abs(dot(normalize(NORMAL), normalize(VIEW))));
	float near = smoothstep(6.0, 22.0, length(VERTEX));
	ALBEDO = shaft_color.rgb;
	ALPHA = shaft_color.a * across * along * facing * near;
}
