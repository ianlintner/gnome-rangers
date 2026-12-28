extends MenuScreen
## Title screen: Continue (only useful with a checkpoint), New Game, Settings, Quit.
## A browser tab cannot be quit from the game, so the web build drops Quit.

## Set before the menu enters the tree to override (tests).
var web_mode: bool = OS.has_feature("web")


func _init() -> void:
	menu_title = "GNOME RANGERS"
	menu_subtitle = "Rootfall Hollow"


func menu_actions() -> Array:
	var actions: Array = [
		{&"text": "Continue", &"action": &"continue"},
		{&"text": "New Game", &"action": &"new_game"},
		{&"text": "Settings", &"action": &"settings"},
		{&"text": "Quit", &"action": &"quit"},
	]
	if web_mode:
		actions.pop_back()
	return actions


func action_enabled(action: StringName) -> bool:
	if action == &"continue":
		return GameState.has_resume_point()
	return true
