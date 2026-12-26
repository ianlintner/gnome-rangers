class_name FlaskComponent
extends Node
## The Ranger's Acorn Flask: a few charges of healing behind a short commitment.
##
## A sip lasts [constant SIP_DURATION] of physics time and heals only when it completes.
## Taking damage mid-sip cancels it and keeps the charge. Add as a child of the actor,
## next to its [HealthComponent] (node name `Health`).

const MAX_CHARGES: int = 3
const HEAL_AMOUNT: float = 45.0
const SIP_DURATION: float = 0.55
## Fraction of the walking speed that remains while sipping.
const SIP_SPEED_MULTIPLIER: float = 0.55

var charges: int = MAX_CHARGES

var _sipping: bool = false
var _elapsed: float = 0.0

@onready var _health: HealthComponent = get_node("../Health") as HealthComponent


func _ready() -> void:
	_health.damaged.connect(_on_damaged)
	EventBus.checkpoint_rested.connect(_on_checkpoint_rested)
	GameState.run_reset.connect(refill)


func _physics_process(delta: float) -> void:
	if not _sipping:
		return
	_elapsed += delta
	# The epsilon keeps float error from adding a tick to the sip.
	if _elapsed < SIP_DURATION - 0.0001:
		return
	_sipping = false
	charges -= 1
	_health.heal(HEAL_AMOUNT)
	EventBus.player_flask_changed.emit(charges, MAX_CHARGES)


## Starts a sip. Refused at full health, with no charges, when dead or already sipping.
func try_sip() -> bool:
	if _sipping or charges <= 0 or _health.is_dead() or _health.current >= _health.max_health:
		return false
	_sipping = true
	_elapsed = 0.0
	EventBus.flask_used.emit(get_parent())
	return true


## Abandons the sip: no heal, and the charge is kept.
func cancel_sip() -> void:
	_sipping = false


func is_sipping() -> bool:
	return _sipping


func speed_multiplier() -> float:
	return SIP_SPEED_MULTIPLIER if _sipping else 1.0


func refill() -> void:
	cancel_sip()
	charges = MAX_CHARGES
	EventBus.player_flask_changed.emit(charges, MAX_CHARGES)


func _on_damaged(_amount: float) -> void:
	cancel_sip()


func _on_checkpoint_rested(_checkpoint: Node) -> void:
	refill()
