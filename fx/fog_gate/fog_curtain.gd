class_name FogCurtain
extends MeshInstance3D
## Visible mist across the boss gate, a child of [FogGate]: a faint invite while open, thick
## while the arena is sealed, gone once the boss is beaten (until the next run).

const SHADER: Shader = preload("res://fx/fog_gate/fog_curtain.gdshader")
const IDLE_OPACITY: float = 0.42
const SEALED_OPACITY: float = 0.78

var opacity: float = IDLE_OPACITY

var _material := ShaderMaterial.new()
var _defeated: bool = false


func _ready() -> void:
	_material.shader = SHADER
	_material.set_shader_parameter("haze_color", Palette.CANOPY_HAZE)
	_material.set_shader_parameter("moss_color", Palette.MOSS_BRIGHT)
	material_override = _material
	var gate := get_parent() as FogGate
	if gate != null:
		gate.sealed_changed.connect(_on_sealed_changed)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	GameState.run_reset.connect(_on_run_reset)
	_set_opacity(IDLE_OPACITY)


func _exit_tree() -> void:
	if EventBus.boss_defeated.is_connected(_on_boss_defeated):
		EventBus.boss_defeated.disconnect(_on_boss_defeated)
	if GameState.run_reset.is_connected(_on_run_reset):
		GameState.run_reset.disconnect(_on_run_reset)


func _on_sealed_changed(is_sealed: bool) -> void:
	# The gate unseals after a defeat; the mist must stay gone.
	if not _defeated:
		_set_opacity(SEALED_OPACITY if is_sealed else IDLE_OPACITY)


func _on_boss_defeated(_boss: Node) -> void:
	_defeated = true
	_set_opacity(0.0)


func _on_run_reset() -> void:
	_defeated = false
	_set_opacity(IDLE_OPACITY)


func _set_opacity(value: float) -> void:
	opacity = value
	visible = value > 0.0
	_material.set_shader_parameter("opacity", value)
