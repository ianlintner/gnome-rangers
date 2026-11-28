extends GutTest
## The player's interaction probe publishes the nearest interactable so the HUD
## prompt works in a real level without tests emitting EventBus by hand.

const CHECKPOINT_SCENE: PackedScene = preload("res://levels/checkpoint/checkpoint.tscn")
const PROMPT_SCENE: PackedScene = preload("res://ui/hud/prompt_panel.tscn")

var _player: Player
var _checkpoint: Node3D
var _panel: PromptPanel


func before_each() -> void:
	add_child_autofree(PlayerWorld.make_floor())
	_player = PlayerWorld.make_player()
	add_child_autofree(_player)
	_player.global_position = Vector3(0.0, 0.0, 8.0)
	_checkpoint = CHECKPOINT_SCENE.instantiate() as Node3D
	add_child_autofree(_checkpoint)
	_checkpoint.global_position = Vector3.ZERO
	_panel = PROMPT_SCENE.instantiate() as PromptPanel
	add_child_autofree(_panel)
	await wait_physics_frames(3)


func after_each() -> void:
	EventBus.interaction_target_changed.emit(null)
	EventBus.lock_on_changed.emit(null)
	EventBus.mount_prompt_changed.emit(false, false)


func test_walking_into_a_checkpoint_shows_its_rest_prompt() -> void:
	assert_eq(_panel.current_prompt(), "", "no prompt outside the checkpoint")
	_player.global_position = Vector3(0.0, 0.0, 2.0)
	await wait_physics_frames(3)
	assert_eq(_panel.current_prompt(), "Rest", "checkpoint prompt comes from the real player probe")
	_player.global_position = Vector3(0.0, 0.0, 12.0)
	await wait_physics_frames(3)
	assert_eq(_panel.current_prompt(), "", "the prompt clears after leaving the checkpoint")
