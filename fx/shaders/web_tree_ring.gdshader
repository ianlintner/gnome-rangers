shader_type spatial;
// Browser tier: one painted woodland silhouette per card (trunk, scalloped crown,
// undergrowth), varied by the card's position. Unshaded and fogged, so the rings soften
// with distance.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform vec3 tree_color : source_color = vec3(0.3, 0.36, 0.24);

varying flat float seed;

void vertex() {
	seed = fract(sin(dot(MODEL_MATRIX[3].xz, vec2(12.9898, 78.233))) * 43758.5453);
}

float blob(vec2 p, vec2 centre, float radius) {
	// The card is twice as tall as wide.
	vec2 d = (p - centre) * vec2(1.0, 2.0);
	// atan(0, 0) is undefined in GLSL ES; the blob's centre takes angle zero.
	float angle = atan(d.y, d == vec2(0.0) ? 1.0 : d.x);
	float scallop = 0.025 * sin(angle * 9.0 + seed * 30.0);
	return step(length(d), radius + scallop);
}

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 1.0 - UV.y);
	float lean = sin(p.y * 3.0 + seed * 6.0) * 0.025;
	float width = mix(0.09, 0.03, p.y) + 0.07 * (1.0 - smoothstep(0.0, 0.1, p.y));
	float shape = step(abs(p.x - lean), width) * step(p.y, 0.8);
	shape = max(shape, blob(p, vec2(lean, 0.8), 0.34));
	shape = max(shape, blob(p, vec2(-0.2 + 0.06 * seed, 0.68), 0.26));
	shape = max(shape, blob(p, vec2(0.22 - 0.08 * seed, 0.72), 0.24));
	shape = max(shape, step(p.y, 0.07 + 0.03 * sin(p.x * 23.0 + seed * 40.0)));
	if (shape < 0.5) {
		discard;
	}
	ALBEDO = tree_color * mix(0.82, 1.18, p.y);
}
