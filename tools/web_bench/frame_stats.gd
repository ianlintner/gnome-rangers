extends RefCounted
## Pure frame-time math of the browser benchmark, over every recorded frame in order.


## The lowest frame rate of any one-second stretch of the run, wherever it starts. A frame that
## straddles an end of the stretch counts for the part inside it. A run shorter than a second
## is rated as a whole; no frames rate 0.
static func min_one_second_fps(frame_ms: Array[float]) -> float:
	var ends := PackedFloat64Array()
	var total: float = 0.0
	for ms: float in frame_ms:
		total += ms
		ends.append(total)
	if total <= 0.0:
		return 0.0
	if total < 1000.0:
		return frame_ms.size() * 1000.0 / total
	# The count in a sliding window is lowest where one of its ends sits on a frame boundary.
	var lowest: float = INF
	for index: int in range(-1, ends.size()):
		var edge: float = 0.0 if index < 0 else ends[index]
		for start: float in [edge, edge - 1000.0]:
			if start < 0.0 or start + 1000.0 > total:
				continue
			lowest = minf(
				lowest, _frames_before(ends, start + 1000.0) - _frames_before(ends, start)
			)
	return lowest


## `value` cut, not rounded, to two decimals, so a report never lifts a rate over a floor.
static func floor_2(value: float) -> String:
	return "%.2f" % (floorf(value * 100.0) / 100.0)


## Frames finished by `time`, counting the running one by its share.
static func _frames_before(ends: PackedFloat64Array, time: float) -> float:
	var index: int = ends.bsearch(time, false)
	if index >= ends.size():
		return float(ends.size())
	var begin: float = 0.0 if index == 0 else ends[index - 1]
	return index + (time - begin) / (ends[index] - begin)
