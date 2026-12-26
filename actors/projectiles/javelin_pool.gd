class_name JavelinPool
extends Node
## Owns a thrower's javelins. All are created up front, so a throw never allocates; when
## every one is in flight the oldest is recycled.

const POOL_SIZE: int = 12
const JAVELIN_SCENE: PackedScene = preload("res://actors/projectiles/javelin.tscn")

var _idle: Array[Javelin] = []
## In flight, oldest first.
var _active: Array[Javelin] = []


func _ready() -> void:
	for _i: int in POOL_SIZE:
		var javelin := JAVELIN_SCENE.instantiate() as Javelin
		add_child(javelin)
		javelin.deactivate()
		javelin.expired.connect(release)
		_idle.append(javelin)
	GameState.run_reset.connect(release_all)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.player_died.connect(release_all)


func launch(
	attack: AttackData,
	origin: Vector3,
	direction: Vector3,
	speed: float,
	shooter: Node,
	max_range: float = INF,
	breech: Vector3 = Vector3.INF
) -> Javelin:
	var javelin: Javelin = _idle.pop_back() if not _idle.is_empty() else _active.pop_front()
	_active.append(javelin)
	javelin.launch(attack, origin, direction, speed, shooter, max_range, breech)
	return javelin


func release(javelin: Javelin) -> void:
	javelin.deactivate()
	_active.erase(javelin)
	if not _idle.has(javelin):
		_idle.append(javelin)


func release_all() -> void:
	for javelin: Javelin in _active.duplicate():
		release(javelin)


## Javelins in flight, oldest first.
func active_javelins() -> Array[Javelin]:
	return _active.duplicate()


func idle_count() -> int:
	return _idle.size()


func _on_boss_defeated(_boss: Node) -> void:
	release_all()
