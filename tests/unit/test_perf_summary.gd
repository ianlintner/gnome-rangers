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


func test_software_renderers_are_not_perf_evidence() -> void:
	var gpu: int = RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
	var cpu: int = RenderingDevice.DEVICE_TYPE_CPU
	assert_true(PerfSummary.is_software_adapter("llvmpipe (LLVM 19.1.7, 256 bits)", gpu))
	assert_true(PerfSummary.is_software_adapter("Some Driver", cpu))
	assert_true(PerfSummary.is_software_adapter("", gpu), "unknown adapter")
	assert_false(PerfSummary.is_software_adapter("NVIDIA GeForce RTX 3080", gpu))
	assert_false(PerfSummary.is_software_adapter("AMD Radeon 780M Graphics (RADV PHOENIX)", gpu))


func test_only_a_won_fight_is_a_complete_run() -> void:
	assert_eq(PerfSummary.outcome(true, 0, false), "victory")
	assert_eq(PerfSummary.outcome(false, 1, false), "bot_died")
	assert_eq(PerfSummary.outcome(true, 1, false), "bot_died", "a traded death is not a clean run")
	assert_eq(PerfSummary.outcome(false, 0, true), "timeout")
	assert_eq(PerfSummary.outcome(false, 0, false), "incomplete")


func test_an_act_two_log_never_lands_on_the_act_one_baseline() -> void:
	var legacy: String = "res://docs/perf/final_fight_fps.txt"
	assert_eq(PerfSummary.log_path(1, "dev", legacy), "res://docs/perf/final_fight_dev.txt")
	assert_eq(PerfSummary.log_path(2, "dev", legacy), legacy)
	assert_eq(PerfSummary.log_path(1, "high", ""), "res://docs/perf/final_fight_high.txt")
	assert_eq(PerfSummary.log_path(2, "dev", ""), "res://docs/perf/briar_fight_dev.txt")
	assert_eq(PerfSummary.log_path(2, "dev", "C:/x/briar.txt"), "C:/x/briar.txt")


func test_a_failed_log_write_is_reported() -> void:
	var lines := PackedStringArray(["outcome=victory"])
	var path: String = "user://perf_write_test.txt"
	assert_true(PerfSummary.write_log(path, lines))
	assert_eq(FileAccess.get_file_as_string(path), "outcome=victory\n")
	DirAccess.remove_absolute(path)
	# Linux's /dev/full opens fine and then refuses every byte.
	if FileAccess.file_exists("/dev/full"):
		assert_false(PerfSummary.write_log("/dev/full", lines))
