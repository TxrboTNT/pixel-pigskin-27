extends SceneTree
## console-style pre-snap motion: D-pad picks the man, the left stick runs him in motion, he
## carries a running start into the snap; on defense the D-pad switches defenders.
##   godot --headless --path . --quit-after 50 --script res://tests/presnap_motion_test.gd

var problems := 0


func _bad(m: String) -> void:
	print("PROBLEM: " + m)
	problems += 1


func _initialize() -> void:
	Session.action = true
	Session.vs_cpu = true
	Session.home_team = Teams.get_team(14)
	Session.away_team = Teams.get_team(19)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_return = false
	Session.cpu_return = true
	Session.request_new_game()
	var g := Game.new()
	g.overtime_toss_requested.connect(func() -> void: g.enter())
	g.enter()
	var checked_off := false
	var checked_def := false
	var steps := 0
	while steps < 80000 and not (checked_off and checked_def):
		steps += 1
		if g.clock.quarter_transition:
			g.clock.skip_transition()
		var sm := g.live_sim
		if sm != null and sm.wait_meter and sm.kick_input.is_empty():
			sm.kick_input = {power = 0.8, aim = 0.0, acc = 0.9}
		if g.live_sim == null and g.presnap == null and not g.animating() and not g.lineup:
			g.sim_coach.update(100.0)
		if not g.pending_penalty.is_empty():
			g.decide_penalty(true)
		if g.presnap != null and g.player_ball and not checked_off and g.play_filter == "ALL":
			checked_off = true
			if g.offense_pick < 0:
				_bad("no motion man picked on offense")
			else:
				var first := g.offense_pick
				g.cycle_offense_pick(1)
				if g.offense_pick == first:
					_bad("D-pad didn't switch the motion man")
				g.cycle_offense_pick(-1)
				var a: PlayView.Actor = g.play_view.actors[g.offense_pick]
				var x0: float = a.home.x + a.shift.x
				var dir := -signf(x0) if x0 != 0.0 else 1.0       # toward the ball
				for k in 12:
					g.move_offense_pick(dir, 0.1)
					g.update(100.0)
				var moved: float = (a.home.x + a.shift.x) - x0
				print("motion man %s moved %.1f yd, motion %s, vx %.1f" % [a.role, moved, g.presnap.motion, g.presnap.motion_vx])
				if absf(moved) < 3.0:
					_bad("the motion man didn't move")
				if a.home.y + a.shift.y > -1.0:
					_bad("the motion man is still on the line")
				var idx := g.offense_pick
				g.presnap.snap()
				g.update(100.0)
				var sim := g.live_sim
				if sim == null:
					_bad("no live snap")
				else:
					var ag: SimAgent = sim.agents[idx]
					print("at the snap: vel %s (motion %s)" % [ag.vel, sim.adj.get("motion", "")])
					if ag.vel.x * dir < 1.0 and sim.t < 0.2:
						_bad("no running start from the motion")
		elif g.presnap != null and g.player_ball:
			g.presnap.snap()
		if g.presnap != null and not g.player_ball and g.presnap_pick >= 0 and not checked_def:
			checked_def = true
			var p0 := g.presnap_pick
			g.cycle_presnap_pick(-1)
			var p1 := g.presnap_pick
			g.cycle_presnap_pick(1)
			if p1 == p0 or g.presnap_pick != p0:
				_bad("D-pad defender switching is off (%d %d %d)" % [p0, p1, g.presnap_pick])
		var live := g.live_sim
		if live != null and live.human != null and live.human_off and live.can_throw() and live.t > 1.5:
			live.throw_away()
		g.update(100.0)
	if not checked_off:
		_bad("never got to an offensive pre-snap")
	if not checked_def:
		_bad("never got to a defensive pre-snap")
	print("PRESNAP MOTION TEST: %d problems" % problems)
	quit()
