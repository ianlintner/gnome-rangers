extends GutTest
## Context prompts are driven by EventBus state, never by scanning scene paths.

const PANEL: PackedScene = preload("res://ui/hud/prompt_panel.tscn")

var _panel: PromptPanel = null


func after_each() -> void:
	if is_instance_valid(_panel):
		_panel.free()
	_panel = null


func _make_panel() -> PromptPanel:
	_panel = PANEL.instantiate() as PromptPanel
	add_child(_panel)
	return _panel


func test_whistle_and_mount_prompts_follow_mount_state() -> void:
	var panel := _make_panel()
	assert_false(panel.is_prompt_visible())

	EventBus.mount_prompt_changed.emit(true, false)
	assert_eq(panel.current_prompt(), PromptPanel.WHISTLE)

	EventBus.mount_prompt_changed.emit(true, true)
	assert_eq(panel.current_prompt(), PromptPanel.MOUNT)

	EventBus.mount_prompt_changed.emit(false, false)
	assert_eq(panel.current_prompt(), "")
	assert_false(panel.is_prompt_visible())


func test_interactable_prompt_uses_prompt_text_and_clears() -> void:
	var panel := _make_panel()
	var target := Interactable.new()
	target.prompt_text = "Rest"
	add_child_autofree(target)

	EventBus.interaction_target_changed.emit(target)
	assert_eq(panel.current_prompt(), "Rest")
	assert_true(panel.is_prompt_visible())

	EventBus.interaction_target_changed.emit(null)
	assert_eq(panel.current_prompt(), "")


func test_disabled_interactable_falls_through_to_other_prompts() -> void:
	var panel := _make_panel()
	var target := Interactable.new()
	target.prompt_text = "Rest"
	target.enabled = false
	add_child_autofree(target)

	EventBus.interaction_target_changed.emit(target)
	EventBus.mount_prompt_changed.emit(true, true)
	assert_eq(
		panel.current_prompt(), PromptPanel.MOUNT, "a disabled target must not swallow the chain"
	)

	EventBus.mount_prompt_changed.emit(true, false)
	assert_eq(panel.current_prompt(), PromptPanel.WHISTLE)


func test_lock_prompt_appears_when_enemy_near_and_unlocked() -> void:
	var panel := _make_panel()
	EventBus.lock_candidate_changed.emit(true)
	assert_eq(panel.current_prompt(), PromptPanel.LOCK)

	EventBus.lock_on_changed.emit(add_child_autofree(Node.new()))
	assert_eq(panel.current_prompt(), "")

	EventBus.lock_on_changed.emit(null)
	assert_eq(panel.current_prompt(), PromptPanel.LOCK)

	EventBus.lock_candidate_changed.emit(false)
	assert_eq(panel.current_prompt(), "")


func test_fog_gate_prompt_shows_on_boss_engaged_then_expires() -> void:
	var panel := _make_panel()
	panel.fog_prompt_duration = 0.05
	EventBus.boss_engaged.emit(null)
	assert_eq(panel.current_prompt(), PromptPanel.FOG)
	assert_true(panel.is_prompt_visible())

	await get_tree().create_timer(0.12).timeout
	assert_eq(panel.current_prompt(), "")
	assert_false(panel.is_prompt_visible())


func test_fog_prompt_wins_over_other_prompts_and_clears_on_defeat() -> void:
	var panel := _make_panel()
	panel.fog_prompt_duration = 10.0
	EventBus.interaction_target_changed.emit(null)
	EventBus.mount_prompt_changed.emit(true, false)
	EventBus.boss_engaged.emit(null)
	assert_eq(panel.current_prompt(), PromptPanel.FOG)

	EventBus.boss_defeated.emit(null)
	assert_eq(panel.current_prompt(), "")


func test_prompts_show_live_keyboard_and_pad_bindings() -> void:
	var panel := _make_panel()
	EventBus.mount_prompt_changed.emit(true, false)
	assert_eq(panel.displayed_text(), "[C] / [D-DOWN]  " + PromptPanel.WHISTLE)
	EventBus.mount_prompt_changed.emit(true, true)
	assert_eq(panel.displayed_text(), "[E] / [A]  " + PromptPanel.MOUNT)
	EventBus.mount_prompt_changed.emit(false, false)
	EventBus.lock_candidate_changed.emit(true)
	assert_eq(panel.displayed_text(), "[F / MMB] / [RB]  " + PromptPanel.LOCK)


func test_rest_prompt_names_the_interact_binding() -> void:
	var panel := _make_panel()
	var target := Interactable.new()
	target.prompt_text = "Rest"
	add_child_autofree(target)
	EventBus.interaction_target_changed.emit(target)
	assert_eq(panel.displayed_text(), "[E] / [A]  Rest")


func test_fog_note_is_informational_without_a_binding() -> void:
	var panel := _make_panel()
	panel.fog_prompt_duration = 10.0
	EventBus.boss_engaged.emit(null)
	assert_eq(panel.displayed_text(), PromptPanel.FOG)


func test_rebinding_updates_a_visible_prompt() -> void:
	var panel := _make_panel()
	EventBus.mount_prompt_changed.emit(true, false)
	var original: Array[InputEvent] = InputMap.action_get_events(&"call_mount")
	InputMap.action_erase_events(&"call_mount")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_V
	InputMap.action_add_event(&"call_mount", key)
	panel._process(0.016)
	var shown: String = panel.displayed_text()
	InputMap.action_erase_events(&"call_mount")
	for event: InputEvent in original:
		InputMap.action_add_event(&"call_mount", event)
	assert_eq(shown, "[V]  " + PromptPanel.WHISTLE)


func test_state_transitions_clear_the_prompt() -> void:
	var panel := _make_panel()
	EventBus.mount_prompt_changed.emit(true, true)
	EventBus.player_died.emit()
	assert_eq(panel.current_prompt(), "")
	assert_false(panel.is_prompt_visible())
	EventBus.mount_prompt_changed.emit(true, false)
	GameState.run_reset.emit()
	assert_eq(panel.current_prompt(), "")
	EventBus.mount_prompt_changed.emit(true, true)
	EventBus.mount_mounted.emit()
	assert_eq(panel.current_prompt(), "", "no mount or whistle prompt while mounted")
	EventBus.mount_dismounted.emit()
	assert_eq(panel.current_prompt(), PromptPanel.MOUNT)


func test_fog_note_outranks_interaction_and_hands_back_when_it_expires() -> void:
	var panel := _make_panel()
	panel.fog_prompt_duration = 0.5
	var target := Interactable.new()
	target.prompt_text = "Rest"
	add_child_autofree(target)
	EventBus.interaction_target_changed.emit(target)
	EventBus.boss_engaged.emit(null)
	assert_eq(panel.current_prompt(), PromptPanel.FOG)
	panel._process(0.6)
	assert_eq(panel.current_prompt(), "Rest", "the note times out; the interaction returns")


func test_prompt_text_is_at_least_16_px_with_4_5_contrast() -> void:
	var panel := _make_panel()
	var label: Label = panel.get_node("Prompt") as Label
	assert_gte(label.get_theme_font_size(&"font_size"), 16)
	var ratio: float = ContrastMath.ratio(
		label.get_theme_color(&"font_color"),
		ContrastMath.worst_case_backing(PromptPanel.backing_color())
	)
	assert_gte(ratio, 4.5, "prompt contrast %.2f" % ratio)
