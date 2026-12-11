extends SceneTree
## The broadcast booth, headless: a CPU-vs-CPU game with the booth listening (captions only),
## printing everything it says, with checks for empty names and leftover format codes.
##   godot --headless --path . --quit-after 50 --script res://tests/commentary_test.gd -- [games]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 1
	var problems := 0
	Session.commentary = 2
	for n in games:
		Session.vs_cpu = true
		Session.home_team = Teams.get_team(14)
		Session.away_team = Teams.get_team(5 + n)
		Session.player_team = Session.home_team
		Session.cpu_team = Session.away_team
		Session.player_return = true
		Session.cpu_return = false
		Session.network = ["CBS", "NBC", "ESPN"][n % 3]
		Session.request_new_game()
		var g := Game.new()
		g.overtime_toss_requested.connect(func() -> void: g.enter())
		g.enter()
		var b := Commentary.new(g)
		b.ignore_sim = true
		g.start_supersim("game")
		var steps := 0
		while not g.clock.game_over and steps < 200000:
			if g.clock.quarter_transition:
				g.clock.skip_transition()
			if g.presnap != null and g.presnap.ms_total > 2000.0:
				g.presnap.snap()      # the scripted offense snaps it
			if not g.pending_penalty.is_empty():
				g.decide_penalty(randf() < 0.7)      # the scripted user decides flags
			g.update(100.0)
			b.update(100.0)
			if g.supersim == "" and not g.clock.game_over:
				g.start_supersim("game")
			steps += 1
		b.update(100.0)
		var pbp := 0
		for l in b.said:
			var t: String = l[1]
			if l[0] == 0:
				pbp += 1
			if t.contains("%") or t.contains("  ") or t.begins_with(" ") or t.contains(" ...") or t.contains("( ") or t.contains(" .") or t.contains("<null>"):
				print("PROBLEM: ", t); problems += 1
		print("game %d: %s %d - %s %d, %d lines (%d play-by-play)" % [n, Session.away_team.abbr, g.away_score(), Session.home_team.abbr, g.home_score(), b.said.size(), pbp])
		if n == 0:
			for l in b.said.slice(0, 70):
				print(("  PBP: " if l[0] == 0 else "  ANL: ") + l[1])
			print("  ...")
			for l in b.said.slice(b.said.size() - 12):
				print(("  PBP: " if l[0] == 0 else "  ANL: ") + l[1])
	print("COMMENTARY TEST: %d problems" % problems)
	quit(0)
