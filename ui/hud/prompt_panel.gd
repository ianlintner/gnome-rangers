class_name PromptPanel
extends PanelContainer

## One-line context prompts. Every input comes from EventBus state; this panel
## never inspects scene paths or polls gameplay nodes.
##
## Priority: failed lock > timed fog note > interaction > mount > lock-on > whistle.
## Action prompts carry the live keyboard and gamepad binding, read from InputMap
## each time the panel refreshes, so a rebound key shows without a restart.

const WHISTLE := "Whistle for your cat"
const MOUNT := "Mount"
const FOG := "The fog gate seals the arena"
const LOCK := "Lock on"

const PROMPT_SIZE: int = 18
## How often a visible prompt re-reads its bindings from InputMap.
const REBIND_POLL_SECONDS: float = 0.25
## Near-opaque so the text keeps its contrast over any scene behind the panel.
const BACKING_ALPHA: float = 0.94

## Seconds the fog-gate note stays on screen after `boss_engaged`.
@export var fog_prompt_duration: float = 6.0

var _gameplay_active := true
var _lesson_owns_interact := false
var _pad := false
var _label: Label
var _fog_left: float = 0.0
var _hint_left: float = 0.0
var _hint: String = ""
var _rebind_left: float = 0.0
var _mount_available: bool = false
var _mount_in_range: bool = false
var _mounted: bool = false
var _lock_candidate: bool = false
var _locked: bool = false
var _interactable: Node = null
var _action: StringName = &""
var _verb: String = ""


func _ready() -> void:
	_label = Label.new()
	_label.name = "Prompt"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", PROMPT_SIZE)
	_label.add_theme_color_override("font_color", Palette.RIM_LIGHT)
	add_child(_label)
	var backing := StyleBoxFlat.new()
	backing.bg_color = backing_color()
	backing.border_color = Palette.LEATHER
	backing.set_border_width_all(2)
	backing.set_corner_radius_all(3)
	backing.content_margin_left = 12.0
	backing.content_margin_right = 12.0
	backing.content_margin_top = 4.0
	backing.content_margin_bottom = 4.0
	add_theme_stylebox_override("panel", backing)
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -230.0
	offset_right = 230.0
	offset_top = -156.0
	offset_bottom = -112.0

	EventBus.interaction_target_changed.connect(_on_interaction_target_changed)
	EventBus.mount_prompt_changed.connect(_on_mount_prompt_changed)
	EventBus.mount_mounted.connect(_on_mount_mounted)
	EventBus.mount_dismounted.connect(_on_mount_dismounted)
	EventBus.lock_candidate_changed.connect(_on_lock_candidate_changed)
	EventBus.lock_unavailable.connect(_on_lock_unavailable)
	EventBus.lock_on_changed.connect(_on_lock_on_changed)
	EventBus.boss_engaged.connect(_on_boss_engaged)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.player_died.connect(reset)
	GameState.run_reset.connect(reset)
	_refresh()


func _process(delta: float) -> void:
	if _hint_left > 0.0 or _fog_left > 0.0:
		_hint_left = maxf(_hint_left - delta, 0.0)
		_fog_left = maxf(_fog_left - delta, 0.0)
		_refresh()
	elif visible:
		# Bindings can change while a prompt is up; re-read them a few times a second
		# rather than every frame (the lookup walks InputMap and builds strings).
		_rebind_left -= delta
		if _rebind_left <= 0.0:
			_rebind_left = REBIND_POLL_SECONDS
			_render()


static func backing_color() -> Color:
	var color: Color = Palette.PANEL_BACKING
	color.a = BACKING_ALPHA
	return color


## Bracketed keyboard and gamepad bindings of `action`, e.g. "[E] / [A]".
static func binding_hint(action: StringName, pad_first := false) -> String:
	var keyboard: String = ControlsCard.glyphs_for_actions([action], false)
	var pad: String = ControlsCard.glyphs_for_actions([action], true)
	var parts: Array[String] = []
	if not keyboard.is_empty():
		parts.append("[%s]" % keyboard)
	if not pad.is_empty():
		parts.append("[%s]" % pad)
	if pad_first:
		parts.reverse()
	return " / ".join(parts)


## The prompt wording alone (no bindings); this is what priority tests compare.
func current_prompt() -> String:
	return _verb


## What the label actually shows: the binding hint followed by the wording.
func displayed_text() -> String:
	return _label.text if _label != null else ""


func is_prompt_visible() -> bool:
	return visible


## Direct state setters are also what the EventBus handlers call, so tests can
## drive the panel without a live level.
func set_interactable(interactable: Node) -> void:
	_interactable = interactable if is_instance_valid(interactable) else null
	_refresh()


func set_mount_state(available: bool, in_range: bool) -> void:
	_mount_available = available
	_mount_in_range = in_range
	_refresh()


func set_mounted(mounted: bool) -> void:
	_mounted = mounted
	_refresh()


func set_lock_candidate(available: bool) -> void:
	_lock_candidate = available
	if available:
		_hint_left = 0.0
	_refresh()


func set_locked(locked: bool) -> void:
	_locked = locked
	_hint_left = 0.0
	_refresh()


func show_fog_prompt() -> void:
	_fog_left = fog_prompt_duration
	_refresh()


func reset() -> void:
	_hint_left = 0.0
	_fog_left = 0.0
	_mount_available = false
	_mount_in_range = false
	_mounted = false
	_lock_candidate = false
	_locked = false
	_interactable = null
	_refresh()


## Keep the current interaction, but never draw it across pause menu actions.
func set_gameplay_active(active: bool) -> void:
	_gameplay_active = active
	_refresh()


## Keep the interaction cached, but don't invite a press the lesson will swallow.
func set_lesson_owns_interact(reserved: bool) -> void:
	_lesson_owns_interact = reserved
	_refresh()


func _refresh() -> void:
	var text := ""
	var action: StringName = &""
	var interaction_text := ""
	if is_instance_valid(_interactable) and not _mounted:
		var target: Interactable = _interactable as Interactable
		if target != null and target.enabled:
			interaction_text = target.prompt_text
	if _hint_left > 0.0:
		text = _hint
	elif _fog_left > 0.0:
		text = FOG
	elif not _lesson_owns_interact and not interaction_text.is_empty():
		text = interaction_text
		action = &"interact"
	elif not _lesson_owns_interact and _mount_in_range and not _mounted:
		text = MOUNT
		action = &"interact"
	elif _lock_candidate and not _locked:
		text = LOCK
		action = &"lock_on"
	elif _mount_available and not _mounted and not _locked:
		text = WHISTLE
		action = &"call_mount"
	_verb = text
	_action = action
	_render()
	visible = _gameplay_active and not text.is_empty()


func _input(event: InputEvent) -> void:
	var pad := ControlsCard.prefers_pad(event, _pad)
	if pad != _pad:
		_pad = pad
		_render()


func _render() -> void:
	if _label == null:
		return
	var hint: String = binding_hint(_action, _pad) if _action != &"" else ""
	_label.text = _verb if hint.is_empty() else "%s  %s" % [hint, _verb]


func _on_interaction_target_changed(interactable: Node) -> void:
	set_interactable(interactable)


func _on_mount_prompt_changed(available: bool, in_range: bool) -> void:
	set_mount_state(available, in_range)


func _on_mount_mounted() -> void:
	set_mounted(true)


func _on_mount_dismounted() -> void:
	set_mounted(false)


func _on_lock_unavailable(hint: String) -> void:
	_hint = hint
	_hint_left = 2.0
	_refresh()


func _on_lock_candidate_changed(available: bool) -> void:
	set_lock_candidate(available)


func _on_lock_on_changed(target: Node) -> void:
	set_locked(target != null)


func _on_boss_engaged(_boss: Node) -> void:
	show_fog_prompt()


func _on_boss_defeated(_boss: Node) -> void:
	reset()
