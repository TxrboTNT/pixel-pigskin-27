extends SceneTree
## Play-simulation lab: runs many single snaps (random offensive play vs random defensive
## call, from the 25) and prints football stats to tune the simulation against.
##   godot --headless --path . --script res://tests/sim_lab.gd -- 400 [home] [away]

var g: Game
var _wide := {}
var _sackc := {}
var _go := [0, 0, 0, 0]
var _conv := [0, 0, 0]       # 3rd & 8: conversions, throws, throws past the sticks     # targets, catches, yards, TDs on go / seam / post routes
var _deepc := {}
var _depth := {short = [0, 0], mid = [0, 0], deep = [0, 0]}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var n := int(args[0]) if args.size() > 0 else 300
	var home := int(args[1]) if args.size() > 1 else 14
	var away := int(args[2]) if args.size() > 2 else 19
	var third := args.size() > 3 and args[3] == "3rd"
	Session.vs_cpu = false
	Session.home_team = Teams.get_team(home)
	Session.away_team = Teams.get_team(away)
	Session.player_team = Session.home_team
	Session.cpu_team = Session.away_team
	Session.player_left = true
	Session.player_right = false
	Session.request_new_game()
	g = Game.new()
	g.reset_game()
	g.player_ball = true
	g.cpu_ball = false
	var off_plays := OffensivePlaybook.all_plays().filter(func(p): return p.concept != "HailMary")
	var def_plays := []
	for f in DefensivePlaybook.formations():
		for d in f.plays:
			if not d.call.is_special_teams():
				def_plays.append(d)
	var s := {runs = 0, run_yds = 0, run_neg = 0, run_10 = 0, run_td = 0, run_long = 0,
			passes = 0, att = 0, comp = 0, pass_yds = 0, sacks = 0, ints = 0, scr = 0, away = 0, drops = 0, pbu = 0,
			t_throw = 0.0, throws = 0, air = 0.0, yac = 0, fumbles = 0, broken = 0, dur = 0.0, sep = 0.0,
			read1 = 0, read2 = 0, read3 = 0, long_pass = 0, errors = 0, ms = 0, dd = 0.0, wide = 0, tight = 0}
	var by_call := {}
	var t0 := Time.get_ticks_msec()
	for i in n:
		var op: OffPlay = off_plays.pick_random()
		var dp: DefPlay = def_plays.pick_random()
		g.yardline = 25
		g.down = 3 if third else 1
		g.distance = 8 if third else 10
		var view := PlayView.new(g)
		view.setup_scrimmage(Option.of_off_play(op), Option.of_def_play(dp), null, false)
		for a in view.actors:
			a.pos = a.goal
		var sim := PlaySim.new(g)
		var stunt := OS.get_environment("STUNT")      # STUNT=TE / ET / TWIST: every snap runs that line stunt
		sim.setup_scrimmage(view, op, dp, {} if stunt == "" else {motion = "NONE", dl = "NORMAL", lb = "NORMAL", db = "NORMAL", stunt = stunt})
		var r := sim.run()
		var ev: Array = r.get("events", [])
		s.dur += sim.t
		var gain := int(round(r.get("end_y", 0.0)))
		if r.how == "td":
			gain = 75
		if third and gain >= 8 and not ev.any(func(e): return e.type == "interception"):
			_conv[0] += 1
		if third and not op.is_run() and ev.any(func(e): return e.type == "throw"):
			_conv[1] += 1
			for e in ev:
				if e.type == "throw" and e.air >= 8.0:
					_conv[2] += 1
		var has := func(tp: String) -> bool:
			for e in ev:
				if e.type == tp: return true
			return false
		var cnt := 0
		for e in ev:
			if e.type == "missed_tackle": cnt += 1
		s.broken += cnt
		if has.call("fumble"): s.fumbles += 1
		if op.is_run():
			s.runs += 1
			s.run_yds += gain
			if gain < 0: s.run_neg += 1
			if gain >= 10: s.run_10 += 1
			if r.how == "td": s.run_td += 1
			s.run_long = maxi(s.run_long, gain)
		else:
			s.passes += 1
			if r.how == "sack":
				s.sacks += 1
				var sk: String = dp.call.id + " t=" + str(snappedf(sim.t, 0.5)) + (" blitzer" if r.tackler.blitz else (" " + r.tackler.role))
				if OS.get_environment("WINDUP") != "":
					sk = ("during windup" if not sim.windup.is_empty() else "no windup") + " t=" + str(snappedf(sim.t, 0.5))
				if OS.get_environment("STUNT") != "":
					sk = "by " + (r.tackler.stunt_was if r.tackler.stunt_was != "" else "other") + " t=" + str(snappedf(sim.t, 0.5))
				_sackc[sk] = _sackc.get(sk, 0) + 1
			elif has.call("scramble") and not has.call("throw"):
				s.scr += 1
			else:
				s.att += 1
				if has.call("throwaway"): s.away += 1
				for e in ev:
					if e.type == "throw":
						s.t_throw += e.t
						s.throws += 1
						s.air += e.air
						var dk: String = "short" if e.air < 10 else ("mid" if e.air < 20 else "deep")
						if e.to != null and e.to.route_code in ["go", "seam", "post", "fade"]:
							_go[0] += 1
							if has.call("catch"):
								_go[1] += 1
								_go[2] += gain
								if r.how == "td": _go[3] += 1
						_depth[dk][0] += 1
						if has.call("catch"):
							_depth[dk][1] += 1
							if dk == "deep":
								var kk: String = dp.call.id + "/" + (r.carrier_agent.route_code if r.get("carrier_agent") else "?")
								_deepc[kk] = _deepc.get(kk, 0) + 1
				if has.call("interception"):
					s.ints += 1
				elif has.call("catch"):
					s.comp += 1
					for e in ev:
						if e.type == "catch":
							s.dd += minf(e.dd, 15.0)
							if e.dd > 5.0:
								s.wide += 1
								var k2: String = e.who.role + ":" + e.who.route_code + " vs " + dp.call.id
								_wide[k2] = _wide.get(k2, 0) + 1
							if e.dd < 1.5: s.tight += 1
					s.pass_yds += gain
					s.yac += gain - int(round(r.get("catch_y", 0.0)))
					if gain >= 20: s.long_pass += 1
				elif r.get("dropped", false):
					s.drops += 1
				elif r.get("broken_up") != null:
					s.pbu += 1
				if has.call("throw"):
					var ri: int = sim.read_i
					if ri == 0: s.read1 += 1
					elif ri == 1: s.read2 += 1
					else: s.read3 += 1
		var key: String = dp.call.id
		if not by_call.has(key):
			by_call[key] = [0, 0]
		by_call[key][0] += 1
		by_call[key][1] += gain
	var dt := (Time.get_ticks_msec() - t0) / 1000.0
	print("%d plays in %.1fs (%.0f ms/play), avg play %.1fs" % [n, dt, dt * 1000.0 / n, s.dur / n])
	print("RUN  %d: %.2f ypc  neg %.0f%%  10+ %.0f%%  long %d  TD %d" % [s.runs, float(s.run_yds) / maxi(1, s.runs),
			100.0 * s.run_neg / maxi(1, s.runs), 100.0 * s.run_10 / maxi(1, s.runs), s.run_long, s.run_td])
	print("PASS %d dropbacks: comp %.0f%%  %.1f Y/A  sack %.1f%%  INT %.1f%%  scramble %.1f%%  throwaway %d  drops %d  PBU %d" % [s.passes,
			100.0 * s.comp / maxi(1, s.att), float(s.pass_yds) / maxi(1, s.att), 100.0 * s.sacks / maxi(1, s.passes),
			100.0 * s.ints / maxi(1, s.att), 100.0 * s.scr / maxi(1, s.passes), s.away, s.drops, s.pbu])
	print("     time to throw %.2fs  avg air %.1f  YAC/catch %.1f  20+ %d   reads 1st/2nd/3rd+ %d/%d/%d" % [s.t_throw / maxi(1, s.throws),
			s.air / maxi(1, s.throws), float(s.yac) / maxi(1, s.comp), s.long_pass, s.read1, s.read2, s.read3])
	print("     broken tackles/play %.2f  fumbles %d   separation at catch %.1f (wide open %d, tight %d)" % [float(s.broken) / n, s.fumbles,
			s.dd / maxi(1, s.comp), s.wide, s.tight])
	var calls := by_call.keys()
	calls.sort()
	var line := ""
	for k in calls:
		line += "%s %.1f  " % [k, float(by_call[k][1]) / by_call[k][0]]
	print("yds/play by call: ", line)
	print("by depth (att/comp%%): short %d/%.0f%%  mid %d/%.0f%%  deep %d/%.0f%%" % [_depth.short[0], 100.0 * _depth.short[1] / maxi(1, _depth.short[0]),
			_depth.mid[0], 100.0 * _depth.mid[1] / maxi(1, _depth.mid[0]), _depth.deep[0], 100.0 * _depth.deep[1] / maxi(1, _depth.deep[0])])
	if third:
		print("3RD & 8: converted %.0f%%   throws past the sticks %.0f%%" % [100.0 * _conv[0] / n, 100.0 * _conv[2] / maxi(1, _conv[1])])
	print("vertical routes (go/seam/post/fade): %d targets, %.0f%% caught, %.1f yds/target, %d TD" % [_go[0], 100.0 * _go[1] / maxi(1, _go[0]), float(_go[2]) / maxi(1, _go[0]), _go[3]])
	var sks := _sackc.keys()
	sks.sort_custom(func(a, b): return _sackc[a] > _sackc[b])
	print("sacks: ", sks.slice(0, 16).map(func(k): return "%s=%d" % [k, _sackc[k]]))
	var dks := _deepc.keys()
	dks.sort_custom(func(a, b): return _deepc[a] > _deepc[b])
	print("deep completions: ", dks.slice(0, 16).map(func(k): return "%s=%d" % [k, _deepc[k]]))
	var ws := _wide.keys()
	ws.sort_custom(func(a, b): return _wide[a] > _wide[b])
	print("wide open: ", ws.slice(0, 14).map(func(k): return "%s=%d" % [k, _wide[k]]))
	quit(0)
