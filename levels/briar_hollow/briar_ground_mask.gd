class_name BriarGroundMask
extends RefCounted
## Deterministic ground-blend mask for Briar Hollow: the [RootfallGroundMask] recipe (R trail,
## G leaf litter, B calm arena) sampled over [BriarLayout].


static func build_image() -> Image:
	var rect: Rect2 = BriarLayout.GROUND_RECT
	var density: float = RootfallGroundMask.PIXELS_PER_METRE
	var size := Vector2i(int(ceilf(rect.size.x * density)), int(ceilf(rect.size.y * density)))
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	for y: int in range(size.y):
		for x: int in range(size.x):
			var offset := Vector2(float(x) + 0.5, float(y) + 0.5) / density
			image.set_pixel(x, y, sample(rect.position + offset))
	return image


static func sample(point: Vector2) -> Color:
	var centre := Vector2(BriarLayout.ARENA_CENTER.x, BriarLayout.ARENA_CENTER.z)
	var calm: float = (
		1.0
		- smoothstep(
			BriarLayout.ARENA_RADIUS - RootfallGroundMask.CALM_INNER,
			BriarLayout.ARENA_RADIUS + RootfallGroundMask.CALM_OUTER,
			point.distance_to(centre)
		)
	)
	var wobble: float = (RootfallGroundMask.value_noise(point * 0.11) - 0.5) * 2.0
	var distance: float = maxf(BriarLayout.distance_to_path(point) + wobble, 0.0)
	var trail: float = (
		1.0 - smoothstep(RootfallGroundMask.TRAIL_CORE, RootfallGroundMask.TRAIL_EDGE, distance)
	)
	var patchy: float = (
		0.55 + 0.45 * RootfallGroundMask.value_noise(point * 0.07 + Vector2(31.0, 17.0))
	)
	var litter: float = (
		smoothstep(RootfallGroundMask.LITTER_INNER, RootfallGroundMask.LITTER_PEAK, distance)
		* (
			1.0
			- smoothstep(RootfallGroundMask.LITTER_PEAK, RootfallGroundMask.LITTER_OUTER, distance)
		)
		* patchy
	)
	return Color(trail * (1.0 - calm), litter * (1.0 - calm), calm)
