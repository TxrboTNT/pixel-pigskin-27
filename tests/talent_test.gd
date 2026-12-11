extends SceneTree
## Checks that ratings matter: plays full games between teams of different strength with
## the same (random) play calling on both sides, and prints win rates and stat lines.
##   godot --headless --path . --script res://tests/talent_test.gd -- 20

var _wait := [-1.0, -1.0]
var _formation := [null, null]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var games := int(args[0]) if args.size() > 0 else 10
	var t0 := Time.get_ticks_msec()
	Session.vs_cpu = false
	Session.action = false        # both sides are scripted coaches, no live snaps
	# Team strength table.
	var rows := []
	for i in range(1, Teams.COUNT + 1):
		var t := Teams.get_team(i)
		var tr := Roster.load_team(t.name, false).team_ratings()
		rows.append([t.name, tr.ovr, tr.off, tr.def, i])
	rows.sort_custom(func(a, b) -> bool: return a[1] > b[1])
	print("Best:  ", rows.slice(0, 4).map(func(r): return "%s %d (%d/%d)" % [r[0], r[1], r[2], r[3]]))
	print("Worst: ", rows.slice(28, 32).map(func(r): return "%s %d (%d/%d)" % [r[0], r[1], r[2], r[3]]))
	var b := Talent.baseline()
	print("League avg: OL run %.1f pass %.1f | front %.1f rush %.1f | cov %.1f | QB acc %.1f/%.1f/%.1f" % [
		b.ol_run, b.ol_pass, b.front, b.rush, b.cov, b.qb_acc0, b.qb_acc1, b.qb_acc2])
	for idx in [0, 16, 31]:
		var ro := Roster.load_team(rows[idx][0], false)
		var m := Talent.metrics(Talent.offense_unit(ro, Personnel.of("P11")), Talent.defense_unit(ro, DefPackage.of("NICKEL")))
		var parts := []
		for k in ["ol_run", "ol_pass", "front", "rush", "tackle", "range", "cov", "hawk", "qb_acc0", "qb_acc1", "qb_acc2", "qb_dec", "recv0", "recv1", "recv2", "yac", "rb_in", "rb_out"]:
			parts.append("%s %+.1f" % [k, m[k] - b[k]])
		print(rows[idx][0], ": ", ", ".join(parts))
	var best: int = rows[0][4]
	var worst: int = rows[31][4]
	var mid: int = rows[16][4]
	_series("mirror (same team)", mid, mid, games)
	_series("best vs worst", best, worst, games)
	_series("best vs median", best, mid, games)
	_series("median vs worst", mid, worst, games)
	print("OK in %.1fs" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit(0)


func _series(label: String, a: int, b: int, games: int) -> void:
	var wins := 0
	var ties := 0
	var pf := 0
	var pa := 0
	var tot := {}
	for n in games:
		# Alternate home/away and who receives.
		var a_home := n % 2 == 0
		Session.home_team = Teams.get_team(a if a_home else b)
		Session.away_team = Teams.get_team(b if a_home else a)
		Session.player_team = Session.home_team
		Session.cpu_team = Session.away_team
		Session.player_left = true
		Session.player_right = false
		Session.player_return = randf() < 0.5
		Session.cpu_return = not Session.player_return
		Session.request_new_game()
		var g := Game.new()
		g.overtime_toss_requested.connect(func() -> void:
			Session.player_return = randf() < 0.5
			Session.cpu_return = not Session.player_return
			g.enter())
		g.enter()
		var frames := 0
		while not g.clock.game_over and frames < 60 * 60 * 60 * 4:
			_drive(g, 0)
			_drive(g, 1)
			if g.presnap != null and g.presnap.ms_total > 2000.0:
				g.presnap.snap()      # the scripted offense snaps it
			if not g.pending_penalty.is_empty():
				g.decide_penalty(randf() < 0.7)      # the scripted user decides flags
			g.update(16.6667)
			frames += 1
		var sa: int = g.player_score if a_home else g.cpu_score
		var sb: int = g.cpu_score if a_home else g.player_score
		pf += sa
		pa += sb
		if sa > sb: wins += 1
		elif sa == sb: ties += 1
		var ra: Roster = g.player_roster if a_home else g.cpu_roster
		for pl in ra.all_players:
			_acc(tot, "cmp", pl.completions); _acc(tot, "att", pl.attempts); _acc(tot, "pyd", pl.pass_yds)
			_acc(tot, "int", pl.ints_thrown); _acc(tot, "sk", pl.sacks_taken)
			_acc(tot, "car", pl.rush_att); _acc(tot, "ryd", pl.rush_yds); _acc(tot, "fg", pl.fg_made); _acc(tot, "fga", pl.fg_att)
	var gm := float(games)
	print("%-20s %s vs %s: W-L-T %d-%d-%d  score %.1f-%.1f | A: comp %.0f%%  %.0f pass yds  %.1f INT  %.1f sacks  %.1f ypc  FG %d/%d" % [
		label, Teams.get_team(a).abbr, Teams.get_team(b).abbr, wins, games - wins - ties, ties, pf / gm, pa / gm,
		100.0 * tot.get("cmp", 0) / maxi(1, tot.get("att", 0)), tot.get("pyd", 0) / gm, tot.get("int", 0) / gm,
		tot.get("sk", 0) / gm, float(tot.get("ryd", 0)) / maxi(1, tot.get("car", 0)), tot.get("fg", 0), tot.get("fga", 0)])


static func _acc(d: Dictionary, k: String, v) -> void:
	d[k] = d.get(k, 0) + v


## Same random-but-sensible play caller for both sides (so only talent differs).
func _drive(g: Game, side: int) -> void:
	var s: PlaySelector = g.selector(side)
	if s.is_passive() or s.is_locked():
		return
	if _wait[side] < 0:
		_wait[side] = randf_range(300, 2500)
	_wait[side] -= 16.6667
	if _wait[side] > 0:
		return
	_wait[side] = -1
	match s.role:
		PlaySelector.Role.OFFENSE:
			if g.play_filter != "TWO POINT" and g.down == 4:
				var code := -1
				if 100 - g.yardline + 17 <= 52: code = Option.FIELD_GOAL
				elif not (g.distance <= 1 and g.yardline > 50): code = Option.PUNT
				if code > 0:
					s.ai_lock(Option.of(Option.Kind.SPECIAL, "PUNT" if code == Option.PUNT else "FIELD GOAL", "KICK", "", code))
					return
			var forms := OffensivePlaybook.formations()
			var f: OffFormation = forms.pick_random()
			s.ai_show_formation(f)
			var ps := f.plays.filter(func(p): return p.concept != "HailMary")
			if ps.is_empty():
				ps = f.plays
			s.ai_lock(Option.of_off_play(ps.pick_random()))
		PlaySelector.Role.DEFENSE:
			var unit := g.shown_offense_unit()
			if unit == "" and g.clock.play_clock > 6 * GameClock.UNITS_PER_SECOND:
				_wait[side] = 100
				return
			var all := []
			for fm in DefensivePlaybook.formations():
				for d in fm.plays:
					var st: bool = d.call.is_special_teams()
					if unit == "PUNT UNIT":
						if d.call.id == "PUNT_RETURN": all.append(d)
					elif unit == "FIELD GOAL UNIT":
						if d.call.id == "FG_BLOCK": all.append(d)
					elif not st:
						all.append(d)
			s.ai_lock(Option.of_def_play(all.pick_random()))
		_:
			var o := s.options()
			s.ai_lock(o[0] if randf() < 0.85 else o.pick_random())
