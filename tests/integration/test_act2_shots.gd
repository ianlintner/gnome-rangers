extends GutTest
## Act II capture staging stops at the first prerequisite that times out: no further waits,
## no sealed gate, no engaged boss.

const MAIN: PackedScene = preload("res://main.tscn")
const BRIAR_SHOTS: Array[StringName] = [
	&"fog_gate_curtain",
	&"briar_approach_dusk",
	&"skarn_javelin_volley",
	&"flask_heal_hud",
	&"skarn_phase2_lunge",
]
const MOUNTED_SHOTS: Array[StringName] = [&"flask_heal_hud", &"skarn_phase2_lunge"]


## Stands in for GameCapture, whose own `_ready` would start a capture run and quit.
class CaptureStub:
	extends Node
	var frames_waited: int = 0
	var _game: GameFlow = null
	var _failed: bool = false

	func _frames(count: int) -> void:
		for _i: int in range(count):
			frames_waited += 1
			await get_tree().physics_frame

	func _until(done: Callable, _what: String) -> bool:
		return done.call()


var _stub: CaptureStub = null


func before_each() -> void:
	GameState.clear()
	_stub = CaptureStub.new()
	add_child_autofree(_stub)
	_stub._game = MAIN.instantiate() as GameFlow
	_stub.add_child(_stub._game)


func after_each() -> void:
	_stub._game.free()
	get_tree().paused = false
	GameState.clear()


func _level() -> BriarHollow:
	return _stub._game.level() as BriarHollow


func test_navmesh_timeout_stops_every_briar_shot_before_staging() -> void:
	var shots := Act2Shots.new(_stub)
	shots.nav_frames = 0
	for shot_name: StringName in BRIAR_SHOTS:
		_stub._failed = false
		_stub.frames_waited = 0
		await shots.run(shot_name)
		assert_true(_stub._failed, "%s fails" % shot_name)
		assert_eq(_stub.frames_waited, 0, "%s waits no further" % shot_name)
		assert_false((_level().boss as Skarn).engaged, "%s leaves Skarn idle" % shot_name)
		assert_false(get_tree().paused, "%s leaves the tree running" % shot_name)
	assert_push_error_count(BRIAR_SHOTS.size())


func test_saddle_timeout_stops_before_the_gate() -> void:
	var shots := Act2Shots.new(_stub)
	shots.mount_frames = 0
	for shot_name: StringName in MOUNTED_SHOTS:
		_stub._failed = false
		await shots.run(shot_name)
		assert_true(_stub._failed, "%s fails" % shot_name)
		assert_false((_level().boss as Skarn).engaged, "%s never engages Skarn" % shot_name)
	assert_push_error_count(MOUNTED_SHOTS.size())
