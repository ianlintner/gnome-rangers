extends GutTest
## A boss walking straight at a target behind a wall must side-step around it
## instead of freezing against the cover.

const GRUKK: PackedScene = preload("res://actors/bosses/orc_brute/grukk.tscn")

var _boss: BossBase = null
var _target: Node3D = null


func _wall(position: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	add_child_autofree(body)
	body.global_position = position


func test_boss_walks_around_a_wall_between_it_and_the_target() -> void:
	_wall(Vector3(0, 2, -6), Vector3(8, 4, 1))
	_wall(Vector3(0, -0.5, 0), Vector3(60, 1, 60))
	_target = Node3D.new()
	add_child_autofree(_target)
	_target.global_position = Vector3(0, 0, -12)
	_boss = GRUKK.instantiate() as BossBase
	add_child_autofree(_boss)
	_boss.global_position = Vector3(0, 0.1, 0)
	_boss.engage(_target)
	_boss.state_machine.transition_to(&"Approach")
	_boss.brain.moves = []
	_boss.brain.active_moves = []
	for _i: int in range(60 * 30):
		await get_tree().physics_frame
		if _boss.global_position.z < -8.0:
			break
	assert_lt(_boss.global_position.z, -8.0, "boss got past the wall: %s" % _boss.global_position)
