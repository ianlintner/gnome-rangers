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
	card.custom_minimum_size = Vector2(520.0, 320.0)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.offset_left = 0.0
	card.offset_top = 0.0
	card.offset_right = 0.0
	card.offset_bottom = 0.0
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var centre: Node = get_node_or_null("Centre")
	if centre != null:
		centre.add_child(card)
