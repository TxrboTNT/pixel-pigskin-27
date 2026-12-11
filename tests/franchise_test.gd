extends SceneTree
## Franchise mode, headless: several full seasons with checks (schedule, standings, rosters,
## cap, stats, awards, draft-pick trades, supersim, Hall of Fame, save/load).
##   godot --headless --path . --quit-after 50 --script res://tests/franchise_test.gd -- 3


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var seasons := int(args[0]) if args.size() > 0 else 2
	var t0 := Time.get_ticks_msec()
	Franchise.save_path = "user://franchise/test_franchise.json"
	var f := Franchise.create(14)
	Franchise.in_use = true
	var problems := 0
	for s in seasons:
		# Schedule checks: 18 weeks, 17 games, one bye in weeks 5-14.
		var games := {}
		for wi in f.schedule.size():
			var seen := {}
			for gm in f.schedule[wi]:
				for t in [int(gm.home), int(gm.away)]:
					games[t] = games.get(t, 0) + 1
					if seen.has(t):
						print("PROBLEM: team %d plays twice in a week" % t); problems += 1
					seen[t] = true
		if f.schedule.size() != 18:
			print("PROBLEM: %d weeks" % f.schedule.size()); problems += 1
		for i in range(1, 33):
			if games.get(i, 0) != 17:
				print("PROBLEM: team %d has %d games" % [i, games.get(i, 0)]); problems += 1
			var bw := f.bye_week(i)
			if bw < 5 or bw > 14:
				print("PROBLEM: team %d bye week %d" % [i, bw]); problems += 1
		var sched_line := []
		for wi in f.schedule.size():
			var gm: Dictionary = {}
			for g2 in f.schedule[wi]:
				if int(g2.home) == f.user_team or int(g2.away) == f.user_team:
					gm = g2
			if gm.is_empty():
				sched_line.append("BYE")
			else:
				var home := int(gm.home) == f.user_team
				sched_line.append(("vs " if home else "@") + Teams.get_team(int(gm.away) if home else int(gm.home)).abbr)
		print("%d %s schedule: %s" % [f.year, Teams.get_team(f.user_team).abbr, " ".join(sched_line)])
		if s == 0:
			# Trade a future 2nd for a player, and check the pick moved.
			var partner := 1
			var my2 := f.picks_of(f.user_team).filter(func(p): return int(p.r) == 2)
			var cheap := f.players_of(partner).filter(func(d): return int(d.ovr) < 70)
			var r := f.evaluate_trade(partner, [my2[0]], [cheap[0]])
			print("pick trade: give %s (value %.1f) for %s (value %.1f): %s" % [f.pick_label(my2[0]), f.pick_value(my2[0]), cheap[0].n, Franchise.trade_value(cheap[0]), r.msg])
			if r.ok:
				f.execute_trade(partner, [my2[0]], [cheap[0]])
				if int(my2[0].own) != partner:
					print("PROBLEM: pick didn't move"); problems += 1
		var max_out := 0
		while f.phase == "REGULAR":
			f.sim_week(false)
			# Injured players are off game rosters (unless the group would be empty).
			for i in [1, 9, f.user_team]:
				var ro := f.roster(Teams.get_team(i).name)
				for g in Roster.GROUPS:
					for pl in ro.group(g):
						if pl.inj_weeks > 0 and ro.group(g).size() > 1:
							print("PROBLEM: injured %s on the %s depth chart" % [pl.name, g]); problems += 1
			var out := 0
			for i in range(1, 33):
				out += f.players_of(i).filter(func(d): return Injuries.is_out(d)).size()
			max_out = maxi(max_out, out)
		# Injuries this season.
		var n_inj := 0
		var n_season := 0
		var missed := 0
		var sample := ""
		for i in range(1, 33):
			for d in f.players_of(i):
				for e in d.get("ih", []):
					if int(e.y) == f.year:
						n_inj += 1
						missed += int(e.get("miss", 0))
						if int(e.out) < 0:
							n_season += 1
						if sample == "" and int(e.get("miss", 0)) > 0:
							sample = "%s (%s) %s %s, expected %d, missed %d" % [d.n, d.m, e.w, e.t, int(e.out), int(e.miss)]
		print("   injuries: %d (%.1f per team-game), %d season-ending, %d games missed, most out at once %d; e.g. %s" % [n_inj, n_inj / 544.0, n_season, missed, max_out, sample])
		if n_inj < 200 or n_inj > 900:
			print("PROBLEM: %d injuries in a season" % n_inj); problems += 1
		var st := f.standings()
		var w := 0
		var l := 0
		for i in range(1, 33):
			w += int(st[i].w)
			l += int(st[i].l)
		if w != l:
			print("PROBLEM: wins %d != losses %d" % [w, l]); problems += 1
		# Stats sanity: league leaders.
		var lead := {}
		var tot := {}
		for e in f.league_players():
			var ss: Dictionary = e[0].get("s", {})
			LeagueStats.add(tot, ss)
			for k in ["py", "ry", "rcy", "sk", "di", "tk"]:
				if LeagueStats.g(ss, k) > LeagueStats.g(lead.get(k, [{}, {}])[1], k):
					lead[k] = [e[0], ss]
		var g2 := 272.0
		print("   per team-game: pass %.0f yds (%.1f%% cmp), rush %.0f yds, sacks %.1f, INT %.1f" % [tot.py / g2 / 2, 100.0 * tot.cmp / tot.att, tot.ry / g2 / 2, tot.sk / g2 / 2, tot.di / g2 / 2])
		for k in lead:
			print("   leader %s: %s %s %s" % [k, lead[k][0].n, lead[k][0].m, LeagueStats.line(lead[k][0], lead[k][1])])
		var aw: Dictionary = f.awards.get(str(f.year), {})
		for k in LeagueStats.AWARDS:
			if aw.has(k):
				print("   %s: %s (%s %s) %s" % [k, aw[k].n, aw[k].m, aw[k].t, aw[k].line])
			else:
				print("PROBLEM: no ", k); problems += 1
		if aw.get("All-League", []).size() != 24:
			print("PROBLEM: All-League team has %d" % aw.get("All-League", []).size()); problems += 1
		var afc := f.seeds("AC").map(func(i): return Teams.get_team(i).abbr + " " + f.record_str(i))
		print("   AC seeds: %s" % [afc])
		while f.phase == "PLAYOFFS":
			f.sim_week(false)
		aw = f.awards.get(str(f.year), {})
		var pbr: Dictionary = aw.get("ProBowl", {})
		if pbr.get("AC", []).size() != 41 or pbr.get("NC", []).size() != 41:
			print("PROBLEM: All-Star Game rosters %d / %d" % [pbr.get("AC", []).size(), pbr.get("NC", []).size()]); problems += 1
		var pg: Dictionary = aw.get("ProBowlGame", {})
		if pg.is_empty():
			print("PROBLEM: no All-Star Game game"); problems += 1
		else:
			print("   All-Star Game: AC %d, NC %d, MVP %s (%s, %s)" % [pg.afc, pg.nfc, pg.get("mvp", {}).get("n", "?"), pg.get("mvp", {}).get("m", ""), pg.get("mvp", {}).get("t", "")])
		print("   champion: %s   SB MVP: %s   your team: %s" % [Teams.get_team(int(f.history[0].champion)).name, aw.get("SBMVP", {}).get("n", "?"), f.history[0].user])
		if not aw.has("SBMVP"):
			print("PROBLEM: no SB MVP"); problems += 1
		if s % 2 == 0:
			# Offseason by hand.
			for d in f.expiring(f.user_team).slice(0, 3):
				f.resign(d, 2)
			f.advance_from_resign()
			for d in f.free_agents.slice(0, 2):
				f.sign_free_agent(d, 2)
			f.advance_from_free_agency()
			f.sim_draft_to_user()
			print("   your first pick: #%d overall" % (f.draft_pick + 1))
			f.auto_pick_user()
			f.advance_from_draft()
			f.advance_to_season()
		else:
			print("   ", f.supersim("next_season"))
		# Everyone's healthy in the new season; draftees have a history.
		var hurt_now := 0
		var no_tx := 0
		for i in range(1, 33):
			for d in f.players_of(i):
				if Injuries.is_out(d):
					hurt_now += 1
				if d.get("tx", []).is_empty():
					no_tx += 1
		if hurt_now > 0 or no_tx > 0:
			print("PROBLEM: %d injured / %d without a history at the start of %d" % [hurt_now, no_tx, f.year]); problems += 1
		var rook := f.players_of(f.user_team).filter(func(d): return int(d.yp) == 0)
		if not rook.is_empty():
			print("   rookie history: %s: %s" % [rook[0].n, rook[0].tx.map(func(t): return "%d %s: %s" % [int(t.y), t.w, t.e])])
		# Roster / cap / duplicate / picks checks.
		var names := {}
		for i in range(1, 33):
			var list: Array = f.players_of(i)
			if list.size() < 40 or list.size() > Franchise.ROSTER_MAX:
				print("PROBLEM: %s has %d players" % [Teams.get_team(i).abbr, list.size()]); problems += 1
			for d in list:
				var key: String = d.n + "/" + str(d.no) + "/" + d.m
				if names.has(key):
					print("PROBLEM: duplicate player %s on %s and %s (ages %s / %d, same object %s)" % [key, names[key][0], Teams.get_team(i).abbr, names[key][1].age, int(d.age), is_same(names[key][1], d)]); problems += 1
				names[key] = [Teams.get_team(i).abbr, d]
			if f.payroll(i) > Franchise.CAP + 0.1:
				print("PROBLEM: %s over the cap: %.1f" % [Teams.get_team(i).abbr, f.payroll(i)]); problems += 1
		if f.picks.size() != 2 * 7 * 32:
			print("PROBLEM: %d picks" % f.picks.size()); problems += 1
		var r := f.ratings(f.user_team)
		print("   new season %d: OVR %d, payroll $%.1fM, roster %d, HOF %d (waiting %d)" % [f.year, r.ovr, f.payroll(f.user_team),
				f.players_of(f.user_team).size(), f.hall_of_fame().size(), f.hof_waiting().size()])
	for h in f.hall_of_fame():
		print("HOF class of %d: %s (%s, %s) %.0f pts" % [h.ind, h.n, h.m, h.t, h.hof])
	for h in f.hof_waiting().slice(0, 5):
		print("waiting: %s (%s) retired %d, %.0f pts: %s" % [h.n, h.m, h.ret, h.hof, LeagueStats.hof_label(h.hof)])
	f.save()
	var g3 := Franchise.load_save()
	if g3 == null or g3.year != f.year or g3.players_of(5).size() != f.players_of(5).size() or g3.picks.size() != f.picks.size():
		print("PROBLEM: save/load mismatch"); problems += 1
	print("save size: %d KB" % (FileAccess.get_file_as_bytes(Franchise.save_path).size() / 1024))
	print("FRANCHISE TEST: %d problems in %.1fs" % [problems, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)
