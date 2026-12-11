extends SceneTree
## In-game supersim, headless: whole games simmed by both CPU coaches ("game"), and games
## simmed "key" moment to key moment (restarting at each stop, like a user would).
##   godot --headless --path . --quit-after 50 --script res://tests/game_supersim_test.gd -- 4


func _new_game(n: int, vs_cpu: bool) -> Game:
	Session.vs_cpu = vs_cpu
	Session.difficulty = 1
	Session.home_team = Teams.get_team(1 + n % 32)
	Session.away_team = Teams.get_team(1 + (n * 7 + 3) % 32)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_left = true
	Session.player_right = false
	Session.player_return = n % 2 == 0
	Session.cpu_return = not Session.player_return
	Session.request_new_game()
	var g := Game.new()
	g.overtime_toss_requested.connect(func() -> void:
		Session.player_return = randf() < 0.5
		Session.cpu_return = not Session.player_return
		g.enter())
	g.enter()
	return g


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 3
	var t0 := Time.get_ticks_msec()
	var problems := 0
	for mode in ["game", "key", "quarter"]:
		var pts := 0
		var snaps := 0
		var stops := 0
		var reasons := {}
		for n in games:
			var g := _new_game(n, n % 2 == 0)
			g.start_supersim(mode)
			var steps := 0
			var last_head := ""
			while not g.clock.game_over:
				if g.clock.quarter_transition:
					g.clock.skip_transition()
				g.update(100.0)
				steps += 1
				if g.supersim == "":
					stops += 1
					var why: String = g.last_play.get("head", "?")
					var key := "q%d %s" % [g.clock.quarter, "4th down" if g.down == 4 else ("red zone" if g.yardline >= 80 else why.split(" ")[0])]
					reasons[key] = reasons.get(key, 0) + 1
					if (g.animating() or g.lineup or g.presnap != null) and not g.clock.game_over:
						print("PROBLEM: stopped mid-play"); problems += 1
					if g.selector(Controls.P1).is_locked() and not g.is_cpu_controlled(Controls.P1):
						print("PROBLEM: P1 still locked after the stop"); problems += 1
					g.start_supersim(mode)       # the "user" sims on
				if steps > 200000:
					print("PROBLEM: game never ended (%s)" % mode); problems += 1
					break
				if g.player_ball == g.cpu_ball:
					print("PROBLEM: possession both/neither"); problems += 1
					break
			pts += g.player_score + g.cpu_score
			snaps += g.snap_count
			if n == 0:
				print("  %s game 1: %s %d - %s %d, %d snaps, drive chart entries now %d, last: %s / %s" % [mode, g.player_team.abbr, g.player_score,
						g.cpu_team.abbr, g.cpu_score, g.snap_count, g.drive_log.size(), g.last_play.get("head", ""), g.last_play.get("text", "")])
		print("%s: pts/game %.1f, snaps/game %.0f, stops/game %.1f" % [mode, float(pts) / games, float(snaps) / games, float(stops) / games])
		if mode == "key":
			var ks := reasons.keys()
			ks.sort_custom(func(a, b): return reasons[a] > reasons[b])
			print("   stop reasons: ", ks.slice(0, 12).map(func(k): return "%s x%d" % [k, reasons[k]]))
	print("GAME SUPERSIM TEST: %d problems in %.1fs" % [problems, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)
