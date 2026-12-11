extends SceneTree
## Action mode, headless: games where P1's snaps are played live by a scripted "player"
## (moves, throws to a receiver, jukes, dives) while the CPU calls P1's plays. Checks every
## live play finishes and the game ends normally.
##   godot --headless --path . --quit-after 50 --script res://tests/action_test.gd -- [games]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 1
	var problems := 0
	var t0 := Time.get_ticks_msec()
	Session.action = true
	Session.commentary = 3
	for n in games:
		Session.vs_cpu = true
		Session.difficulty = 1
		Session.home_team = Teams.get_team(14)
		Session.away_team = Teams.get_team(5 + n)
		Session.player_team = Session.home_team
		Session.cpu_team = Session.away_team
		Session.player_return = n % 2 == 0
		Session.cpu_return = not Session.player_return
		Session.request_new_game()
		var g := Game.new()
		g.overtime_toss_requested.connect(func() -> void: g.enter())
		g.enter()
		var rng := RandomNumberGenerator.new()
		rng.seed = 100 + n
		var lives := 0
		var stats := {passes = 0, completions = 0, sacks = 0, ints = 0, tds = 0, max_t = 0.0}
		var steps := 0
		var was_live := false
		while not g.clock.game_over and steps < 400000:
			steps += 1
			if g.clock.quarter_transition:
				g.clock.skip_transition()
			if g.live_sim == null:
				g.sim_coach.update(100.0)          # the CPU calls P1's plays in this test
			if g.presnap != null and g.player_ball:
				g.presnap.snap()
			# On defense, play a defensive tackle half the time (and call a stunt now and then).
			if g.presnap != null and not g.player_ball and g.presnap_pick >= 0 and not stats.has("dl_pick_%d" % g.snap_count):
				stats["dl_pick_%d" % g.snap_count] = true
				if rng.randf() < 0.5:
					for i in g.play_view.actors.size():
						var pa: PlayView.Actor = g.play_view.actors[i]
						if not pa.off and pa.role == "DL":
							g.presnap_pick = i
							break
				if rng.randf() < 0.4:
					g.presnap.set_stunt(["TE", "ET", "TWIST"][rng.randi_range(0, 2)])
			var sim := g.live_sim
			if sim != null:
				if not was_live:
					lives += 1
					was_live = true
				# The scripted player.
				var mv := Vector2.ZERO
				if sim.wait_meter and sim.kick_input.is_empty():
					stats.kicks = stats.get("kicks", 0) + 1
					sim.kick_input = {power = rng.randf_range(0.55, 1.0), aim = rng.randf_range(-0.3, 0.3), acc = rng.randf_range(0.6, 1.0)}
				if sim.kind != "SCRIMMAGE" and sim.human != null:
					mv = Vector2(rng.randf_range(-0.4, 0.4), 1.0 if sim.human.off else -1.0)
					stats.returns = stats.get("returns", 0) + (1 if sim.t < 0.05 + PlaySim.DT else 0)
				if sim.kind != "SCRIMMAGE":
					pass
				elif sim.human_off:
					if sim.can_throw() and sim.t > 1.4 + rng.randf() * 1.2:
						stats.passes += 1
						if rng.randf() < 0.08:
							sim.throw_away()
						else:
							var icons := sim.receiver_icons()
							if not icons.is_empty():
								sim.human_pass_icon(icons[rng.randi_range(0, icons.size() - 1)][1], rng.randf() < 0.3)
					elif sim.human != null and sim.human == sim.holder and sim.human != sim.qb:
						mv = Vector2(rng.randf_range(-0.5, 0.5), 1.0)
						var r := rng.randf()
						if r < 0.02: sim.human_juke(-1.0)
						elif r < 0.03: sim.human_spin()
						elif r < 0.04: sim.human_stiff_arm()
						elif r < 0.05: sim.human_hurdle()
						elif r < 0.052: sim.human_carrier_dive()
				else:
					if sim.can_rush_move() and rng.randf() < 0.1:
						sim.human_rush_move(PlaySim.RUSH_MOVES.keys()[rng.randi_range(0, PlaySim.RUSH_MOVES.size() - 1)])
					for e in sim.events.slice(stats.get("ev_seen", 0)):
						if e.type == "rush_move" and is_same(e.who, sim.human):
							stats.user_moves = stats.get("user_moves", 0) + 1
							if e.won:
								stats.user_wins = stats.get("user_wins", 0) + 1
					stats.ev_seen = sim.events.size()
					if sim.human != null:
						var c := sim._carrier()
						var tgt: Vector2 = c.pos if c != null else sim.ball_pos
						mv = (tgt - sim.human.pos).normalized()
						if c != null and sim.human.pos.distance_to(c.pos) < 2.5 and rng.randf() < 0.2:
							if rng.randf() < 0.5: sim.human_dive()
							else: sim.human_hit_stick()
						if sim.ball_state == "air" and rng.randf() < 0.1:
							sim.human_swat()
						if rng.randf() < 0.01:
							sim.switch_player()
				sim.inp = {move = mv, sprint = rng.randf() < 0.5}
				stats.max_t = maxf(stats.max_t, sim.t)
			elif was_live:
				was_live = false
				stats.ev_seen = 0
				var k: String = g.last_play.get("kind", "")
				if k == "catch": stats.completions += 1
				if k == "sack": stats.sacks += 1
				if k == "int": stats.ints += 1
				if g.last_play.get("td", false): stats.tds += 1
			if not g.pending_penalty.is_empty():
				g.decide_penalty(randf() < 0.7)      # the scripted user decides flags
			g.update(100.0)
			if steps % 3000 == 0 and n == 0 and steps < 12001:
				var o := g.selector(Controls.P1)
				var d := g.selector(Controls.P2)
				print("  step %d: snap %d live %s lineup %s presnap %s anim %s q%d %s  P1 role %d locked %s passive %s  P2 role %d locked %s  trigger_ko %s pat %s filter %s" % [steps, g.snap_count, g.live_sim != null, g.lineup, g.presnap != null, g.animating(), g.clock.quarter, g.clock.time_string(), o.role, o.is_locked(), o.is_passive(), d.role, d.is_locked(), g.trigger_kickoff, g.pat, g.play_filter])
		if not g.clock.game_over:
			print("PROBLEM: game %d never ended" % n); problems += 1
		if lives < 40:
			print("PROBLEM: only %d live plays" % lives); problems += 1
		if stats.max_t > PlaySim.LIVE_MAX_T + 1.0:
			print("PROBLEM: a live play ran %.1fs" % stats.max_t); problems += 1
		if stats.get("kicks", 0) < 5:
			print("PROBLEM: only %d kick meters" % stats.get("kicks", 0)); problems += 1
		print("  kick meters used: %d" % stats.get("kicks", 0))
		print("  user pass-rush moves: %d (%d won)" % [stats.get("user_moves", 0), stats.get("user_wins", 0)])
		if stats.get("user_moves", 0) < 3:
			print("PROBLEM: the user's pass-rush moves never happened"); problems += 1
		print("game %d: %s %d - %s %d, %d live snaps, %d throws (%d complete), %d sacks, %d INT, %d TD, longest play %.1fs" % [n,
				Session.away_team.abbr, g.away_score(), Session.home_team.abbr, g.home_score(), lives, stats.passes, stats.completions,
				stats.sacks, stats.ints, stats.tds, stats.max_t])
	print("ACTION TEST: %d problems in %.1fs" % [problems, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)
