extends SceneTree
## Live (action mode) kick returns: the user's returner with no stick input, then held
## straight upfield, vs the AI coverage. Return TD rates should stay rare.
##   godot --headless --path . --quit-after 50 --script res://tests/live_kick_lab.gd -- 200


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var n := int(args[0]) if args.size() > 0 else 200
	Session.vs_cpu = false
	Session.home_team = Teams.get_team(1)
	Session.away_team = Teams.get_team(2)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_left = true
	Session.player_right = false
	var g := Game.new()
	g.reset_game()
	for kind in ["KICKOFF", "PUNT"]:
		for mode in ["idle", "upfield"]:
			var st := {ret = 0, td = 0, yds = 0.0}
			for i in n:
				g.player_ball = false
				g.cpu_ball = true
				g.yardline = 35 if kind == "KICKOFF" else 30
				g.down = 4
				g.distance = 8
				g.safety_kickoff = false
				g.trigger_kickoff = kind == "KICKOFF"
				var v := PlayView.new(g)
				v.setup_kick(kind, null)
				for a in v.actors:
					a.pos = a.goal
				var sim := PlaySim.new(g)
				sim.setup_kick(v, kind, {how = "deep"} if kind == "KICKOFF" else {})
				sim.live = true
				sim.human_off = false
				var guard := 0
				while not sim.dead and guard < 4000:
					guard += 1
					# The receiving team runs toward its own goal = -y in the kicking team's frame.
					sim.inp = {move = Vector2(0, -1) if mode == "upfield" else Vector2.ZERO, sprint = mode == "upfield"}
					sim.live_advance(1.0 / 30.0)
				if sim.result.get("how", "") in ["touchback", "short_kick", "fair_catch", "downed"]:
					continue
				st.ret += 1
				if sim.result.get("td", false) or sim.result.get("how", "") == "td":
					st.td += 1
			print("%s %-8s returns %d  TD %d (%.1f%%)" % [kind, mode, st.ret, st.td, 100.0 * st.td / maxf(1, st.ret)])
	quit()
