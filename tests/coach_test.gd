extends SceneTree
## Coach suggestions: prints the COACH tab for a spread of situations and checks the basics
## (3 calls, reasons, sensible 4th-down / clock calls).
##   godot --headless --path . --script res://tests/coach_test.gd

var problems := 0


func _initialize() -> void:
	Session.vs_cpu = true
	Session.action = false
	Session.home_team = Teams.get_team(14)
	Session.away_team = Teams.get_team(19)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_left = true
	Session.player_right = false
	Session.request_new_game()
	var g := Game.new()
	g.reset_game()
	var sel: PlaySelector = g.selector(Controls.P1)
	# [down, dist, yardline, quarter, seconds left, P1 lead, label]
	var cases := [
		[1, 10, 25, 1, 900, 0, "1st & 10 own 25"],
		[3, 1, 48, 2, 600, 0, "3rd & 1 midfield"],
		[3, 9, 30, 2, 600, 0, "3rd & 9"],
		[2, 4, 92, 3, 500, 0, "red zone"],
		[4, 6, 30, 1, 800, 0, "4th & 6 own 30 (punt)"],
		[4, 3, 72, 3, 600, 0, "4th & 3 at their 28 (FG)"],
		[4, 1, 60, 2, 400, 0, "4th & 1 at their 40 (go)"],
		[1, 10, 40, 4, 90, -4, "two-minute, down 4"],
		[1, 10, 40, 4, 40, 7, "up 7, 0:40 (kneel)"],
		[2, 10, 40, 4, 250, 7, "up 7, 4:10"],
	]
	for c in cases:
		_situation(g, c, true)
		sel.set_role(PlaySelector.Role.NONE)
		sel.set_role(PlaySelector.Role.OFFENSE)
		print("OFFENSE  ", c[6])
		_show(sel)
	# Defense, with the offense showing different personnel.
	var off_sel: PlaySelector = g.selector(Controls.P2)
	for c in [[1, 10, 25, 1, 900, 0, "1st & 10"], [3, 8, 40, 2, 600, 0, "3rd & 8"], [3, 1, 60, 2, 600, 0, "3rd & 1"]]:
		for pers in ["11", "12", "21", "22", ""]:
			_situation(g, c, false)
			sel.set_role(PlaySelector.Role.NONE)
			sel.set_role(PlaySelector.Role.DEFENSE)
			off_sel.set_role(PlaySelector.Role.OFFENSE)
			off_sel.off_formation = null
			if pers != "":
				for f in OffensivePlaybook.formations():
					if f.personnel.code() == pers:
						off_sel.off_formation = f
						break
			print("DEFENSE  %s vs %s" % [c[6], pers if pers != "" else "(nothing shown)"])
			_show(sel)
	# Inside a formation: the coach marks his favorite play.
	_situation(g, [3, 9, 30, 2, 600, 0, ""], true)
	sel.set_role(PlaySelector.Role.NONE)
	sel.set_role(PlaySelector.Role.OFFENSE)
	sel.tab = 1
	sel.pick(0)
	var starred := sel.options().filter(func(o): return o.coach != "")
	print("IN FORMATION %s: %s" % [sel.formation_name(), starred.map(func(o): return o.name)])
	if starred.size() != 1:
		_bad("expected one coach pick inside the formation, got %d" % starred.size())
	print("COACH TEST: %d problems" % problems)
	quit()


func _situation(g: Game, c: Array, p1_ball: bool) -> void:
	g.down = c[0]
	g.distance = c[1]
	g.yardline = c[2]
	g.clock.quarter = c[3]
	g.clock.game_seconds = c[4] * GameClock.UNITS_PER_SECOND
	g.player_ball = p1_ball
	g.cpu_ball = not p1_ball
	g.player_score = 10 + maxi(0, c[5])
	g.cpu_score = 10 + maxi(0, -c[5])


func _show(sel: PlaySelector) -> void:
	var opts := sel.options()
	if opts.is_empty():
		_bad("no suggestions")
	for o in opts:
		if o.coach == "":
			_bad("suggestion without a reason: " + o.name)
		print("    %-26s %s" % [o.name, o.coach])


func _bad(msg: String) -> void:
	problems += 1
	print("  PROBLEM: " + msg)
