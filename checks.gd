extends SceneTree

const Schedule = preload("res://schedule.gd")

func _initialize() -> void:
	var first = Schedule.snapshot(-1).pilots[0]
	assert(not first.airborne and first.completed == 0 and first.position == Schedule.POINTS[0])
	assert(not Schedule.snapshot(299.99).pilots[0].airborne)
	var takeoff = Schedule.snapshot(300).pilots[0]
	assert(takeoff.airborne and takeoff.progress == 0.0)
	var middle = Schedule.snapshot(600).pilots[0]
	assert(middle.airborne and middle.progress == 0.5 and middle.air_seconds == 300)
	assert(middle.position == Schedule.POINTS[0].lerp(Schedule.POINTS[1], 0.5))
	assert(Schedule.snapshot(899.99).history.is_empty())
	var landed = Schedule.snapshot(900).pilots[0]
	assert(not landed.airborne and landed.completed == 1 and landed.position == Schedule.POINTS[1])
	assert(landed.air_seconds == 600 and landed.leg.departure == 1200)
	assert(Schedule.snapshot(1200).history.size() == 2)
	var clock := 0.0
	var logbook := []
	var live := {}
	for i in 3600:
		clock += 1.0
		live = Schedule.snapshot(clock)
		for crew in 2:
			var p = live.pilots[crew]
			assert(p.progress >= 0 and p.progress < 1)
			if not live.history.is_empty() and live.history[0].arrival == clock and live.history[0].crew == crew:
				logbook.push_front(live.history[0])
	assert(logbook.size() == 7)
	assert(logbook.slice(0, Schedule.HISTORY) == live.history)
	assert(live == Schedule.snapshot(3600))
	# Сохранение в середине рейса. После загрузки нужна только отметка времени.
	var save := JSON.stringify({"war_clock": 1830.25})
	var restored: float = JSON.parse_string(save).war_clock
	assert(Schedule.snapshot(restored) == Schedule.snapshot(1830.25))
	assert(Schedule.snapshot(restored + 1769.75) == live)
	assert(Schedule.snapshot(900).pilots[0] == landed)
	var late := Schedule.snapshot(86400 * 365)
	assert(late.history.size() == Schedule.HISTORY and late.pilots[0].completed == 35040)
	for offset in [0, 86400 * 365]:
		var times := []
		var checksum := 0
		for batch in 21:
			var start := Time.get_ticks_usec()
			for i in 1000:
				checksum += Schedule.snapshot(offset + 7200 + i).pilots[0].completed
			if batch > 0:
				times.append(Time.get_ticks_usec() - start)
		times.sort()
		print("offset_s=%d median_us_per_snapshot=%.3f p95_us_per_snapshot=%.3f checksum=%d" % [
			offset, (times[9] + times[10]) / 2000.0, times[18] / 1000.0, checksum])
	print("TRAINING_OK")
	quit()
