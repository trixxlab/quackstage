extends RefCounted
## Pure statistics. Milliseconds are completed process-to-process intervals.
## A missed budget and a spike are deliberately different measurements.

static func summarize(ms: Array, target_fps: float = 60.0) -> Dictionary:
	var n := ms.size()
	var budget := 1000.0 / target_fps
	var report := {"count": n, "target_fps": target_fps, "budget_ms": budget, "over_33ms": 0,
		"over_budget": 0, "max_consecutive_misses": 0, "stutters": 0, "worst_index": -1}
	if n == 0:
		return report
	var ordered := ms.duplicate()
	ordered.sort()
	var median: float = ordered[ceili(.5 * n) - 1]
	var spike := maxf(budget * 2.0, median * 2.5)
	var deviations: Array[float] = []
	var total := 0.0
	var missed_time := 0.0
	var run := 0
	var maximum := -1.0
	for i in n:
		var dt: float = ms[i]
		total += dt
		deviations.append(absf(dt - median))
		if dt > 1000.0 / 30.0:
			report.over_33ms += 1
		if dt > budget:
			run += 1
			report.over_budget += 1
			missed_time += dt - budget
			report.max_consecutive_misses = maxi(run, report.max_consecutive_misses)
		else:
			run = 0
		if dt >= spike:
			report.stutters += 1
		if dt > maximum:
			maximum = dt
			report.worst_index = i
	deviations.sort()
	report.merge({"mean_ms": total / n, "fps": 1000.0 * n / total, "duration_ms": total,
		"p50_ms": median, "p90_ms": ordered[ceili(.90 * n) - 1], "p95_ms": ordered[ceili(.95 * n) - 1],
		"p99_ms": ordered[ceili(.99 * n) - 1], "max_ms": maximum,
		"median_abs_deviation_ms": deviations[ceili(.5 * n) - 1], "over_budget_ms": missed_time,
		"miss_ratio": float(report.over_budget) / n, "stutter_threshold_ms": spike})
	return report
