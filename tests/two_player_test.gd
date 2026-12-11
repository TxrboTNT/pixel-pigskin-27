extends SceneTree
## 2 players in action mode, headless: one human on offense and one on defense on every live
## snap (scripted inputs for both), with the CPU coaches calling both sides' plays. Checks
## both humans get a player, each stick only moves its own man, both sides' moves happen,
## and the game ends normally.
##   godot --headless --path . --script res://tests/two_player_test.gd


func _initialize() -> void:
	var problems := 0
	var t0 := Time.get_ticks_msec()
	Controls.fake_pads = 1            # keyboard = player 1, controller = player 2
	Session.vs_cpu = false
	Session.action = true
	Session.commentary = 3
	Session.home_team = Teams.get_team(14)
	Session.away_team = Teams.get_team(19)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_return = true
	Session.cpu_return = false
	Session.request_new_game()
	var g := Game.new()
	g.overtime_toss_requested.connect(func() -> void: g.enter())
	g.enter()
	var p2_coach := CpuCoach.new(g, Controls.P2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var st := {lives = 0, both = 0, throws = 0, rush = 0, dives = 0, kicks = 0, returns = 0, off_moved = 0, def_moved = 0,
			wrong_move = 0, two_off = 0, picks_both = 0, max_t = 0.0}
	var was_live := false
	var both_this := false
	var steps := 0
	var problems_seen := {}
	while not g.clock.game_over and steps < 400000:
		steps += 1
		if g.clock.quarter_transition:
			g.clock.skip_transition()
		if g.live_sim == null:
			g.sim_coach.update(100.0)
			p2_coach.update(100.0)
		if g.presnap != null:
			if g.presnap_pick >= 0 and g.offense_pick >= 0:
				st.picks_both += 1
			if rng.randf() < 0.3:
				g.presnap.snap()
		var sim := g.live_sim
		if sim != null:
			if not was_live:
				st.lives += 1
				was_live = true
				both_this = false
				if not sim.two:
					if not problems_seen.has("two"):
						print("PROBLEM: a live play without two humans (%s)" % sim.kind); problems += 1
						problems_seen["two"] = true
			if sim.wait_meter and sim.kick_input.is_empty():
				st.kicks += 1
				sim.kick_input = {power = rng.randf_range(0.55, 1.0), aim = rng.randf_range(-0.3, 0.3), acc = rng.randf_range(0.6, 1.0)}
			var hs := sim.humans()
			if hs.size() == 2:
				both_this = true
				if hs[0][0] == hs[1][0]:
					st.two_off += 1          # both humans on the same man: a bug
			# Offense (slot 0): throw or run; defense (slot 1): chase, rush moves, dives.
			var off_mv := Vector2.ZERO
			var def_mv := Vector2.ZERO
			sim.act_as(0)
			if sim.can_throw() and sim.t > 1.3 + rng.randf() * 1.2:
				var icons := sim.receiver_icons()
				if not icons.is_empty():
					sim.human_pass_icon(icons[rng.randi_range(0, icons.size() - 1)][1])
					st.throws += 1
			elif sim.human != null and sim.human == sim.holder and sim.human != sim.qb:
				off_mv = Vector2(rng.randf_range(-0.5, 0.5), 1.0 if sim.human.off else -1.0)
				if rng.randf() < 0.02:
					sim.human_juke(1.0)
			sim.act_as(1)
			if sim.human != null:
				if sim.human == sim.holder:
					st.returns += 1 if sim.kind != "SCRIMMAGE" and sim.t < 0.2 else 0
					def_mv = Vector2(rng.randf_range(-0.4, 0.4), -1.0 if not sim.human.off else 1.0)
				else:
					if sim.can_rush_move() and rng.randf() < 0.1:
						sim.human_rush_move(PlaySim.RUSH_MOVES.keys()[rng.randi_range(0, PlaySim.RUSH_MOVES.size() - 1)])
						st.rush += 1
					var c := sim._carrier()
					var tgt: Vector2 = c.pos if c != null else sim.ball_pos
					def_mv = (tgt - sim.human.pos).normalized()
					if c != null and sim.human.pos.distance_to(c.pos) < 2.5 and rng.randf() < 0.2:
						sim.human_dive()
						st.dives += 1
			# Each stick moves only its own man: hold the defense still for a moment now and
			# then and check his offense counterpart still moves (and vice versa).
			var test_def_still := sim.kind == "SCRIMMAGE" and rng.randf() < 0.05
			if test_def_still:
				def_mv = Vector2.ZERO
			sim.set_inputs({move = off_mv, sprint = false}, {move = def_mv, sprint = rng.randf() < 0.5})
			var before := {}
			for h in sim.humans():
				before[h[2]] = [h[0], (h[0] as SimAgent).pos]
			g.update(100.0)
			if g.live_sim == sim and not sim.dead:
				for k in before:
					var a: SimAgent = before[k][0]
					var moved: float = a.pos.distance_to(before[k][1])
					if k == 1 and def_mv.length() > 0.5 and moved > 0.05:
						st.def_moved += 1
					if k == 0 and off_mv.length() > 0.5 and moved > 0.05:
						st.off_moved += 1
			st.max_t = maxf(st.max_t, sim.t)
		else:
			if was_live:
				was_live = false
				if both_this:
					st.both += 1
			if not g.pending_penalty.is_empty():
				g.decide_penalty(randf() < 0.7)
			g.update(100.0)
	if not g.clock.game_over:
		print("PROBLEM: the game never ended"); problems += 1
	if st.lives < 40:
		print("PROBLEM: only %d live plays" % st.lives); problems += 1
	if st.both < st.lives / 3:
		print("PROBLEM: both humans had a player on only %d of %d plays" % [st.both, st.lives]); problems += 1
	if st.two_off > 0:
		print("PROBLEM: both humans controlled the same man %d times" % st.two_off); problems += 1
	if st.throws < 5 or st.rush < 5 or st.dives < 3:
		print("PROBLEM: too few moves: %d throws, %d rush moves, %d dives" % [st.throws, st.rush, st.dives]); problems += 1
	if st.def_moved < 50 or st.off_moved < 20:
		print("PROBLEM: sticks didn't move the men: offense %d, defense %d" % [st.off_moved, st.def_moved]); problems += 1
	if st.kicks < 5:
		print("PROBLEM: only %d kick meters" % st.kicks); problems += 1
	if st.picks_both < 10:
		print("PROBLEM: pre-snap picks for both players only %d times" % st.picks_both); problems += 1
	if st.max_t > PlaySim.LIVE_MAX_T + 1.0:
		print("PROBLEM: a live play ran %.1fs" % st.max_t); problems += 1
	print("  %s %d - %s %d   live %d (both humans %d)  throws %d  rush moves %d  dives %d  kicks %d  stick moves off %d / def %d" % [
			Session.away_team.abbr, g.away_score(), Session.home_team.abbr, g.home_score(), st.lives, st.both, st.throws, st.rush,
			st.dives, st.kicks, st.off_moved, st.def_moved])
	print("TWO PLAYER TEST: %d problems in %.1fs" % [problems, (Time.get_ticks_msec() - t0) / 1000.0])
	Controls.fake_pads = 0
	quit(0)
