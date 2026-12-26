class_name ActorFigureGround
extends Node
## Per-actor figure-ground polish: a narrow, role-specific edge light and a small albedo
## tint, applied as instance-private surface overrides under the actor's model.
##
## The imported GLB meshes (and the `rim_light_pass.tres` they share) are never edited: each
## surface gets a duplicate of its effective material in `surface_override_material`, so the
## goblin variants and Grukk, which share one GLB, can read differently, and [method clear]
## restores the untouched originals exactly. One additive next pass per surface reuses
## `fx/shaders/rim_light.gdshader`; no extra rendering pass or light is added per prop.

enum Role { RANGER, SKIRMISHER, SPEAR, GRUKK, HUNTER }

const RIM_SHADER: Shader = preload("res://fx/shaders/rim_light.gdshader")

## Hand-authored per-role look. `tint` multiplies the surface albedo (hue shift of a few
## percent, never a brightening of the whole actor); `rim` is the shader's colour, strength,
## power and shadow floor. Colours come from [Palette] tokens.
const PROFILES: Dictionary = {
	Role.RANGER:
	{
		"tint": Color(1.0, 1.0, 1.0),
		"rim_color": Color(0.74, 0.86, 0.92),
		"rim_strength": 0.6,
		"rim_power": 2.3,
		"rim_floor": 0.6,
	},
	Role.SKIRMISHER:
	{
		"tint": Color(0.92, 1.0, 1.04),
		"rim_color": Color(0.70, 0.86, 0.90),
		"rim_strength": 0.4,
		"rim_power": 3.0,
		"rim_floor": 0.5,
	},
	Role.SPEAR:
	{
		"tint": Color(1.08, 0.98, 0.86),
		"rim_color": Color(0.95, 0.80, 0.48),
		"rim_strength": 0.4,
		"rim_power": 3.0,
		"rim_floor": 0.5,
	},
	Role.GRUKK:
	{
		"tint": Color(1.0, 1.0, 1.0),
		"rim_color": Color(0.80, 0.90, 0.94),
		"rim_strength": 0.5,
		"rim_power": 2.8,
		"rim_floor": 0.55,
	},
	# Warm grazing rim over a deep twilight tint, so Skarn never reads as Grukk.
	Role.HUNTER:
	{
		"tint": Color(0.74, 0.72, 0.90),
		"rim_color": Palette.BLANKET_OCHRE,
		"rim_strength": 0.6,
		"rim_power": 2.4,
		"rim_floor": 0.55,
	},
}

@export var role: Role = Role.RANGER
## The node whose MeshInstance3D descendants are treated; the parent actor when empty.
@export var model_path: NodePath = NodePath()

var _touched: Array[Dictionary] = []


func _ready() -> void:
	apply()


func _exit_tree() -> void:
	clear()


## Applies this role's look. Idempotent: it clears its own previous overrides first.
func apply() -> void:
	clear()
	var root: Node = get_node_or_null(model_path) if not model_path.is_empty() else get_parent()
	if root == null:
		return
	var profile: Dictionary = PROFILES[role]
	var rim: ShaderMaterial = make_rim(role)
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance: MeshInstance3D = node as MeshInstance3D
		if instance.mesh == null or instance.material_override != null:
			continue
		for surface: int in range(instance.mesh.get_surface_count()):
			var source: StandardMaterial3D = (
				instance.get_active_material(surface) as StandardMaterial3D
			)
			if source == null or instance.get_surface_override_material(surface) != null:
				continue
			var private: StandardMaterial3D = source.duplicate() as StandardMaterial3D
			private.albedo_color = source.albedo_color * (profile["tint"] as Color)
			private.next_pass = rim
			instance.set_surface_override_material(surface, private)
			_touched.append({"instance": instance, "surface": surface, "material": private})


## Drops every override this node made; the shared GLB materials were never modified.
func clear() -> void:
	for entry: Dictionary in _touched:
		var instance: MeshInstance3D = entry["instance"] as MeshInstance3D
		if not is_instance_valid(instance):
			continue
		var surface: int = entry["surface"]
		if instance.get_surface_override_material(surface) == entry["material"]:
			instance.set_surface_override_material(surface, null)
	_touched.clear()


## Number of surfaces currently carrying this node's override.
func override_count() -> int:
	return _touched.size()


static func make_rim(for_role: Role) -> ShaderMaterial:
	var profile: Dictionary = PROFILES[for_role]
	var rim := ShaderMaterial.new()
	rim.shader = RIM_SHADER
	rim.set_shader_parameter(&"rim_color", profile["rim_color"])
	rim.set_shader_parameter(&"rim_strength", profile["rim_strength"])
	rim.set_shader_parameter(&"rim_power", profile["rim_power"])
	rim.set_shader_parameter(&"rim_shadow_floor", profile["rim_floor"])
	return rim
