extends MenuScreen
## Victory screen, shown when the boss is defeated.


func _init() -> void:
	menu_title = "VICTORY"
	menu_subtitle = (
		"Rootfall Hollow is quiet again — Briar Hollow awaits."
		if GameState.current_act == 1
		else "Briar Hollow and Rootfall Hollow are both quiet."
	)


func menu_actions() -> Array:
	var actions: Array = [
		{&"text": "New Game", &"action": &"new_game"},
		{&"text": "Quit to title", &"action": &"quit_to_title"},
	]
	if GameState.current_act == 1:
		actions.push_front({&"text": "Enter Briar Hollow", &"action": &"next_act"})
	return actions
