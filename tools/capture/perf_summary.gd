class_name PerfSummary
extends RefCounted
## Pure FPS summary math for the full-fight perf log (headless-testable, no rendering device).
##
## The input is one sample per rendered frame: the wall-clock frame time in seconds.
## `avg_fps` is frames / total time; `p5_fps` is the inverse of the 95th-percentile
## frame time (nearest rank), i.e. the fps floor the slowest 5 % of frames stay above;
## `min_fps` is the inverse of the worst frame. Non-positive and non-finite samples
## are ignored so a stalled first frame cannot poison the summary.

## Number of frames, average fps, fifth-percentile fps and minimum fps.
const FIELDS: Array[StringName] = [&"frames", &"avg_fps", &"p5_fps", &"min_fps"]

const P5_QUANTILE: float = 0.95


## Summarises per-frame render times. Returns zeros when there are no usable samples.
static func summarize(frame_times: Array[float]) -> Dictionary:
	var times: Array[float] = []
	for frame_time: float in frame_times:
		if is_finite(frame_time) and frame_time > 0.0:
			times.append(frame_time)
	var count: int = times.size()
	if count == 0:
		return {&"frames": 0, &"avg_fps": 0.0, &"p5_fps": 0.0, &"min_fps": 0.0}
	times.sort()
	var total: float = 0.0
	for frame_time: float in times:
		total += frame_time
	# Nearest-rank 95th percentile of frame time: rank = ceil(0.95 * n), 1-based.
	var slow_rank: int = clampi(ceili(P5_QUANTILE * float(count)), 1, count)
	return {
		&"frames": count,
		&"avg_fps": float(count) / total,
		&"p5_fps": 1.0 / times[slow_rank - 1],
		&"min_fps": 1.0 / times[count - 1],
	}


## The single summary line appended to every fight perf log.
static func summary_line(tier: String, summary: Dictionary) -> String:
	return (
		"tier=%s frames=%d avg_fps=%.2f p5_fps=%.2f min_fps=%.2f"
		% [
			tier,
			int(summary[&"frames"]),
			float(summary[&"avg_fps"]),
			float(summary[&"p5_fps"]),
			float(summary[&"min_fps"]),
		]
	)
