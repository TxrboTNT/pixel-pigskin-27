extends SceneTree
## Traces one simulated play: every 0.5s, where everyone is and what they're doing.
##   godot --headless --path . --script res://tests/sim_trace.gd -- "Inside Zone" COVER_3 [seed]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var play_name := args[0] if args.size() > 0 else "Inside Zone"
	var call_id := args[1] if args.size() > 1 else "COVER_3"
	Session.vs_cpu = false
	Session.home_team = Teams.get_team(14)
	Session.away_team = Teams.get_team(19)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_left = true
	Session.player_right = false
	var g := Game.new()
	g.reset_game()
	g.player_ball = true
	g.cpu_ball = false
	g.yardline = int(args[3]) if args.size() > 3 else 25
	var op: OffPlay = null
	for p in OffensivePlaybook.all_plays():
		if p.name == play_name:
			op = p
	var dp: DefPlay = null
	for f in DefensivePlaybook.formations():
		for d in f.plays:
			if d.call.id == call_id and dp == null:
				dp = d
	var seed := int(args[2]) if args.size() > 2 and args[2] != "find" else 1
	if op == null:
		op = OffensivePlaybook.all_plays()[0]
	if args.size() > 2 and args[2] == "find":
		# Look for a long gain to study.
		for sd in range(1, 300):
			var v2 := PlayView.new(g)
			v2.setup_scrimmage(Option.of_off_play(op), Option.of_def_play(dp), null, false)
			for a in v2.actors:
				a.pos = a.goal
			var s2 := PlaySim.new(g)
			s2.rng.seed = sd
			s2.setup_scrimmage(v2, op, dp, {})
			s2.run()
			if s2.result.get("how", "") == "td" or s2.result.get("end_y", 0.0) - s2.result.get("catch_y", 99.0) >= 15.0:
				seed = sd
				break
	var view := PlayView.new(g)
	var sim := PlaySim.new(g)
	sim.rng.seed = seed
	print("seed ", seed)
	if play_name == "PUNT" or play_name == "KICKOFF" or play_name == "FG":
		view.setup_kick(play_name, null)
		for a in view.actors:
			a.pos = a.goal
		sim.setup_kick(view, play_name, {how = "deep"})
		print(play_name)
	else:
		view.setup_scrimmage(Option.of_off_play(op), Option.of_def_play(dp), null, false)
		for a in view.actors:
			a.pos = a.goal
		sim.setup_scrimmage(view, op, dp, {})
		print(op.name, " (", op.formation.name, ") vs ", dp.name, " [", dp.call.id, "]")
	for a in sim.agents:
		print("  %2d %-3s %-4s %-22s task=%-11s pos=%s%s" % [a.idx, "OFF" if a.off else "DEF", a.role,
				a.player.name if a.player else "-", a.task, a.pos,
				(" man=" + str(a.man.idx)) if a.man != null else ((" zone=" + str(a.zone)) if a.task == "zone" else "")])
	var next := 0.0
	sim._record()
	while not sim.dead and sim.t < PlaySim.MAX_T:
		sim._step()
		sim._record()
		if sim.t >= next:
			next += 0.5
			var line := "t=%.1f ball=%s %s holder=%s |" % [sim.t, sim.ball_state, sim.ball_pos.snapped(Vector2(0.1, 0.1)),
					str(sim.holder.idx) if sim.holder else "-"]
			for a in sim.agents:
				if not a.off or a == sim.holder:
					line += " %d:%s%s%s" % [a.idx, a.pos.snapped(Vector2(0.1, 0.1)), "E" if a.engaged else "", "s" if a.stun > 0 else ""]
			print(line)
	for e in sim.events:
		var who = e.get("who")
		var extra := ""
		for k in ["dr", "dd", "open", "air", "read", "press"]:
			if e.has(k):
				extra += " %s=%.2f" % [k, e[k]]
		print("  event %.2f %s %s%s" % [e.t, e.type, who.player.name if who != null and who.player != null else "", extra])
	var r := sim.result
	print("RESULT how=", r.get("how"), " end_y=", r.get("end_y"), " t=", sim.t, " tackler=", r.get("tackler").player.name if r.get("tackler") else "-")
	quit(0)
