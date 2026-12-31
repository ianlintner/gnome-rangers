extends MenuScreen
## Settings screen. Buttons cycle values; changes are saved immediately through
## the shared [Settings] helper and applied to the Master/Music/SFX buses.

var settings: Settings = Settings.new()


func _init() -> void:
	menu_title = "SETTINGS"


func menu_actions() -> Array:
	return [
		{&"text": "", &"action": &"mouse_sensitivity"},
		{&"text": "", &"action": &"stick_sensitivity"},
		{&"text": "", &"action": &"invert_y"},
		{&"text": "", &"action": &"fov"},
		{&"text": "", &"action": &"master_volume"},
		{&"text": "", &"action": &"music_volume"},
		{&"text": "", &"action": &"sfx_volume"},
		{&"text": "", &"action": &"quality_tier"},
		{&"text": "Back", &"action": &"back"},
	]


func _ready() -> void:
	settings.load()
	super._ready()


func _fit_stack() -> void:
	super._fit_stack()
	_refresh_labels()


func option_labels() -> Array[String]:
	var labels: Array[String] = []
	for button: Button in buttons():
		labels.append(button.text)
	return labels


func _on_action_pressed(action: StringName) -> void:
	if action == &"back":
		EventBus.ui_sound.emit(&"ui_back")
		menu_action.emit(action)
		return
	var previous: Variant = settings.get(action)
	match action:
		&"mouse_sensitivity":
			settings.mouse_sensitivity = _step(settings.mouse_sensitivity, 0.25, 2.0, 0.25)
		&"stick_sensitivity":
			settings.stick_sensitivity = _step(settings.stick_sensitivity, 0.25, 2.0, 0.25)
		&"invert_y":
			settings.invert_y = not settings.invert_y
		&"fov":
			settings.fov = _step(settings.fov, 50.0, 100.0, 5.0)
		&"master_volume":
			settings.master_volume = _step(settings.master_volume, 0.0, 1.0, 0.1)
		&"music_volume":
			settings.music_volume = _step(settings.music_volume, 0.0, 1.0, 0.1)
		&"sfx_volume":
			settings.sfx_volume = _step(settings.sfx_volume, 0.0, 1.0, 0.1)
		&"quality_tier":
			# The browser has one look; the saved desktop choice stays as it is.
			if RootfallHollow.is_web_tier_default():
				return
			settings.quality_tier = (
				Settings.TIER_HIGH
				if Settings.normalize_tier(settings.quality_tier) == Settings.TIER_DEV
				else Settings.TIER_DEV
			)
		_:
			return
	if not settings.save():
		settings.set(action, previous)
		_title_label.text = "NOT SAVED"
		return
	_title_label.text = menu_title
	settings.apply()
	_refresh_labels()
	EventBus.ui_sound.emit(&"ui_confirm")
	menu_action.emit(&"settings_changed")


func _step(value: float, minimum: float, maximum: float, step: float) -> float:
	var next_value: float = value + step
	if value < minimum or next_value > maximum:
		return minimum
	return snappedf(next_value, 0.001)


func _refresh_labels() -> void:
	if buttons().is_empty():
		return
	buttons()[0].text = "Mouse sensitivity: %.2f" % settings.mouse_sensitivity
	buttons()[1].text = "Stick sensitivity: %.2f" % settings.stick_sensitivity
	buttons()[2].text = "Invert Y: %s" % ("ON" if settings.invert_y else "OFF")
	buttons()[3].text = "FOV: %d" % int(settings.fov)
	buttons()[4].text = "Master volume: %d%%" % int(settings.master_volume * 100.0)
	buttons()[5].text = "Music volume: %d%%" % int(settings.music_volume * 100.0)
	buttons()[6].text = "SFX volume: %d%%" % int(settings.sfx_volume * 100.0)
	var graphics: String = Settings.tier_label(settings.quality_tier)
	if RootfallHollow.is_web_tier_default():
		graphics = "Web"
	buttons()[7].text = "Graphics: %s" % graphics
	# Keep the complete name and value on a narrow split grid. Both the
	# keyboard route and assistive tools need the option, not just its value.
	var wrap := _list.columns == 2 and get_viewport_rect().size.x < 480
	for button: Button in buttons():
		button.autowrap_mode = TextServer.AUTOWRAP_WORD if wrap else TextServer.AUTOWRAP_OFF
