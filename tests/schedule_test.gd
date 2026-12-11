extends SceneTree
## NFL schedules: the formula against the real 2026 schedule, and generated seasons.
##   godot --headless --path . --quit-after 50 --script res://tests/schedule_test.gd


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var problems := 0
	var hist := NflSchedule.real_history()
	# 2025 division finishes from nothing but the schedule's order isn't available here, so
	# check 2026's formula games against the real ones by matchup type instead.
	var real26: Array = hist["2026"]
	var real_set := {}
	for g in real26:
		real_set["%d-%d" % [g[0], g[1]]] = true
	# Place from 2026 itself: same-place games reveal it, so just measure rotation games.
	var place := {}
	for t in range(1, 33):
		place[t] = (t - 1) % 4
	var mine := NflSchedule.formula_games(2026, place, hist)
	var rot_same := 0
	var rot_total := 0
	for g in mine:
		var da := (int(g[0]) - 1) / 4
		var dh := (int(g[1]) - 1) / 4
		if da == dh or (da < 4) != (dh < 4):
			continue     # same-conference rotation only (cross-conference needs 2022 history)
		# Rotation games are the ones where the two divisions meet 16 times.
		var n := 0
		for h in mine:
			if (int(h[0]) - 1) / 4 == da and (int(h[1]) - 1) / 4 == dh or (int(h[0]) - 1) / 4 == dh and (int(h[1]) - 1) / 4 == da:
				n += 1
		if n == 16:
			rot_total += 1
			if real_set.has("%d-%d" % [g[0], g[1]]):
				rot_same += 1
	print("2026 rotation games matching the real schedule (home/away too): %d / %d" % [rot_same, rot_total])
	if rot_same != rot_total:
		problems += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for year in range(2027, 2033):
		for t in range(1, 33):
			place[t] = rng.randi_range(0, 3)
		for div in 8:
			var p := [0, 1, 2, 3]
			p.shuffle()
			for k in 4:
				place[div * 4 + k + 1] = p[k]
		var games := NflSchedule.formula_games(year, place, hist)
		var weeks := NflSchedule.assign_weeks(games, rng)
		var pairs := []
		var count := {}
		var homes := {}
		var byes := {}
		var b2b := 0
		for w in weeks.size():
			var seen := {}
			for g in weeks[w]:
				for t in g:
					if seen.has(t):
						print("PROBLEM %d week %d: team %d twice" % [year, w + 1, t]); problems += 1
					seen[t] = true
					count[t] = count.get(t, 0) + 1
				homes[g[1]] = homes.get(g[1], 0) + 1
				pairs.append(g)
			for t in range(1, 33):
				if not seen.has(t):
					if w + 1 < 5 or w + 1 > 14:
						print("PROBLEM %d: team %d bye in week %d" % [year, t, w + 1]); problems += 1
					byes[w + 1] = byes.get(w + 1, 0) + 1
			if w > 0:
				var prev := {}
				for g in weeks[w - 1]:
					prev[g[0]] = g[1]; prev[g[1]] = g[0]
				for g in weeks[w]:
					if prev.get(g[0], -1) == g[1]:
						b2b += 1
		for g in weeks[17]:
			if (int(g[0]) - 1) / 4 != (int(g[1]) - 1) / 4:
				print("PROBLEM %d: week 18 non-division game" % year); problems += 1
		for t in range(1, 33):
			if count.get(t, 0) != 17:
				print("PROBLEM %d: team %d plays %d" % [year, t, count.get(t, 0)]); problems += 1
			var hm: int = homes.get(t, 0)
			var want := 9 if (t <= 16) == (year % 2 == 1) else 8
			if hm != want:
				print("PROBLEM %d: team %d has %d home games (want %d)" % [year, t, hm, want]); problems += 1
		hist[str(year)] = pairs
		print("%d: %d games, byes per week %s, back-to-back rematches %d" % [year, pairs.size(), byes, b2b])
	print("SCHEDULE TEST: %d problems in %.1fs" % [problems, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)
