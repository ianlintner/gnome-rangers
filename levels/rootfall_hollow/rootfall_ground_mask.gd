class_name RootfallGroundMask
extends RefCounted
## Deterministic ground-blend mask for Rootfall Hollow's forest floor.
##
## One RGB image covers [member RootfallLayout.GROUND_RECT] at [constant PIXELS_PER_METRE]. The
## floor shader (`fx/shaders/forest_floor.gdshader`) reads it in world space, so the trail,
## the leaf-litter shoulders and the quiet arena are soft gradients instead of decal rectangles.
##   R = trail: bare earth on the path centreline, feathered out to nothing.
##   G = litter: leaf-litter shoulders beside the trail (zero on the trail and in the arena).
##   B = calm: 1 inside the boss arena, fading out; the shader flattens detail there.
## Edges are bent by hash-based value noise (no RNG state, no platform-dependent noise), so the
## same layout always yields byte-identical pixels.

const PIXELS_PER_METRE: float = 1.0
const NOISE_SEED: int = 7717
## Trail: full strength inside TRAIL_CORE metres of the centreline, gone by TRAIL_EDGE.
const TRAIL_CORE: float = 1.2
const TRAIL_EDGE: float = 5.6
## Litter shoulders: fade in past the trail, fade out by LITTER_OUTER.
const LITTER_INNER: float = 2.2
const LITTER_PEAK: float = 5.5
const LITTER_OUTER: float = 15.0
## Arena calm: full inside ARENA_RADIUS - CALM_INNER, zero beyond ARENA_RADIUS + CALM_OUTER.
const CALM_INNER: float = 2.0
const CALM_OUTER: float = 8.0


## Pixel size of the mask for the shipped ground rectangle.
static func image_size() -> Vector2i:
	var rect: Rect2 = RootfallLayout.GROUND_RECT
	return Vector2i(
		int(ceilf(rect.size.x * PIXELS_PER_METRE)), int(ceilf(rect.size.y * PIXELS_PER_METRE))
	)


## Builds the mask image. Same layout and seed, same bytes.
static func build_image() -> Image:
	var size: Vector2i = image_size()
	var rect: Rect2 = RootfallLayout.GROUND_RECT
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	for y: int in range(size.y):
		for x: int in range(size.x):
			var point := Vector2(
				rect.position.x + (float(x) + 0.5) / PIXELS_PER_METRE,
				rect.position.y + (float(y) + 0.5) / PIXELS_PER_METRE
			)
			image.set_pixel(x, y, sample(point))
	return image


## Mask value at a world XZ point (R trail, G litter, B calm; all 0..1).
static func sample(point: Vector2) -> Color:
	var arena_centre := Vector2(RootfallLayout.ARENA_CENTER.x, RootfallLayout.ARENA_CENTER.z)
	var calm: float = (
		1.0
		- smoothstep(
			RootfallLayout.ARENA_RADIUS - CALM_INNER,
			RootfallLayout.ARENA_RADIUS + CALM_OUTER,
			point.distance_to(arena_centre)
		)
	)
	# Bend the distance by low-frequency noise so the feather meanders like worn earth.
	var wobble: float = (value_noise(point * 0.11) - 0.5) * 2.0
	var distance: float = maxf(RootfallLayout.distance_to_path(point) + wobble, 0.0)
	var trail: float = 1.0 - smoothstep(TRAIL_CORE, TRAIL_EDGE, distance)
	var patchy: float = 0.55 + 0.45 * value_noise(point * 0.07 + Vector2(31.0, 17.0))
	var litter: float = (
		smoothstep(LITTER_INNER, LITTER_PEAK, distance)
		* (1.0 - smoothstep(LITTER_PEAK, LITTER_OUTER, distance))
		* patchy
	)
	return Color(trail * (1.0 - calm), litter * (1.0 - calm), calm)


## Smooth 0..1 value noise on the integer lattice with a quintic fade.
static func value_noise(point: Vector2) -> float:
	var cell := Vector2i(floori(point.x), floori(point.y))
	var local := Vector2(point.x - float(cell.x), point.y - float(cell.y))
	var fade := Vector2(_fade(local.x), _fade(local.y))
	var top: float = lerpf(_lattice(cell.x, cell.y), _lattice(cell.x + 1, cell.y), fade.x)
	var bottom: float = lerpf(
		_lattice(cell.x, cell.y + 1), _lattice(cell.x + 1, cell.y + 1), fade.x
	)
	return lerpf(top, bottom, fade.y)


static func _fade(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


## Integer hash to 0..1 (no RandomNumberGenerator, so no engine-version dependence).
static func _lattice(x: int, y: int) -> float:
	var h: int = (x * 374761393 + y * 668265263 + NOISE_SEED * 1274126177) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0
