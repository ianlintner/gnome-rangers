extends Node
## Entry scene of the browser benchmark export: `?fight=1` opens the scripted fight,
## anything else the real game. No script source is evaluated: a strict CSP allows it.

const GAME_SCENE: String = "res://main.tscn"
const FIGHT_SCENE: String = "res://tools/web_bench/web_fight.tscn"


func _ready() -> void:
	var scene: String = FIGHT_SCENE if query("fight") == "1" else GAME_SCENE
	get_tree().change_scene_to_file.call_deferred(scene)


## The value of `key` in the page address, or an empty string outside the browser.
static func query(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var window: JavaScriptObject = JavaScriptBridge.get_interface("window")
	var search: String = str(window.location.search)
	for pair: String in search.trim_prefix("?").split("&", false):
		if pair.get_slice("=", 0) == key:
			return pair.get_slice("=", 1).uri_decode()
	return ""
