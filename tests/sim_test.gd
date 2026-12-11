extends SceneTree
## Headless full-game simulation: the CPU coach drives player 2, a scripted "human" drives
## player 1 (random calls with a human-ish delay, sometimes swapping personnel late).
## Checks for stalls, out-of-range state and games that never end.
##   godot --headless --path . --script res://tests/sim_test.gd -- 6

var _wait := -1.0
var _shown := false
var _swapped := false
var _formation: OffFormation
var _checked := 0
var _timeouts := 0
var _problems := 0
var _kinds := {}


## The simulated play must be sane: 22 players, positions on (or just off) the field,
## a sensible length, and the result applied without breaking the game state.
func _check_view(g: Game) -> void:
	if g.play_clock_negative():
		_bad("play clock negative", g)
	var v: PlayView = g.play_view
	var sim: PlaySim = g.last_sim
	if v == null or sim == null or v.phase != PlayView.Phase.PLAY:
		return
	_checked += 1
	var key: String = v.kind + "/" + str(sim.result.get("how", "?"))
	_kinds[key] = _kinds.get(key, 0) + 1
	var offn := 0
	var defn := 0
	for a in v.actors:
		if a.team == null: _bad("actor without team " + a.role, g)
		if a.off: offn += 1
		else: defn += 1
	if offn != 11 or defn != 11:
		_bad("%d on %d (%s)" % [offn, defn, v.kind], g)
	if sim.frames.is_empty():
		_bad("no frames", g)
	for f in [sim.frames[0], sim.frames[-1]]:
		for p in f.pos:
			if is_nan(p.x) or is_nan(p.y) or absf(p.x) > 40 or p.y < -130 or p.y > 130:
				_bad("bad position %s" % p, g)
				break
	if sim.t > PlaySim.MAX_T + 5.9:
		_bad("play ran out of time (%s)" % sim.result.get("how", "?"), g)
	if g.yardline < 0 or g.yardline > 100:
		_bad("yardline %d" % g.yardline, g)


func _bad(what: String, g: Game) -> void:
	_problems += 1
	if _problems <= 12:
		print("  PROBLEM: ", what, "   [", g.last_call_summary, "]  ", g.message)


func _initialize() -> void:
	Session.action = false        # this test checks the simulated plays and their animation
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 4
	Session.vs_cpu = true
	var t0 := Time.get_ticks_msec()
	for diff in 3:
		Session.difficulty = diff
		var cpu_w := 0
		var hum_w := 0
		var ties := 0
		var pts := 0
		var snaps := 0
		var cpu_runs := 0
		var cpu_plays := 0
		for n in games:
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
			var last_snap := 0
			var since_snap := 0.0
			var frames := 0
			while not g.clock.game_over:
				var p2: PlaySelector = g.selector(1)
				var lock2: Option = p2.locked
				_human(g, 16.6667)
				if (g.lineup or g.presnap != null) and randf() < 0.003 and g.player_timeouts > 0:
					g.call_timeout(Controls.P1)      # back to the huddle mid-setup
					_timeouts += 1
				if g.presnap != null and g.presnap.ms_total > 2000.0:
					g.presnap.snap()      # the scripted offense snaps it
				if not g.pending_penalty.is_empty():
					g.decide_penalty(randf() < 0.7)      # the scripted user decides flags
				g.update(16.6667)
				frames += 1
				since_snap += 16.6667
				if g.snap_count != last_snap:
					_check_view(g)
					if n == 0 and diff == 1 and g.snap_count > 3 and g.snap_count < 30:
						print("  PBP  ", g.message)
					last_snap = g.snap_count
					since_snap = 0
					snaps += 1
					_wait = -1
					_shown = false
					_swapped = false
					if lock2 != null and lock2.off_play != null:
						cpu_plays += 1
						if lock2.off_play.is_run():
							cpu_runs += 1
				if not g.clock.quarter_transition and since_snap > 90000:
					push_error("STALL roles %s/%s locked %s/%s filter %s" % [g.selector(0).role, g.selector(1).role,
						g.selector(0).is_locked(), g.selector(1).is_locked(), g.play_filter])
					quit(1)
					return
				if g.yardline < 0 or g.yardline > 100:
					push_error("yardline " + str(g.yardline))
					quit(1)
					return
				if g.player_ball == g.cpu_ball:
					push_error("possession both/neither")
					quit(1)
					return
				if frames > 60 * 60 * 60 * 4:
					push_error("game never ended")
					quit(1)
					return
			pts += g.player_score + g.cpu_score
			if n == 0 and diff == 1:
				_box(g)
			if g.cpu_score > g.player_score: cpu_w += 1
			elif g.cpu_score < g.player_score: hum_w += 1
			else: ties += 1
		print("%s: CPU W-L-T %d-%d-%d  pts/game %.1f  snaps/game %.0f  CPU run%% %.0f" % [
			CpuCoach.DIFFICULTIES[diff].label, cpu_w, hum_w, ties, float(pts) / games, float(snaps) / games,
			100.0 * cpu_runs / maxi(1, cpu_plays)])
	print("view checks: %d snaps checked, %d problems, %d setup timeouts" % [_checked, _problems, _timeouts])
	for k in _kinds:
		print("   ", k, ": ", _kinds[k])
	print("OK  %d games in %.1fs" % [games * 3, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)


func _box(g: Game) -> void:
	for ro in [g.player_roster, g.cpu_roster]:
		var team: Team = g.player_team if ro == g.player_roster else g.cpu_team
		print("---- ", team.name, " ", g.player_score if ro == g.player_roster else g.cpu_score)
		for pl in ro.all_players:
			if pl.attempts > 0:
				print("  PASS %-20s %d/%d %d yds %d TD %d INT, sacked %d" % [pl.name, pl.completions, pl.attempts, pl.pass_yds, pl.pass_tds, pl.ints_thrown, pl.sacks_taken])
		for pl in ro.rushers().slice(0, 3):
			print("  RUSH %-20s %d-%d (%.1f) long %d, %d TD" % [pl.name, pl.rush_att, pl.rush_yds, pl.yards_per_carry(), pl.longest_rush, pl.rush_tds])
		for pl in ro.receivers().slice(0, 4):
			print("  REC  %-20s %d/%d %d yds long %d, %d TD" % [pl.name, pl.catches, pl.targets, pl.rec_yds, pl.longest_catch, pl.rec_tds])
		for pl in ro.tacklers().slice(0, 4):
			print("  DEF  %-20s %d-%d tkl, %.1f sk, %d INT" % [pl.name, pl.solo_tackles, pl.assist_tackles, pl.sacks, pl.ints])
		var k: Player = ro.k
		print("  KICK %s FG %d/%d XP %d/%d   PUNT %s %d for %d" % [k.name, k.fg_made, k.fg_att, k.xp_made, k.xp_att, ro.p.name, ro.p.punts, ro.p.punt_yds])


## Scripted opponent for player 1.
func _human(g: Game, delta: float) -> void:
	var s: PlaySelector = g.selector(0)
	if s.is_passive() or s.is_locked():
		return
	if _wait < 0:
		_wait = randf_range(600, 7600)
	_wait -= delta
	if _wait > 0:
		return
	match s.role:
		PlaySelector.Role.OFFENSE:
			if g.play_filter != "TWO POINT" and g.down == 4:
				var code := -1
				if 100 - g.yardline + 17 <= 50: code = Option.FIELD_GOAL
				elif not (g.distance <= 1 and g.yardline > 50): code = Option.PUNT
				if code > 0:
					s.ai_lock(Option.of(Option.Kind.SPECIAL, "PUNT" if code == Option.PUNT else "FIELD GOAL", "KICK", "", code))
					return
			var forms := OffensivePlaybook.formations()
			if not _shown:
				_formation = forms.pick_random()
				s.ai_show_formation(_formation)
				_shown = true
				_wait = randf_range(400, 3400)
			elif not _swapped and randf() < 0.25:
				_formation = forms.pick_random()
				s.ai_show_formation(_formation)
				_swapped = true
				_wait = randf_range(2500, 4000)
			else:
				var ps := _formation.plays.filter(func(p): return p.concept != "HailMary")
				if ps.is_empty():
					ps = _formation.plays
				s.ai_lock(Option.of_off_play(ps.pick_random()))
		PlaySelector.Role.DEFENSE:
			var unit := g.shown_offense_unit()
			if unit == "" and g.clock.play_clock > 6 * GameClock.UNITS_PER_SECOND:
				return
			var all := []
			for f in DefensivePlaybook.formations():
				for d in f.plays:
					var st: bool = d.call.is_special_teams()
					if unit == "PUNT UNIT":
						if d.call.id == "PUNT_RETURN": all.append(d)
					elif unit == "FIELD GOAL UNIT":
						if d.call.id == "FG_BLOCK": all.append(d)
					elif not st:
						all.append(d)
			s.ai_lock(Option.of_def_play(all.pick_random()))
		_:
			var o := s.options()
			s.ai_lock(o[0] if randf() < 0.85 else o.pick_random())
