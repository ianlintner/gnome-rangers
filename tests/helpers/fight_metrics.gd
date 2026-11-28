class_name FightMetrics
extends RefCounted
## Game-time measurements for one headless bot fight (`tests/integration/test_bot_fight.gd`).
##
## All timings are game seconds taken from [FightBot]game_time, never wall clock: the bot
## ticks this object once per physics frame. The clock starts at `boss_engaged` and stops at
## `boss_defeated` or `player_died`, so travel to the arena is excluded. Phase-2 time is the
## part of that interval spent at boss phase 2 or higher. Hit tallies are the bot's own
## per-type counters on the boss, shared by reference.

## Damage categories counted in [member hits].
const HIT_TYPES: Array[StringName] = [&"melee", &"arrow", &"pounce", &"mounted_arrow"]

var plan_name: String = ""
var run_seed: int = 0
## Game time of the last bot tick.
var game_time: float = 0.0
## Game time of `boss_engaged`, or -1 before the fight starts.
var engaged_at: float = -1.0
## Game time of the win/death that closed the fight, or -1 while it is open.
var ended_at: float = -1.0
## `incomplete`, `victory` or `death`.
var outcome: String = "incomplete"
var deaths: int = 0
var phase: int = 1
var phase2_started_at: float = -1.0
var phase2_time: float = 0.0
var hits: Dictionary = {}


func _init(bot_plan: FightBot.Plan = FightBot.Plan.IDLE) -> void:
	plan_name = String(FightBot.Plan.keys()[bot_plan])
	for kind: StringName in HIT_TYPES:
		hits[kind] = 0


## Subscribes to the fight events. Safe to call more than once.
func start() -> void:
	if EventBus.boss_engaged.is_connected(_on_boss_engaged):
		return
	EventBus.boss_engaged.connect(_on_boss_engaged)
	EventBus.boss_phase_changed.connect(_on_boss_phase_changed)
	EventBus.boss_defeated.connect(_on_boss_defeated)
	EventBus.player_died.connect(_on_player_died)


## Unsubscribes; the signals are autoloaded and outlive a single test run.
func stop() -> void:
	if not EventBus.boss_engaged.is_connected(_on_boss_engaged):
		return
	EventBus.boss_engaged.disconnect(_on_boss_engaged)
	EventBus.boss_phase_changed.disconnect(_on_boss_phase_changed)
	EventBus.boss_defeated.disconnect(_on_boss_defeated)
	EventBus.player_died.disconnect(_on_player_died)


## Called once per physics tick by [FightBot]; `now` is its game-time clock.
func tick(now: float) -> void:
	var elapsed: float = maxf(0.0, now - game_time)
	game_time = now
	if engaged_at >= 0.0 and ended_at < 0.0 and phase >= 2 and phase2_started_at >= 0.0:
		phase2_time += elapsed


## Fight duration in game seconds: engage to win/death, or to the last tick if still open.
func duration() -> float:
	if engaged_at < 0.0:
		return 0.0
	var end: float = ended_at if ended_at >= 0.0 else game_time
	return maxf(0.0, end - engaged_at)


## One line per run, with enough context to paste straight into `docs/balance.md`.
func summary_line() -> String:
	var kinds: PackedStringArray = PackedStringArray()
	for kind: StringName in HIT_TYPES:
		kinds.append("%s=%d" % [kind, hits.get(kind, 0)])
	return (
		"FIGHT_METRICS seed=%d plan=%s outcome=%s duration=%.1fs deaths=%d phase2=%.1fs hits=%s"
		% [run_seed, plan_name, outcome, duration(), deaths, phase2_time, ",".join(kinds)]
	)


func _on_boss_engaged(_boss: Node) -> void:
	# A fresh engagement starts a fresh attempt; deaths stay cumulative for the run.
	engaged_at = game_time
	ended_at = -1.0
	outcome = "incomplete"
	phase = 1
	phase2_started_at = -1.0
	phase2_time = 0.0


func _on_boss_phase_changed(_boss: Node, new_phase: int) -> void:
	phase = new_phase
	if new_phase >= 2 and phase2_started_at < 0.0 and engaged_at >= 0.0 and ended_at < 0.0:
		phase2_started_at = game_time


func _on_boss_defeated(_boss: Node) -> void:
	if engaged_at >= 0.0 and ended_at < 0.0:
		ended_at = game_time
		outcome = "victory"


func _on_player_died() -> void:
	deaths += 1
	if engaged_at >= 0.0 and ended_at < 0.0:
		ended_at = game_time
		outcome = "death"
