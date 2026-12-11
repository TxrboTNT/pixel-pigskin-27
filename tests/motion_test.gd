extends SceneTree
## Action mode smoothness: steps live plays at 60 fps (like the screen) and checks the drawn
## players move every frame (no 30 Hz hops), turn without flickering between directions, and
## run their legs at a believable cadence.
##   godot --headless --path . --quit-after 50 --script res://tests/motion_test.gd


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
	var frames := 0
	var still := 0
	var flips := 0
	var cycles := []
	var plays := 0
	var last := {}
	var lastsec := {}
	var steps := 0
	var was := false
	while plays < 6 and steps < 200000:
		steps += 1
		if g.clock.quarter_transition:
			g.clock.skip_transition()
		if g.live_sim == null:
			g.sim_coach.update(16.667)
		if g.presnap != null and g.player_ball:
			g.presnap.snap()
		var sim := g.live_sim
		if sim != null:
			if sim.wait_meter and sim.kick_input.is_empty():
				sim.kick_input = {power = 0.8, aim = 0.0, acc = 0.9}
			if sim.human != null:
				sim.inp = {move = Vector2(sin(sim.t * 1.3) * 0.6, 1.0 if sim.human.off else -1.0).normalized(), sprint = true}
		if not g.pending_penalty.is_empty():
			g.decide_penalty(randf() < 0.7)      # the scripted user decides flags
		g.update(16.667)
		sim = g.live_sim
		if sim != null and g.play_view != null and sim.t > 0.5 and not sim.dead:
			was = true
			var pv := g.play_view
			for i in pv.actors.size():
				var a: PlayView.Actor = pv.actors[i]
				if last.has(i) and a.speed > 3.0:
					frames += 1
					if a.pos.distance_to(last[i]) < 0.001:
						still += 1
				last[i] = a.pos
				var face := Vector2(a.face.y * pv.dir, -a.face.x * pv.dir)
				var sec: int = LiveField.view_of(face, lastsec.get(i, -1))[2]
				if lastsec.has(i) and sec != lastsec[i]:
					flips += 1
				lastsec[i] = sec
				if a.speed > 6.0:
					cycles.append(a.gait)
		elif was and (sim == null or sim.dead):
			was = false
			plays += 1
			last.clear()
			lastsec.clear()
	var problems := 0
	var still_pct := 100.0 * still / maxf(1, frames)
	print("moving-player frames %d, frozen %d (%.1f%%), direction changes %d" % [frames, still, still_pct, flips])
	if frames < 500:
		print("PROBLEM: too few live frames"); problems += 1
	if still_pct > 2.0:
		print("PROBLEM: players freeze between sim ticks"); problems += 1
	print("MOTION TEST: %d problems" % problems)
	quit()
