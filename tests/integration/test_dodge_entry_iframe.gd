extends GutTest
## RED regression: a hitbox polling on the same physics frame the Dodge state is entered
## must be ignored. HitboxComponent runs before StateMachine in the player scene tree, so
## without protection at entry a telegraphed hit lands on the very frame the roll starts.

const PHYSICS_DT: float = 1.0 / 60.0

var _player: Player
var _probe: AttackerProbe
var _landed: Array[int] = []
var _ignored: Array[int] = []


func before_each() -> void:
	add_child_autofree(PlayerWorld.make_floor())
	_player = PlayerWorld.make_player()
	add_child_autofree(_player)
	_probe = AttackerProbe.new()
	_probe.damage = 0.5
	add_child_autofree(_probe)
	_landed.clear()
	_ignored.clear()
	_player.hurtbox.hit_received.connect(
		func(_amount: float, _source: Node) -> void: _landed.append(Engine.get_physics_frames())
	)
	_player.hurtbox.hit_ignored.connect(
		func(_amount: float, _source: Node) -> void: _ignored.append(Engine.get_physics_frames())
	)
	await wait_physics_frames(4)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	EventBus.lock_on_changed.emit(null)


func test_dodge_entry_frame_is_protected_against_same_frame_hitbox_poll() -> void:
	_probe.active = true
	var press_frame: int = Engine.get_physics_frames()
	Input.action_press(&"move_left")
	Input.action_press(&"dodge")
	await wait_physics_frames(1)
	Input.action_release(&"dodge")
	for i: int in range(3):
		await wait_physics_frames(1)
	Input.action_release(&"move_left")
	_probe.active = false
	# The first frame after the press is when DodgeState.enter() runs. The hitbox
	# polls before the state machine on that frame, so it must already be protected.
	assert_false(
		_landed.has(press_frame + 1),
		"same-frame hitbox poll landed on dodge entry frame %d" % (press_frame + 1)
	)
