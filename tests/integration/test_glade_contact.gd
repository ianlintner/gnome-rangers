extends GutTest
## Actual body sweeps, not the hurtbox overlap used for damage. In a live browser
## run the ranger crossed the lock target and stood 9 cm from its origin.

const CLUB := preload("res://actors/enemies/goblin_skirmisher/goblin_skirmisher.tscn")
const SPEAR := preload("res://actors/enemies/goblin_spear/goblin_spear.tscn")
const SPACE := 0.75  # 0.30 m ranger + 0.45 m roaming enemy
var _ranger: Player
var _enemy: MobBase


func before_each() -> void:
	GameState.clear()
	add_child_autofree(PlayerWorld.make_floor())
	_ranger = PlayerWorld.make_player()
	add_child_autofree(_ranger)
	# Fix the view along -Z. Without a camera, holding left rotates the input
	# basis along with the character and the roll curves back towards the mob.
	var camera := PlayerWorld.CAMERA_SCENE.instantiate() as ThirdPersonCamera
	add_child_autofree(camera)
	_ranger.camera = camera


func _spawn(scene: PackedScene) -> void:
	_enemy = scene.instantiate() as MobBase
	_enemy.position = Vector3(0, 0, -1.8)
	add_child_autofree(_enemy)
	await wait_physics_frames(4)


func after_each() -> void:
	PlayerWorld.release_all_actions()
	EventBus.lock_on_changed.emit(null)
	GameState.clear()


func _walk_into(scene: PackedScene) -> void:
	await _spawn(scene)
	Input.action_press(&"move_forward")
	await wait_physics_frames(48)
	Input.action_release(&"move_forward")
	var gap := _ranger.position.z - _enemy.position.z
	assert_almost_eq(gap, SPACE, 0.02, "stop on our side, not inside or beyond the mob")
	assert_almost_eq(_ranger.position.y, 0.0, 0.015, "stay grounded")
	Input.action_press(&"move_back")
	await wait_physics_frames(22)
	Input.action_release(&"move_back")
	assert_gt(_ranger.position.z - _enemy.position.z, SPACE + 0.45, "back away freely")


func test_approach_club_on_foot() -> void:
	await _walk_into(CLUB)


func test_approach_spear_on_foot() -> void:
	await _walk_into(SPEAR)


func test_motion_is_blocked_in_both_directions_not_after_defeat() -> void:
	await _collision_lifecycle(CLUB)


func test_spear_collision_lifecycle() -> void:
	await _collision_lifecycle(SPEAR)


func _collision_lifecycle(scene: PackedScene) -> void:
	await _spawn(scene)
	var toward_player := Vector3.BACK * 2.0
	assert_true(_enemy.test_move(_enemy.global_transform, toward_player), "chase stops too")
	assert_true(_ranger.test_move(_ranger.global_transform, -toward_player), "live enemy")
	var info := DamageInfo.new()
	info.amount = 1000.0
	_enemy.get_node("HurtboxBody").receive_damage(info)
	await wait_physics_frames(2)
	assert_true(_enemy.health.is_dead())
	assert_false(_ranger.test_move(_ranger.global_transform, -toward_player), "walk past corpse")
	assert_false(_enemy.test_move(_enemy.global_transform, toward_player), "corpse stays put")
	_enemy.revive_at_home()
	await wait_physics_frames(3)
	assert_true(_ranger.test_move(_ranger.global_transform, -toward_player), "revived enemy")
	assert_true(_enemy.test_move(_enemy.global_transform, toward_player), "revived pursuit")


func test_light_strike_still_hits_from_body_contact() -> void:
	await _strike_at_contact(SPEAR)


func test_club_strike_at_contact() -> void:
	await _strike_at_contact(CLUB)


func _strike_at_contact(scene: PackedScene) -> void:
	await _spawn(scene)
	_ranger.position.z = _enemy.position.z + SPACE + 0.01
	var before := _enemy.health.current
	Input.action_press(&"attack_light")
	await wait_physics_frames(2)
	Input.action_release(&"attack_light")
	await wait_physics_frames(26)
	assert_lt(_enemy.health.current, before, "physical separation must still allow damage")


func test_diagonal_escape_then_dodge_is_not_pinned() -> void:
	await _side_roll(SPEAR)


func test_club_side_roll() -> void:
	await _side_roll(CLUB)


func _side_roll(scene: PackedScene) -> void:
	await _spawn(scene)
	_ranger.position.z = _enemy.position.z + SPACE + 0.005
	Input.action_press(&"move_left")
	Input.action_press(&"move_forward")
	await wait_physics_frames(16)
	Input.action_release(&"move_forward")
	assert_lt(_ranger.position.x, -0.3, "slide along the capsule")
	assert_gte(_ranger.position.distance_to(_enemy.position), SPACE - 0.01)
	Input.action_press(&"dodge")
	await wait_physics_frames(2)
	Input.action_release(&"dodge")
	assert_eq(_ranger.state_machine.current_state_name, &"Dodge")
	await wait_physics_frames(18)
	assert_lt(_ranger.position.x, -1.8, "side roll clears the enemy")


func test_enemy_layer_alone_is_not_a_new_wall() -> void:
	var dummy := PlayerWorld.make_box(Vector3(1, 2, 1), Vector3(0, 1, -1.5))
	dummy.collision_layer = 4
	add_child_autofree(dummy)
	await wait_physics_frames(3)
	assert_false(_ranger.test_move(_ranger.global_transform, Vector3.FORWARD * 2.0))
	dummy.collision_layer = 1
	await wait_physics_frames(2)
	assert_true(_ranger.test_move(_ranger.global_transform, Vector3.FORWARD * 2.0))


## Exercise the real selector, body sweep and camera together. A test that only
## teleports two faceless actors into a locked pose cannot catch a missed input,
## a crossed target, or the inverse: easy contact that obscures the enemy.
func _attack_under_lock(scene: PackedScene, action: StringName) -> void:
	var rig := _ranger.camera
	rig.set_target(_ranger)
	await _spawn(scene)
	Input.action_press(&"lock_on")
	await wait_physics_frames(2)
	Input.action_release(&"lock_on")
	assert_eq(_ranger.lock_selector.current_target, _enemy)
	Input.action_press(&"move_forward")
	await wait_physics_frames(56)
	Input.action_release(&"move_forward")
	assert_eq(rig.lock_target, _enemy, "held forward must not lose the selected target")
	assert_almost_eq(_ranger.position.z - _enemy.position.z, SPACE, 0.02)
	var eye := rig.camera
	var a := eye.unproject_position(_ranger.global_position + Vector3.UP)
	var b := eye.unproject_position(_enemy.global_position + Vector3.UP)
	var view := eye.get_viewport().get_visible_rect()
	assert_true(view.has_point(a) and view.has_point(b), "both bodies stay in frame")
	assert_gt((b.x - a.x) / view.size.y, 0.10, "leave room to see the opponent")
	var before := _enemy.health.current
	Input.action_press(action)
	await wait_physics_frames(8)
	Input.action_release(action)
	await wait_physics_frames(32)
	assert_lt(_enemy.health.current, before, "contact still allows a hit under lock")


func test_locked_club_light() -> void:
	await _attack_under_lock(CLUB, &"attack_light")


func test_locked_spear_light() -> void:
	await _attack_under_lock(SPEAR, &"attack_light")


func test_locked_club_heavy() -> void:
	await _attack_under_lock(CLUB, &"attack_heavy")


func test_locked_spear_heavy() -> void:
	await _attack_under_lock(SPEAR, &"attack_heavy")
