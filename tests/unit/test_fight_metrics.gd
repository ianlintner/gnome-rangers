extends GutTest
## Pure timing and formatting checks for the bot-fight metrics helper.


func test_duration_is_zero_until_the_fight_engages() -> void:
	var metrics := FightMetrics.new(FightBot.Plan.ON_FOOT)
	assert_eq(metrics.duration(), 0.0)
	metrics.engaged_at = 10.0
	metrics.game_time = 25.0
	assert_almost_eq(metrics.duration(), 15.0, 0.001)
	metrics.ended_at = 40.0
	assert_almost_eq(metrics.duration(), 30.0, 0.001)


func test_phase2_time_stops_when_the_fight_ends() -> void:
	var metrics := FightMetrics.new(FightBot.Plan.MOUNTED)
	metrics.engaged_at = 0.0
	metrics.game_time = 5.0
	metrics.phase = 2
	metrics.phase2_started_at = 5.0
	metrics.tick(8.0)
	metrics.tick(12.0)
	assert_almost_eq(metrics.phase2_time, 7.0, 0.001)
	metrics.ended_at = 12.0
	metrics.tick(20.0)
	assert_almost_eq(metrics.phase2_time, 7.0, 0.001)


func test_summary_line_reports_seed_plan_outcome_and_hits() -> void:
	var metrics := FightMetrics.new(FightBot.Plan.MOUNTED)
	metrics.run_seed = 42
	metrics.engaged_at = 1.0
	metrics.ended_at = 31.0
	metrics.outcome = "victory"
	metrics.hits[&"pounce"] = 2
	var line: String = metrics.summary_line()
	assert_string_contains(line, "seed=42")
	assert_string_contains(line, "plan=MOUNTED")
	assert_string_contains(line, "outcome=victory")
	assert_string_contains(line, "duration=30.0s")
	assert_string_contains(line, "pounce=2")
