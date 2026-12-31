class_name ControlsFlow
extends Node
## Controls page navigation and the first-run controls card, split out of GameFlow.

const CONTROLS_PAGE: PackedScene = preload("res://ui/menus/controls_page.tscn")
const CONTROLS_CARD: PackedScene = preload("res://ui/hud/controls_card.tscn")
const PAUSE_MENU: PackedScene = preload("res://ui/menus/pause.tscn")
const TITLE_MENU: PackedScene = preload("res://ui/menus/title.tscn")

var _controls_return: StringName = &"paused"
var _pad := false


func _input(event: InputEvent) -> void:
	# The menu has already consumed the confirmation by the time the lesson exists.
	_pad = ControlsCard.prefers_pad(event, _pad)


func show_gameplay_hints(state: StringName, hud: CanvasLayer) -> void:
	var playing := state == &"playing"
	var card := first_run_card(hud)
	if card != null:
		card.visible = playing
	var prompt := hud.get_node_or_null("PromptPanel") as PromptPanel
	if prompt != null:
		prompt.set_gameplay_active(playing)


## First New Game only: overlay the InputMap-derived card until any confirm key.
func show_first_run_card(hud: CanvasLayer, enabled: bool) -> void:
	var settings := Settings.new()
	settings.load()
	if not enabled:
		return
	if settings.seen_tutorial or hud.get_node_or_null("ControlsCard") != null:
		return
	var card: ControlsCard = CONTROLS_CARD.instantiate() as ControlsCard
	card.layout_as_hud_overlay(_pad)
	var prompt := hud.get_node_or_null("PromptPanel") as PromptPanel
	if prompt != null:
		prompt.set_lesson_owns_interact(true)
		card.tree_exiting.connect(prompt.set_lesson_owns_interact.bind(false), CONNECT_ONE_SHOT)
	hud.add_child(card)


func first_run_card(hud: CanvasLayer) -> ControlsCard:
	return hud.get_node_or_null("ControlsCard") as ControlsCard


## The HUD keeps PROCESS_MODE_ALWAYS, so a hidden card would still receive input
## on the title screen. Drop it without persisting seen_tutorial.
func dismiss_first_run_card(hud: CanvasLayer) -> void:
	var card := first_run_card(hud)
	if card != null:
		card.free()


func open_controls(flow: GameFlow, return_state: StringName) -> void:
	var target: int = flow.state_for_name(return_state)
	_controls_return = GameFlow.STATE_NAMES.get(target, &"title")
	flow.show_menu(CONTROLS_PAGE, &"controls")


func close_controls(flow: GameFlow) -> void:
	if flow.state_name() != &"controls":
		return
	match _controls_return:
		&"paused":
			flow.show_menu(PAUSE_MENU, &"paused")
		_:
			flow.show_menu(TITLE_MENU, &"title")


func handle_action(flow: GameFlow, action: StringName, state_name_value: StringName) -> void:
	if action == &"controls":
		open_controls(flow, state_name_value)
	elif flow.state_name() == &"controls":
		close_controls(flow)
	else:
		flow.close_settings()
