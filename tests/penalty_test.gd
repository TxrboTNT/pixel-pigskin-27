extends SceneTree
## Penalties: enforcement by the NFL rules (spot fouls, half the distance, automatic first
## downs, loss of down), accept / decline choices, then whole supersimmed games to see how
## often flags fly (NFL: ~13-15 flags a game, ~12 accepted).
##   godot --headless --path . --quit-after 50 --script res://tests/penalty_test.gd -- 4

var problems := 0


func _check(what: String, got, want) -> void:
	if str(got) != str(want):
		print("PROBLEM: %s: got %s, want %s" % [what, got, want])
		problems += 1


func _st(yl: int, dn: int, dist: int) -> Dictionary:
	return {yardline = yl, down = dn, distance = dist, player_ball = true, cpu_ball = false, player_score = 0, cpu_score = 0,
			trigger_kickoff = false, pat = false, play_filter = "ALL", safety_kickoff = false}


func _dd(s: Dictionary) -> String:
	return "%d&%d@%d%s" % [s.down, s.distance, s.yardline, "" if s.player_ball else " (over)"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 4
	Session.vs_cpu = true
	Session.home_team = Teams.get_team(14)
	Session.away_team = Teams.get_team(19)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.request_new_game()
	var g := Game.new()
	g.reset_game()
	var P := g.penalties
	# ---- enforcement ----
	var hold := Penalties._foul("HOLDING", "Holding", true, null, 10)
	_check("holding 1st&10 own 30", _dd(P.accept_state(hold, _st(30, 1, 10), _st(36, 2, 4))), "1&20@20")
	_check("holding at own 8 (half the distance)", _dd(P.accept_state(hold, _st(8, 2, 5), _st(8, 2, 5))), "2&9@4")
	var dpi := Penalties._foul("DPI", "DPI", false, null, 0, "spot")
	dpi.spot = 22.0
	dpi.auto_first = true
	_check("DPI 22 yards downfield from the 40", _dd(P.accept_state(dpi, _st(40, 3, 8), _st(40, 4, 8))), "1&10@62")
	dpi.spot = 70.0
	_check("DPI in the end zone", _dd(P.accept_state(dpi, _st(40, 3, 8), _st(40, 4, 8))), "1&1@99")
	var rough := Penalties._foul("ROUGHING_PASSER", "Roughing", false, null, 15)
	rough.auto_first = true
	_check("roughing at the 90 (half the distance)", _dd(P.accept_state(rough, _st(90, 3, 10), _st(90, 4, 10))), "1&5@95")
	var fs := Penalties._foul("FALSE_START", "False start", true, null, 5)
	_check("false start 2nd&7 at 40", _dd(P.accept_state(fs, _st(40, 2, 7), _st(40, 2, 7))), "2&12@35")
	var off := Penalties._foul("OFFSIDE", "Offside", false, null, 5)
	_check("offside on 3rd&2 = first down", _dd(P.accept_state(off, _st(40, 3, 2), _st(40, 3, 2))), "1&10@45")
	var grd := Penalties._foul("GROUNDING", "Grounding", true, null, 10)
	grd.loss_of_down = true
	_check("grounding 2nd&10 at 50", _dd(P.accept_state(grd, _st(50, 2, 10), _st(50, 3, 10))), "3&20@40")
	_check("grounding on 4th: ball over", _dd(P.accept_state(grd, _st(50, 4, 10), _st(50, 4, 10))), "1&10@60 (over)")
	var fm := Penalties._foul("FACE_MASK", "Face mask", false, null, 15, "end")
	fm.auto_first = true
	_check("face mask added to the end of a 12-yard run", _dd(P.accept_state(fm, _st(30, 1, 10), _st(42, 1, 10))), "1&10@57")
	# ---- choices ----
	var after_inc := _st(30, 4, 10)        # 3rd & 10 incomplete -> 4th & 10
	var acc := P.accept_state(hold, _st(30, 3, 10), after_inc)
	_check("defense declines holding on a 3rd-down incompletion", Penalties.best_choice(hold, acc, after_inc, _st(30, 3, 10)), false)
	var after_gain := _st(45, 2, 5)        # 1st & 10: 5-yard gain
	var acc2 := P.accept_state(hold, _st(40, 1, 10), after_gain)
	_check("defense accepts holding on a 5-yard gain", Penalties.best_choice(hold, acc2, after_gain, _st(40, 1, 10)), true)
	var dh := Penalties._foul("DEF_HOLDING", "Defensive holding", false, null, 5)
	dh.auto_first = true
	var after_long := _st(70, 1, 10)       # 30-yard catch
	var acc3 := P.accept_state(dh, _st(40, 2, 8), after_long)
	_check("offense declines defensive holding after a 30-yard catch", Penalties.best_choice(dh, acc3, after_long, _st(40, 2, 8)), false)
	# ---- the user snaps it: no auto-snap, delay of game when the play clock runs out ----
	Session.vs_cpu = true
	Session.action = true
	Session.home_team = Teams.get_team(14)
	Session.away_team = Teams.get_team(19)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_return = false
	Session.cpu_return = true
	Session.request_new_game()
	var gs := Game.new()
	gs.overtime_toss_requested.connect(func() -> void: gs.enter())
	gs.enter()
	var waited := 0.0
	var snapped_early := false
	var steps2 := 0
	while steps2 < 60000 and gs.penalty_log.filter(func(e): return e.id == "DELAY_OF_GAME").is_empty():
		steps2 += 1
		if gs.clock.quarter_transition:
			gs.clock.skip_transition()
		var sm2 := gs.live_sim
		if sm2 != null and sm2.wait_meter and sm2.kick_input.is_empty():
			sm2.kick_input = {power = 0.8, aim = 0.0, acc = 0.9}
		if gs.live_sim == null and gs.presnap == null and not gs.animating() and not gs.lineup:
			gs.sim_coach.update(100.0)          # call P1's plays
		if not gs.pending_penalty.is_empty():
			gs.decide_penalty(true)
		var was_set: bool = gs.presnap != null and gs.player_ball
		gs.update(100.0)
		if was_set:
			waited += 0.1
			if gs.live_sim != null and gs.live_sim.kind == "SCRIMMAGE":
				snapped_early = true
				break
		elif gs.presnap != null and not gs.player_ball and gs.presnap.ms_total > 2000.0:
			pass                                # the CPU offense snaps on its own
	_check("the user's offense was never snapped for him", snapped_early, false)
	_check("delay of game when the play clock ran out", gs.penalty_log.filter(func(e): return e.id == "DELAY_OF_GAME").size() > 0, true)
	print("waited %.1f s at the line before the delay of game" % waited)

	# ---- whole games ----
	var t0 := Time.get_ticks_msec()
	var total := 0
	var accepted := 0
	var kinds := {}
	for n in games:
		Session.vs_cpu = true
		Session.action = false
		Session.home_team = Teams.get_team(1 + n * 5 % 32)
		Session.away_team = Teams.get_team(1 + (n * 11 + 3) % 32)
		Session.player_team = Session.home_team
		Session.cpu_team = Session.away_team
		Session.request_new_game()
		var gm := Game.new()
		gm.overtime_toss_requested.connect(func() -> void: gm.enter())
		gm.enter()
		gm.start_supersim("game")
		var steps := 0
		while not gm.clock.game_over and steps < 200000:
			if gm.clock.quarter_transition:
				gm.clock.skip_transition()
			if not gm.pending_penalty.is_empty():
				print("PROBLEM: a supersim left a flag pending"); problems += 1
				gm.decide_penalty(true)
			gm.update(100.0)
			steps += 1
			if gm.supersim == "":
				gm.start_supersim("game")
		if not gm.clock.game_over:
			print("PROBLEM: game %d never ended" % n); problems += 1
		total += gm.penalty_log.size()
		for e in gm.penalty_log:
			kinds[e.name] = kinds.get(e.name, 0) + 1
			if e.accepted:
				accepted += 1
		print("game %d: %d flags (%d accepted), score %d-%d, %d snaps" % [n, gm.penalty_log.size(),
				gm.penalty_log.filter(func(e): return e.accepted).size(), gm.away_score(), gm.home_score(), gm.snap_count])
	var ks := kinds.keys()
	ks.sort_custom(func(a, b): return kinds[a] > kinds[b])
	print("per game: %.1f flags, %.1f accepted   %s" % [float(total) / games, float(accepted) / games, ks.map(func(k): return "%s %d" % [k, kinds[k]])])
	var per := float(total) / games
	if per < 6.0 or per > 24.0:
		print("PROBLEM: %.1f flags a game" % per); problems += 1
	print("PENALTY TEST: %d problems in %.1fs" % [problems, (Time.get_ticks_msec() - t0) / 1000.0])
	quit()
