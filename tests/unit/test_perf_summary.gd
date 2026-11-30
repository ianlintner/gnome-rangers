extends GutTest
## Summary math for fight_perf.gd is pure and must not depend on a GPU or a rendered fight.
## Bind by path, not by global class_name: this is capture tooling, not gameplay plumbing.

const PerfSummary: Script = preload("res://tools/capture/perf_summary.gd")


func test_summary_on_synthetic_sample() -> void:
	var frames: Array[float] = []
	for _i: int in range(19):
		frames.append(0.01)
	frames.append(0.05)  # one 20 fps hitch among 100 fps frames
	var summary: Dictionary = PerfSummary.summarize(frames)
	assert_eq(summary[&"frames"], 20)
	assert_almost_eq(float(summary[&"avg_fps"]), 83.3333, 0.001, "avg is frames / total time")
	assert_almost_eq(
		float(summary[&"p5_fps"]), 100.0, 0.001, "p5 ignores a single slow frame at n=20"
	)
	assert_almost_eq(float(summary[&"min_fps"]), 20.0, 0.001, "min reflects the hitch")


func test_summary_ignores_invalid_samples() -> void:
	var frames: Array[float] = [0.0, -0.01, 0.02, 0.01]
	var summary: Dictionary = PerfSummary.summarize(frames)
	assert_eq(summary[&"frames"], 2)
	assert_almost_eq(float(summary[&"avg_fps"]), 66.6667, 0.001)
	assert_eq(summary[&"p5_fps"], 50.0)
	assert_eq(summary[&"min_fps"], 50.0)
	assert_eq(
		PerfSummary.summarize([] as Array[float]),
		{
			&"frames": 0,
			&"avg_fps": 0.0,
			&"p5_fps": 0.0,
			&"min_fps": 0.0,
		}
	)


func test_summary_line_matches_contract() -> void:
	var summary: Dictionary = PerfSummary.summarize([0.01, 0.02] as Array[float])
	assert_eq(
		PerfSummary.summary_line("dev", summary),
		"tier=dev frames=2 avg_fps=66.67 p5_fps=50.00 min_fps=50.00"
	)
