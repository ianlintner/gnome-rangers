extends GutTest
## Acorn Flask rules: commit window, charges, refusal, interrupt and refill.

var _actor: Node
var _health: HealthComponent
var _flask: FlaskComponent


func before_each() -> void:
	_actor = Node.new()
	_health = HealthComponent.new()
	_health.name = "Health"
	_actor.add_child(_health)
	_flask = FlaskComponent.new()
	_actor.add_child(_flask)
	add_child_autofree(_actor)
	_health.take_damage(60.0)


func after_each() -> void:
	GameState.clear()


## Ticks the flask by hand so the timing does not depend on the frame clock.
func _tick(seconds: float) -> void:
	_flask._physics_process(seconds)


func test_sip_heals_and_spends_a_charge_only_when_it_completes() -> void:
	watch_signals(EventBus)
	assert_true(_flask.try_sip())
	assert_signal_emitted_with_parameters(EventBus, "flask_used", [_actor])
	_tick(0.5)
	assert_true(_flask.is_sipping())
	assert_eq(_health.current, 40.0, "no heal before the sip ends")
	assert_eq(_flask.charges, 3)
	_tick(0.05)
	assert_false(_flask.is_sipping())
	assert_eq(_health.current, 85.0)
	assert_eq(_flask.charges, 2)
	assert_signal_emitted_with_parameters(EventBus, "player_flask_changed", [2, 3])


func test_sip_takes_0_55_seconds_of_physics_ticks() -> void:
	_flask.try_sip()
	await wait_physics_frames(30)
	assert_true(_flask.is_sipping(), "still sipping at 0.5 s")
	await wait_physics_frames(5)
	assert_false(_flask.is_sipping())
	assert_eq(_health.current, 85.0)


func test_speed_multiplier_applies_only_while_sipping() -> void:
	assert_eq(_flask.speed_multiplier(), 1.0)
	_flask.try_sip()
	assert_eq(_flask.speed_multiplier(), 0.55)
	_flask.cancel_sip()
	assert_eq(_flask.speed_multiplier(), 1.0)


func test_refuses_at_full_health_when_empty_dead_or_already_sipping() -> void:
	assert_true(_flask.try_sip())
	assert_false(_flask.try_sip(), "already sipping")
	_flask.cancel_sip()
	_flask.charges = 0
	assert_false(_flask.try_sip(), "no charges")
	_flask.charges = 3
	_health.reset()
	assert_false(_flask.try_sip(), "full health")
	_health.take_damage(500.0)
	assert_false(_flask.try_sip(), "dead")


func test_damage_cancels_with_no_heal_and_keeps_the_charge() -> void:
	_flask.try_sip()
	_tick(0.3)
	_health.take_damage(10.0)
	assert_false(_flask.is_sipping())
	_tick(0.5)
	assert_eq(_health.current, 30.0)
	assert_eq(_flask.charges, 3)


func test_refills_on_checkpoint_rest_and_run_reset() -> void:
	_flask.charges = 0
	EventBus.checkpoint_rested.emit(null)
	assert_eq(_flask.charges, 3)
	_flask.charges = 1
	_flask.try_sip()
	GameState.reset_run()
	assert_eq(_flask.charges, 3)
	assert_false(_flask.is_sipping(), "a reset drops the sip")
