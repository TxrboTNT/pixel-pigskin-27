extends SceneTree
## Special-teams lab: kickoffs (2025 dynamic kickoff rules) and punts through the real
## alignment + simulation + result code, with outcome stats.
##   godot --headless --path . --quit-after 50 --script res://tests/kick_lab.gd -- 300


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
	var ko := {tb = 0, short = 0, ret = 0, ret_yds = 0, start = 0, td = 0, fum = 0, long = 0, errors = 0, dur = 0.0}
	for i in n:
		g.player_ball = true
		g.cpu_ball = false
		g.yardline = 35
		g.safety_kickoff = false
		g.trigger_kickoff = true
		var v := PlayView.new(g)
		v.setup_kick("KICKOFF", null)
		for a in v.actors:
			a.pos = a.goal
		var sim := PlaySim.new(g)
		sim.setup_kick(v, "KICKOFF", {how = "deep"})
		sim.run()
		ko.dur += sim.t
		var kicker: Player = g.offense_roster().k
		var rec: Dictionary = g.results.kickoff(sim, kicker, 35)
		match sim.result.how:
			"touchback": ko.tb += 1
			"short_kick": ko.short += 1
			_:
				ko.ret += 1
				if rec.get("td", false): ko.td += 1
		if sim.result.get("events", []).any(func(e): return e.type == "fumble"): ko.fum += 1
		# Where the receiving team starts (they have the ball now).
		ko.start += g.yardline if not rec.get("td", false) else 100
		if g.yardline < 0 or g.yardline > 100: ko.errors += 1
	print("KICKOFFS %d: touchback %.0f%%  short (ball at 40) %.0f%%  returned %.0f%%  TD %d  fumbles %d  avg start %.1f  avg play %.1fs" % [n,
			100.0 * ko.tb / n, 100.0 * ko.short / n, 100.0 * ko.ret / n, ko.td, ko.fum, float(ko.start) / n, ko.dur / n])
	var pu := {fair = 0, ret = 0, ret_yds = 0, tb = 0, down = 0, block = 0, muff = 0, td = 0, gross = 0, net = 0, dur = 0.0}
	for i in n:
		g.player_ball = true
		g.cpu_ball = false
		g.yardline = 30
		g.down = 4
		g.distance = 8
		g.trigger_kickoff = false
		g.play_filter = "ALL"
		var v2 := PlayView.new(g)
		v2.setup_kick("PUNT", null)
		for a in v2.actors:
			a.pos = a.goal
		var sim2 := PlaySim.new(g)
		sim2.setup_kick(v2, "PUNT", {})
		sim2.run()
		pu.dur += sim2.t
		var start := 30
		var p: Player = g.offense_roster().p
		var rec2: Dictionary = g.results.punt(sim2, p)
		var how: String = sim2.result.how
		var evs: Array = sim2.result.get("events", [])
		if evs.any(func(e): return e.type == "blocked"):
			pu.block += 1
		elif how == "fair_catch": pu.fair += 1
		elif how == "touchback": pu.tb += 1
		elif how == "downed": pu.down += 1
		elif evs.any(func(e): return e.type == "muff"): pu.muff += 1
		elif how == "tackle" or how == "out" or how == "td":
			pu.ret += 1
			if rec2.get("td", false): pu.td += 1
		pu.gross += int(round(sim2.result.get("kick_land_y", 0.0)))
		# Net: where the receiving team starts, measured from the line of scrimmage.
		var recv_start: int = g.yardline if not g.player_ball else 100 - g.yardline
		pu.net += (100 - recv_start) - start if not rec2.get("td", false) else 0
	print("PUNTS %d: gross %.1f  net %.1f  fair catch %.0f%%  returned %.0f%%  downed %d  touchback %d  muffed %d  blocked %d  TD %d  avg play %.1fs" % [n,
			float(pu.gross) / n, float(pu.net) / n, 100.0 * pu.fair / n, 100.0 * pu.ret / n, pu.down, pu.tb, pu.muff, pu.block, pu.td, pu.dur / n])
	quit(0)
