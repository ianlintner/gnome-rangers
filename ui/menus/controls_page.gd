extends MenuScreen
## Pause → Controls. Reuses the same InputMap-driven card as the first-run
## overlay so the two references can never drift apart.

const CARD: PackedScene = preload("res://ui/hud/controls_card.tscn")


func _init() -> void:
	menu_title = "CONTROLS"


func menu_actions() -> Array:
	return [{&"text": "Back", &"action": &"back"}]


func _ready() -> void:
	super._ready()
	var card: ControlsCard = CARD.instantiate() as ControlsCard
	card.name = "ControlsCard"
	card.dismiss_on_confirm = false
	card.persist_on_dismiss = false
	card.show_dismiss_hint = false
	var centre := get_node("Centre") as VBoxContainer
	centre.add_child(card)
	centre.move_child(card, _list.get_index())
	get_viewport().size_changed.connect(_resize_card.bind(card))
	_resize_card(card)


func _resize_card(card: ControlsCard) -> void:
	card.custom_minimum_size.x = minf(690, get_viewport_rect().size.x - 16)
	(get_node("Centre") as Control).set_offsets_preset(Control.PRESET_CENTER)
