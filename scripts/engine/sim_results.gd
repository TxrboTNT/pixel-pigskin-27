class_name SimResults
extends RefCounted
## Turns a simulated play (PlaySim) into the game: field position, downs, score,
## turnovers, the clock, every player's stats and the play-by-play.

var g  # Game


func _init(game) -> void:
	g = game


static func _pl(a) -> Player:
	return a.player if a != null else null


static func _name(a) -> String:
	return a.player.name if a != null and a.player != null else "the runner"


static func _has(events: Array, type: String) -> bool:
	for e in events:
		if e.type == type:
			return true
	return false


static func _first(events: Array, type: String) -> Dictionary:
	for e in events:
		if e.type == type:
			return e
	return {}


static func _count(events: Array, type: String) -> int:
	var n := 0
	for e in events:
		if e.type == type:
			n += 1
	return n


func _burn(sim: PlaySim) -> void:
	g.clock.change_game_seconds(int(sim.t * GameClock.UNITS_PER_SECOND))


## Credits the tackle and returns " Tackled by X." (or "").
func _tackle_credit(r: Dictionary, gain: int) -> String:
	var tk = r.get("tackler")
	if tk == null or tk.player == null:
		return ""
	var helpers: Array = r.get("assists", [])
	var p: Player = tk.player
	if gain < 0:
		p.tfls += 1
	if helpers.is_empty():
		p.solo_tackles += 1
		return " Tackled by %s." % p.name
	p.assist_tackles += 1
	var h: Player = helpers[0].player
	if h != null:
		h.assist_tackles += 1
		return " Brought down by %s and %s." % [p.name, h.name]
	return " Tackled by %s." % p.name


# ================================================================ scrimmage

## A scrimmage snap (run, pass, sack, scramble, interception, fumble).
func scrimmage(sim: PlaySim) -> Dictionary:
	var r := sim.result
	var ev: Array = r.get("events", [])
	var start: int = g.yardline
	g.clock.start_play()
	g.clock.set_play_clock(40)
	_burn(sim)
	var rec := {kind = "", td = false, carrier = null, sacker = null, fumble_td = false}
	var passer: SimAgent = r.get("passer")
	var how: String = r.how
	var c: SimAgent = r.get("carrier_agent")
	var thrown := _has(ev, "throw") or how == "incomplete"
	var caught := _has(ev, "catch")
	var picked := _has(ev, "interception")
	var broken := _count(ev, "missed_tackle")
	var throw_ev := _first(ev, "throw")
	var pressure := " under pressure," if throw_ev.get("press", 0.0) > 0.55 else ""
	var read_note := ""
	if thrown and sim.read_i >= 2 and sim.reads.size() > 2:
		read_note = " (%s read)" % ["first", "second", "third", "fourth", "fifth"][mini(sim.read_i, 4)]
	if sim.qb != null and passer == null and thrown:
		passer = sim.qb
	var qb_p: Player = _pl(passer if passer != null else sim.qb)
	# ---- incomplete ----
	if how == "incomplete":
		g.clock.stop_clock()
		rec.kind = "inc"
		var tgt: SimAgent = r.get("target")
		if qb_p != null:
			qb_p.attempts += 1
		if r.get("thrown_away", false) or tgt == null:
			g.set_message("%s%s throws it away." % [qb_p.name if qb_p else "The QB", ", under pressure," if pressure != "" else ""])
		else:
			tgt.player.targets += 1
			rec.target = tgt.player
			var bu = r.get("broken_up")
			if r.get("dropped", false):
				rec.kind = "drop"
				g.set_message("%s%s hits %s in the hands... DROPPED." % [qb_p.name, pressure.rstrip(","), tgt.player.name])
			elif bu != null:
				g.set_message("%s%s throws for %s%s - broken up by %s!" % [qb_p.name, pressure.rstrip(","), tgt.player.name, read_note, bu.player.name])
			else:
				g.set_message("%s%s throws incomplete, intended for %s%s." % [qb_p.name, pressure.rstrip(","), tgt.player.name, read_note])
		g.add_alert("Incomplete", Color.RED)
		g.add_down()
		if g.down > 4:
			g.add_alert("TURNOVER ON DOWNS", Color.RED)
			g.events.turnover()
		return rec
	# ---- interception ----
	if picked:
		var picker: SimAgent = _first(ev, "interception").who
		var tgt2: SimAgent = _first(ev, "throw").get("to")
		if qb_p != null:
			qb_p.attempts += 1
			qb_p.ints_thrown += 1
		if tgt2 != null:
			tgt2.player.targets += 1
			rec.target = tgt2.player
		var pp: Player = picker.player
		pp.ints += 1
		rec.kind = "int"
		rec.carrier = pp
		g.add_alert("INTERCEPTION", Color.RED)
		var int_abs: float = start + r.get("int_y", 0.0)
		var end_abs: float = start + r.get("end_y", r.get("int_y", 0.0))
		g.clock.stop_clock()
		var msg := "%s%s throws for %s... PICKED OFF by %s at the %s!" % [qb_p.name, pressure.rstrip(","), tgt2.player.name if tgt2 else "nobody", pp.name, g.spot(clampi(int(round(int_abs)), 0, 100))]
		if how == "touchback_int" or end_abs >= 100.0:
			g.events.turnover()
			g.yardline = 20
			g.set_message(msg + " He downs it in the end zone. Touchback.")
			return rec
		var ret := int(round(int_abs - end_abs))
		pp.int_return_yds += maxi(0, ret)
		if end_abs <= 0.0 or how == "td":
			g.events.turnover()
			g.yardline = 100
			pp.pick_six += 1
			rec.td = true
			g.set_message(msg + " Returned %d yards for a PICK SIX!" % absi(ret))
			g.add_alert("PICK SIX", Color.RED)
			g.events.score_td()
			return rec
		g.events.turnover()
		g.yardline = clampi(100 - int(round(end_abs)), 1, 99)
		g.set_message(msg + " Returned %d yards to the %s.%s" % [maxi(0, ret), g.spot(g.yardline), _tackle_credit(r, 0)])
		return rec
	# ---- ball carrier plays: run, scramble, sack, catch and run ----
	if c == null:
		c = sim.qb
	var end_y: float = r.get("end_y", 0.0)
	var gain := int(round(end_y))
	if how == "td":
		gain = 100 - start
	var fumbled := _has(ev, "fumble")
	var lost := false
	if fumbled:
		var rb: SimAgent = r.get("recovered_by")
		lost = rb != null and not rb.off
		gain = int(round(r.get("end_y", end_y)))
	gain = clampi(gain, -start, 100 - start)
	var cp: Player = c.player
	var text := ""
	if how == "sack":
		var sacker: SimAgent = r.get("tackler")
		rec.kind = "sack"
		rec.sacker = sacker.player if sacker else null
		if qb_p != null:
			qb_p.add_sack_taken(absi(gain))
		if sacker != null:
			sacker.player.sacks += 1.0
			sacker.player.solo_tackles += 1
		var beat := _first(ev, "beat")
		var how_beat := ""
		if not beat.is_empty() and beat.who == sacker and beat.blocker != null:
			how_beat = " %s beat %s and" % [sacker.player.name, beat.blocker.player.name]
		text = "%s drops back...%s %s is SACKED for a loss of %d!" % [qb_p.name, how_beat, qb_p.name, absi(gain)] if how_beat == "" else \
				"%s drops back...%s brings him down for a loss of %d!" % [qb_p.name, how_beat, absi(gain)]
		g.add_alert("SACK", Color.RED)
	elif caught:
		var catch_y: float = r.get("catch_y", end_y)
		var air := int(round(catch_y))
		qb_p.attempts += 1
		qb_p.completions += 1
		qb_p.pass_yds += gain
		cp.targets += 1
		cp.catches += 1
		cp.rec_yds += gain
		cp.check_long_rec(gain)
		rec.kind = "catch"
		rec.carrier = cp
		var yac := gain - air
		text = "%s%s finds %s%s" % [qb_p.name, pressure.rstrip(","), cp.name, read_note]
		if air <= 0:
			text += " behind the line"
		text += (", %d after the catch" % yac if yac >= 4 else "")
		if broken > 0:
			text += " (%s)" % ("broke a tackle" if broken == 1 else "broke %d tackles" % broken)
		text += "."
	else:
		# A run: designed carry, QB keep, or a scramble.
		cp.rush_att += 1
		cp.rush_yds += gain
		cp.check_long(gain)
		rec.kind = "run"
		rec.carrier = cp
		var how_run := "runs"
		if _has(ev, "scramble"):
			how_run = "scrambles"
		elif _has(ev, "keep"):
			how_run = "keeps it on the read and runs"
		var dir_s := ""
		if c.pos.x * (1 if c.off else -1) > 8:
			dir_s = " around the right side"
		elif c.pos.x * (1 if c.off else -1) < -8:
			dir_s = " around the left side"
		text = "%s %s%s" % [cp.name, how_run, dir_s]
		if how_run == "runs" and dir_s == "":
			text += " up the middle" if absf(c.pos.x) < 4.0 else ""
		if broken > 0:
			text += ", breaking %s" % ("a tackle" if broken == 1 else "%d tackles" % broken)
	# ---- where it ended ----
	if not text.ends_with(".") and not text.ends_with("!"):
		text += "."
	var new_yl := start + gain
	var downs := false
	if fumbled and lost:
		text += " FUMBLE! Recovered by the defense."
		g.add_alert("FUMBLE!", Color.RED)
		g.clock.stop_clock()
		g.yardline = clampi(new_yl, 1, 99)
		if how == "sack":
			pass
		g.events.turnover()
		g.set_message(text)
		return rec
	if fumbled:
		text += " Fumble, but the offense recovers."
	if new_yl >= 100:
		g.yardline = 100
		if caught:
			qb_p.pass_tds += 1
			cp.rec_tds += 1
		elif how != "sack":
			cp.rush_tds += 1
		rec.td = true
		g.set_message(text + " %d yards... TOUCHDOWN!" % gain)
		g.events.score_td()
		return rec
	if new_yl <= 0:
		g.yardline = 0
		g.set_message(text + " Tackled in the end zone!")
		g.events.check_safety()
		return rec
	g.yardline = new_yl
	if how == "out":
		g.clock.stop_clock()
		text += " Gain of %d, out of bounds at the %s." % [gain, g.spot(new_yl)] if gain > 0 else " Pushed out at the %s." % g.spot(new_yl)
	elif how != "sack":
		text += (" Gain of %d." % gain) if gain > 0 else (" No gain." if gain == 0 else " Loss of %d." % absi(gain))
		text += _tackle_credit(r, gain)
	if gain >= g.distance:
		text += " FIRST DOWN!"
		g.down = 1
		g.distance = mini(10, 100 - g.yardline)
	elif g.down == 4:
		text += " Short of the line to gain - turnover on downs!"
		downs = true
	else:
		g.add_down()
		g.distance -= gain
	g.set_message(text)
	g.gain_message(gain)
	if downs:
		g.add_alert("TURNOVER ON DOWNS", Color.RED)
		g.events.turnover()
	return rec


# ================================================================ kicks

## Kickoffs (deep, squib, onside, free kick after a safety). The kicking team kicks from
## `kick_spot`; the receiving team ends up with the ball unless an onside kick is recovered.
func kickoff(sim: PlaySim, kicker: Player, kick_spot: int) -> Dictionary:
	var r := sim.result
	var rec := {kind = "kickoff", td = false, carrier = null}
	var ev: Array = r.get("events", [])
	var how: String = r.how
	g.down = 1
	g.distance = 10
	g.clock.stop_clock()
	var land_y: float = r.get("kick_land_y", 60.0)
	var kname := kicker.name if kicker != null else "The kicker"
	# Onside: whoever recovers it.
	if how == "recovered":
		var who: SimAgent = r.get("recovered_by")
		var spot_abs := clampi(kick_spot + int(round(land_y)), 1, 99)
		rec.kind = "onside"
		if who != null and who.off:
			g.yardline = spot_abs
			g.set_message("%s's onside kick... RECOVERED by the kicking team (%s) at the %s!" % [kname, who.player.name, g.spot(spot_abs)])
			g.add_alert("ONSIDE RECOVERED!", Color.GREEN)
		else:
			g.events.turnover()
			g.yardline = clampi(100 - spot_abs, 1, 99)
			g.set_message("%s's kick is recovered by %s at the %s." % [kname, who.player.name if who else "the receiving team", g.spot(g.yardline)])
		return rec
	g.events.turnover()      # the receiving team has it now
	if how == "touchback":
		g.yardline = 35
		g.set_message("%s kicks it into the end zone on the fly. Touchback - ball at the 35." % kname)
		g.add_alert("Touchback", Color.ORANGE)
		return rec
	if how == "short_kick":
		g.yardline = 40
		g.set_message("%s's kick comes down short of the landing zone - ball at the 40." % kname)
		g.add_alert("Short kick: ball at the 40", Color.ORANGE)
		return rec
	var c: SimAgent = r.get("carrier_agent")
	var kr: Player = c.player if c != null else null
	var end_abs_kick: float = kick_spot + r.get("end_y", land_y)
	var field_abs: float = kick_spot + land_y
	var ret := int(round(field_abs - end_abs_kick))
	rec.ret = ret
	rec.carrier = kr
	if kr != null:
		kr.kr_att += 1
		kr.kr_yds += ret
		kr.check_long_kr(ret)
	_burn(sim)
	if how == "td" or end_abs_kick <= 0.0:
		g.yardline = 100
		if kr != null:
			kr.kr_td += 1
		rec.td = true
		g.set_message("%s kicks it to %s... he takes it ALL THE WAY! %d-yard kick return TOUCHDOWN!" % [kname, kr.name if kr else "the returner", ret])
		g.events.score_td()
		return rec
	if _has(ev, "fumble"):
		var rb: SimAgent = r.get("recovered_by")
		if rb != null and rb.off:
			g.events.turnover()
			g.yardline = clampi(int(round(end_abs_kick)), 1, 99)
			g.set_message("%s fumbles the return! The kicking team recovers at the %s!" % [kr.name, g.spot(g.yardline)])
			g.add_alert("FUMBLE!", Color.RED)
			return rec
	g.yardline = clampi(100 - int(round(end_abs_kick)), 1, 99)
	var where := "fielded at the %d" % clampi(100 - int(round(field_abs)), -9, 99) if field_abs < 100 else "fielded in the end zone"
	g.set_message("%s kicks off, %s by %s, returned %d yards to the %s.%s" % [kname, where, kr.name if kr else "the returner", ret, g.spot(g.yardline), _tackle_credit(r, 1)])
	g.add_return_message(ret, 28, 18, false)
	return rec


func punt(sim: PlaySim, punter: Player) -> Dictionary:
	var r := sim.result
	var rec := {kind = "punt", td = false, carrier = null}
	var ev: Array = r.get("events", [])
	var how: String = r.how
	var start: int = g.yardline
	g.clock.start_play()
	_burn(sim)
	g.clock.stop_clock()
	punter.punts += 1
	var land_abs: float = start + r.get("kick_land_y", 40.0)
	var gross := int(round(land_abs - start))
	# Blocked punt.
	if _has(ev, "blocked"):
		var who: SimAgent = r.get("recovered_by")
		var spot := clampi(start + int(round(r.get("end_y", -10.0))), 0, 99)
		g.add_alert("PUNT BLOCKED!", Color.RED)
		if who != null and who.off:
			g.yardline = maxi(1, spot)
			g.set_message("%s's punt is BLOCKED! The punting team falls on it at the %s." % [punter.name, g.spot(g.yardline)])
			g.add_down()
			if g.down > 4:
				g.events.turnover()
			return rec
		g.yardline = maxi(0, spot)
		g.events.turnover()
		if g.yardline >= 100 or spot <= 0:
			g.yardline = 100
			rec.td = true
			g.set_message("%s's punt is BLOCKED and recovered in the end zone for a TOUCHDOWN!" % punter.name)
			g.events.score_td()
			return rec
		g.set_message("%s's punt is BLOCKED! The defense takes over at the %s." % [punter.name, g.spot(g.yardline)])
		return rec
	punter.punt_yds += gross
	punter.check_long_punt(gross)
	var pr: SimAgent = r.get("carrier_agent")
	var prp: Player = pr.player if pr != null else null
	match how:
		"touchback":
			punter.punt_tb += 1
			g.events.turnover()
			g.yardline = 20
			g.set_message("%s punts it %d yards into the end zone. Touchback." % [punter.name, gross])
			g.add_alert("Touchback", Color.ORANGE)
			return rec
		"downed":
			var spot2 := clampi(start + int(round(r.get("end_y", gross))), 1, 99)
			if spot2 >= 80:
				punter.punt_in20 += 1
			g.events.turnover()
			g.yardline = 100 - spot2
			g.set_message("%s punts it %d yards. It bounces and is downed at the %s." % [punter.name, gross, g.spot(g.yardline)])
			g.add_alert("Downed", Color.ORANGE)
			return rec
		"fair_catch":
			var spot3 := clampi(int(round(land_abs)), 1, 99)
			if spot3 >= 80:
				punter.punt_in20 += 1
			g.events.turnover()
			g.yardline = 100 - spot3
			g.set_message("%s punts it %d yards. %s calls for a fair catch at the %s." % [punter.name, gross, prp.name if prp else "The returner", g.spot(g.yardline)])
			g.add_alert("Fair Catch", Color.ORANGE)
			return rec
		"recovered":
			var who2: SimAgent = r.get("recovered_by")
			var spot4 := clampi(int(round(start + r.get("end_y", gross))), 1, 99)
			if who2 != null and who2.off:
				g.yardline = spot4
				g.down = 1
				g.distance = mini(10, 100 - spot4)
				g.set_message("%s punts... MUFFED! The punting team recovers at the %s!" % [punter.name, g.spot(spot4)])
				g.add_alert("MUFFED!", Color.RED)
				return rec
			g.events.turnover()
			g.yardline = 100 - spot4
			g.set_message("%s punts... the returner bobbles it but the return team recovers at the %s." % [punter.name, g.spot(g.yardline)])
			return rec
	# Returned.
	var end_abs: float = start + r.get("end_y", gross)
	var ret := int(round(land_abs - end_abs))
	rec.ret = ret
	rec.carrier = prp
	if prp != null:
		prp.pr_att += 1
		prp.pr_yds += ret
		prp.check_long_pr(ret)
	g.events.turnover()
	if how == "td" or end_abs <= 0.0:
		g.yardline = 100
		if prp != null:
			prp.pr_td += 1
		rec.td = true
		g.set_message("%s punts it %d yards. %s fields it and takes it %d yards for a TOUCHDOWN!" % [punter.name, gross, prp.name if prp else "The returner", ret])
		g.events.score_td()
		return rec
	if _has(ev, "fumble"):
		var rb: SimAgent = r.get("recovered_by")
		if rb != null and rb.off:
			g.events.turnover()
			g.yardline = clampi(int(round(end_abs)), 1, 99)
			g.set_message("%s fumbles the punt return! The punting team recovers at the %s!" % [prp.name, g.spot(g.yardline)])
			g.add_alert("FUMBLE!", Color.RED)
			return rec
	g.yardline = clampi(100 - int(round(end_abs)), 1, 99)
	if end_abs >= 80:
		punter.punt_in20 += 1
	g.set_message("%s punts it %d yards. %s returns it %d to the %s.%s" % [punter.name, gross, prp.name if prp else "The returner", ret, g.spot(g.yardline), _tackle_credit(r, 1)])
	g.add_return_message(ret, 10, 0, false)
	return rec


func field_goal(sim: PlaySim, kicker: Player) -> Dictionary:
	var r := sim.result
	var rec := {kind = "fg", td = false, good = r.get("good", false), carrier = null}
	kicker.fg_att += 1
	g.clock.change_game_seconds(3 * GameClock.UNITS_PER_SECOND)
	if r.get("blocked", false):
		g.clock.stop_clock()
		g.set_message("%s's %d-yard try is BLOCKED!" % [kicker.name, r.get("dist", 40)])
		g.add_alert("FIELD GOAL BLOCKED!", Color.RED)
		g.add_yards(-7)
		g.events.turnover()
		return rec
	if rec.good:
		g.kicking._score_fg(kicker)
	else:
		g.kicking._fg_miss(kicker)
	return rec


func extra_point(sim: PlaySim, kicker: Player) -> Dictionary:
	var r := sim.result
	var rec := {kind = "xp", td = false, good = r.get("good", false), carrier = null}
	kicker.xp_att += 1
	if rec.good:
		kicker.xp_made += 1
		g.set_message("The extra point is good!")
		g.add_alert("Extra Point is good", Color.GREEN)
		if g.player_ball:
			g.player_score += 1
		if g.cpu_ball:
			g.cpu_score += 1
	else:
		g.add_alert("Extra Point is no good", Color.RED)
		g.set_message("The extra point is %s!" % ("BLOCKED" if r.get("blocked", false) else "NO GOOD"))
	g.yardline = 35
	g.set_pat(false)
	g.set_trigger_kickoff(true)
	return rec


## Two-point try: any touchdown in the simulated play is good.
func two_point(sim: PlaySim) -> Dictionary:
	var r := sim.result
	var rec := {kind = "run", td = false, carrier = null}
	var made: bool = r.how == "td"
	var c: SimAgent = r.get("carrier_agent")
	if made:
		rec.td = true
		rec.carrier = c.player if c else null
		g.set_message("%s gets in for the TWO POINT CONVERSION!" % (c.player.name if c else "They"))
		g.add_alert("2 POINT SUCCESS", Color.GREEN)
		g.events.add_two_point()
	else:
		g.set_message("The two-point try is stopped short.")
		g.add_alert("2 POINT FAILED", Color.RED)
	g.set_pat(false)
	g.set_trigger_kickoff(true)
	return rec
