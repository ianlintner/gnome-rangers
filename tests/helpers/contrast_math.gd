class_name ContrastMath
extends RefCounted
## WCAG 2 contrast helpers for the HUD readability tests.


static func _linear(channel: float) -> float:
	if channel <= 0.03928:
		return channel / 12.92
	return pow((channel + 0.055) / 1.055, 2.4)


static func luminance(color: Color) -> float:
	return 0.2126 * _linear(color.r) + 0.7152 * _linear(color.g) + 0.0722 * _linear(color.b)


static func ratio(foreground: Color, background: Color) -> float:
	var light: float = maxf(luminance(foreground), luminance(background))
	var dark: float = minf(luminance(foreground), luminance(background))
	return (light + 0.05) / (dark + 0.05)


## The backing as it looks over the brightest possible scene (white). A backing that
## passes against this passes against everything the game can draw behind it.
static func worst_case_backing(backing: Color) -> Color:
	var over: Color = Color.WHITE
	return Color(
		backing.r * backing.a + over.r * (1.0 - backing.a),
		backing.g * backing.a + over.g * (1.0 - backing.a),
		backing.b * backing.a + over.b * (1.0 - backing.a),
		1.0
	)
