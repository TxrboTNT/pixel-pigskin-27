class_name PassEngine
extends RefCounted
## Pass plays: the tuned outcome tables for each pass concept, and how a pass resolves
## (completion + yards after catch, incompletion, drop, sack or interception).

const ENGINES := ["Mesh", "Smash", "DoubleSlants", "WRScreen", "HailMary", "FourVerts", "HBScreen", "Dagger", "PARead", "PASlide"]

var g  # Game
var incomplete := false
var sack := false
var scored_td := false
var interception := false
var targ := "WR"
var target: Player


func _init(game) -> void:
	g = game


func _passer() -> Player:
	return g.offense_roster().qb(1)


# ---------------------------------------------------------------- tables

## Runs the play table for this engine (picked by situation).
func run_concept(engine: String) -> void:
	var down: int = g.down
	var dist: int = g.distance
	var yl: int = g.yardline
	var two_pt: bool = g.play_filter == "TWO POINT"
	match engine:
		"Dagger":
			play("Dagger", 40, 2, 4, 13, 12, 18, 5, 25, 50, 30, 10, 50, 0, 4, 45, 5, 8, 4, 9, 25)
		"DoubleSlants":
			if two_pt:
				g.specials.two_point_pass("DoubleSlants", 45, 40, 4, 40, 5, 1)
				return
			play("DoubleSlants", 40, -1, 4, 20, 4, 7, 10, 10, 12, 27, 2, 70, 0, 2, 20, 2, 8, 8, 8, 25)
		"FourVerts":
			if dist > 10 and yl < 80:
				if down == 3:
					play("FourVerts", 25, 2, 7, 10, 21, 35, 5, 36, 60, 40, 10, 30, 0, 1, 40, 2, 8, 30, 9, 29)
				elif down == 4:
					play("FourVerts", 5, 2, 7, 7, 21, 35, 5, 36, 60, 60, 12, 30, 0, 1, 40, 2, 8, 30, 9, 29)
				else:
					play("FourVerts", 20, 2, 7, 15, 21, 35, 5, 36, 60, 40, 10, 30, 0, 1, 40, 2, 8, 30, 9, 29)
			elif dist <= 10 and yl < 80:
				play("FourVerts", 15, 2, 7, 10, 21, 35, 10, 36, 60, 50, 8, 30, 0, 1, 40, 2, 8, 30, 9, 28)
			else:
				play("FourVerts", 20, 2, 7, 13, 10, 15, 5, 15, 25, 50, 10, 30, 0, 1, 40, 2, 8, 30, 9, 25)
		"HBScreen":
			if dist > 10:
				play("HBScreen", 40, -5, -4, 20, -5, -4, 15, -5, -4, 15, 2, 35, 0, 12, 58, 5, 17, 5, 17, 42)
			else:
				play("HBScreen", 40, -5, -4, 20, -5, -4, 15, -5, -4, 15, 2, 33, 0, 6, 60, 5, 17, 5, 17, 42)
		"HailMary":
			var ez: int = 100 - yl
			var end_of_half: bool = (g.clock.quarter == 2 or g.clock.quarter == 4) and g.clock.game_seconds < 6 * GameClock.UNITS_PER_SECOND
			if end_of_half:
				if yl > 60:
					play("HailMary", 5, ez - 10, ez - 2, 3, ez, ez, 3, ez, ez, 35, 10, 90, 0, 0, 8, 1, 3, 2, 4, 8)
				elif yl > 50:
					play("HailMary", 2, ez - 5, ez - 2, 3, ez, ez, 5, ez, ez, 35, 10, 90, 0, 0, 8, 1, 3, 2, 4, 8)
				else:
					play("HailMary", 4, 50, 60, 2, 60, 65, 2, 65, 70, 40, 10, 90, 0, 0, 8, 1, 3, 2, 4, 8)
			else:
				run_concept("FourVerts")
		"Mesh":
			if two_pt:
				g.specials.two_point_pass("Mesh", 45, 40, 3, 80, 2, 1)
				return
			var late := down == 3 or down == 4
			if late and dist <= 6:
				play("Mesh", 32, -3, 3, 15, 4, 5, 10, 15, 20, 35, 5, 75, 0, 4, 14, 5, 8, 10, 9, 25)
			elif late and dist < 12:
				play("Mesh", 22, -3, 1, 20, 4, 5, 5, 10, 20, 25, 5, 70, 0, 2, 19, 5, 6, 10, 6, 20)
			elif late:
				play("Mesh", 42, -3, 1, 20, 4, 5, 5, 10, 20, 25, 5, 70, 0, 2, 19, 5, 6, 10, 6, 14)
			else:
				play("Mesh", 42, -3, 1, 20, 4, 5, 5, 10, 20, 25, 5, 70, 0, 2, 19, 2, 10, 10, 9, 25)
		"PARead":
			play("PARead", 37, -2, 3, 16, 7, 12, 5, 22, 40, 30, 10, 50, 0, 4, 45, 5, 8, 4, 9, 25)
		"PASlide":
			play("PASlide", 30, -2, 0, 16, 7, 15, 7, 19, 25, 30, 10, 50, 0, 4, 45, 5, 8, 4, 9, 25)
		"Smash":
			if two_pt:
				g.specials.two_point_pass("Smash", 38, 40, 10, 40, 4, -1)
				return
			if yl < 80:
				if dist > 10:
					play("Smash", 28, -2, 7, 15, 15, 18, 3, 30, 32, 40, 10, 44, 0, 2, 40, 3, 8, 15, 9, 25)
				else:
					play("Smash", 35, -2, 7, 15, 15, 18, 3, 30, 32, 35, 9, 34, 0, 2, 50, 3, 8, 15, 9, 25)
			else:
				play("Smash", 23, -2, 7, 10, 15, 18, 2, 24, 27, 52, 12, 34, 0, 2, 50, 3, 8, 15, 9, 25)
		"WRScreen":
			if two_pt:
				g.specials.two_point_pass("WRScreen", 42, 100, -3, 0, 0, 0)
				return
			if dist > 8 and down == 2:
				play("WRScreen", 60, -3, -3, 28, -3, -3, 4, -3, -3, 7, 3, 55, 0, 8, 28, 5, 11, 7, 15, 30)
			else:
				play("WRScreen", 60, -3, -3, 28, -3, -3, 4, -3, -3, 7, 3, 65, 0, 7, 25, 7, 12, 10, 12, 30)


## "WR", "TE" or "RB" (wr_prob% WR, te_prob% TE, rest RB).
func position(wr_prob: int, te_prob: int) -> String:
	var r: int = g.rand(1, 100)
	if r < wr_prob:
		return "WR"
	if r < wr_prob + te_prob:
		return "TE"
	return "RB"


## Who the ball goes to, by air yards.
func target_pos(play_name: String, air: int) -> String:
	match play_name:
		"Dagger":
			if air < 5: return position(50, 50)
			if air < 19: return "WR"
			return position(80, 20)
		"FourVerts":
			return "RB" if air < 5 else position(70, 30)
		"HBScreen":
			return "RB"
		"HailMary":
			return position(75, 25)
		"Mesh":
			if air < 1: return "RB"
			if air < 5: return position(50, 47)
			return position(95, 3)
		"PARead":
			if air < 4: return position(0, 50)
			if air < 13: return position(70, 30)
			return "WR"
		"PASlide":
			if air <= 0: return position(30, 70)
			if air < 13: return "WR"
			return position(70, 30)
		"Smash":
			if air < 2: return "RB"
			if air < 7: return position(95, 0)
			return position(40, 58)
		"WRScreen":
			return "WR"
	return position(80, 15)   # DoubleSlants (default, also fakes)


func tackler_pos(play_name: String, gain: int) -> String:
	var st: StatTrackers = g.st
	match play_name:
		"Dagger", "PARead":
			if gain <= 5: return st.pick_pos(["LB", 35, "CB", 18, "SS", 25, "DE", 2, "FS", 19, "DT", 1])
			if gain <= 20: return st.pick_pos(["CB", 40, "SS", 20, "FS", 15, "LB", 22, "DE", 1, "DT", 5])
			return st.pick_pos(["FS", 30, "CB", 30, "SS", 20, "LB", 19, "DE", 1, "DT", 1])
		"PASlide":
			if gain <= 5: return st.pick_pos(["LB", 40, "CB", 18, "SS", 20, "DE", 2, "FS", 19, "DT", 1])
			if gain <= 20: return st.pick_pos(["CB", 40, "SS", 20, "FS", 15, "LB", 22, "DE", 1, "DT", 5])
			return st.pick_pos(["FS", 30, "CB", 30, "SS", 20, "LB", 19, "DE", 1, "DT", 1])
		"FourVerts":
			if gain <= 15: return st.pick_pos(["CB", 30, "SS", 25, "FS", 20, "LB", 22, "DE", 2, "DT", 1])
			if gain <= 35: return st.pick_pos(["FS", 35, "CB", 30, "SS", 20, "LB", 13, "DE", 1, "DT", 1])
			return st.pick_pos(["FS", 45, "CB", 30, "SS", 20, "LB", 3, "DE", 1, "DT", 1])
		"HBScreen":
			if gain <= 0: return st.pick_pos(["LB", 55, "CB", 20, "SS", 10, "DE", 10, "DT", 3, "FS", 2])
			if gain <= 10: return st.pick_pos(["LB", 40, "CB", 25, "SS", 15, "DE", 8, "DT", 4, "FS", 8])
			return st.pick_pos(["CB", 30, "SS", 25, "LB", 20, "FS", 15, "DE", 5, "DT", 5])
		"HailMary":
			if gain <= 20: return st.pick_pos(["CB", 50, "FS", 30, "SS", 15, "LB", 5, "DE", 0, "DT", 0])
			return st.pick_pos(["FS", 45, "CB", 30, "SS", 20, "LB", 5, "DE", 0, "DT", 0])
		"Mesh":
			if gain <= 5: return st.pick_pos(["LB", 40, "CB", 30, "SS", 15, "DE", 10, "DT", 3, "FS", 2])
			if gain <= 15: return st.pick_pos(["CB", 35, "SS", 25, "LB", 20, "FS", 15, "DE", 3, "DT", 2])
			return st.pick_pos(["FS", 45, "CB", 30, "SS", 15, "LB", 10, "DE", 0, "DT", 0])
		"Smash":
			if gain <= 7: return st.pick_pos(["CB", 45, "SS", 20, "LB", 25, "FS", 10, "DE", 0, "DT", 0])
			if gain <= 20: return st.pick_pos(["CB", 35, "FS", 25, "SS", 20, "LB", 15, "DE", 0, "DT", 0])
			return st.pick_pos(["FS", 40, "CB", 40, "SS", 20, "LB", 5, "DE", 0, "DT", 0])
		"WRScreen":
			if gain <= 0: return st.pick_pos(["CB", 60, "LB", 20, "SS", 10, "DE", 5, "DT", 0, "FS", 5])
			return st.pick_pos(["CB", 40, "LB", 20, "SS", 10, "DE", 4, "DT", 2, "FS", 24])
	# DoubleSlants (default)
	if gain <= 5: return st.pick_pos(["LB", 35, "CB", 38, "SS", 15, "DE", 2, "FS", 9, "DT", 1])
	if gain <= 15: return st.pick_pos(["CB", 40, "SS", 20, "FS", 15, "LB", 22, "DE", 1, "DT", 5])
	return st.pick_pos(["FS", 30, "CB", 30, "SS", 20, "LB", 19, "DE", 1, "DT", 1])


func interceptor_pos(play_name: String, air: int) -> String:
	var st: StatTrackers = g.st
	match play_name:
		"Dagger":
			if air <= 4: return st.pick_pos(["LB", 44, "DE", 5, "CB", 30, "SS", 15, "FS", 5, "DT", 1])
			if air < 19: return st.pick_pos(["LB", 35, "DE", 0, "CB", 30, "SS", 10, "FS", 25, "DT", 0])
			return st.pick_pos(["LB", 0, "DE", 0, "CB", 30, "SS", 10, "FS", 60, "DT", 0])
		"PARead":
			if air <= 4: return st.pick_pos(["LB", 44, "DE", 5, "CB", 30, "SS", 15, "FS", 5, "DT", 1])
			if air < 19: return st.pick_pos(["LB", 25, "DE", 0, "CB", 40, "SS", 10, "FS", 25, "DT", 0])
			return st.pick_pos(["LB", 0, "DE", 0, "CB", 30, "SS", 10, "FS", 60, "DT", 0])
		"PASlide":
			if air <= 4: return st.pick_pos(["LB", 44, "DE", 5, "CB", 30, "SS", 15, "FS", 5, "DT", 1])
			if air < 19: return st.pick_pos(["LB", 25, "DE", 0, "CB", 35, "SS", 15, "FS", 25, "DT", 0])
			return st.pick_pos(["LB", 0, "DE", 0, "CB", 30, "SS", 10, "FS", 60, "DT", 0])
		"FourVerts":
			if air <= 7: return st.pick_pos(["LB", 54, "DE", 10, "CB", 20, "SS", 10, "FS", 5, "DT", 1])
			if air < 30: return st.pick_pos(["LB", 10, "DE", 0, "CB", 30, "SS", 0, "FS", 60, "DT", 0])
			return st.pick_pos(["LB", 0, "DE", 0, "CB", 30, "SS", 0, "FS", 70, "DT", 0])
		"HBScreen":
			return st.pick_pos(["LB", 50, "CB", 25, "SS", 10, "DE", 5, "DT", 5, "FS", 5])
		"HailMary":
			return st.pick_pos(["FS", 30, "SS", 20, "CB", 35, "LB", 10, "DE", 0, "DT", 0])
		"Mesh":
			return st.pick_pos(["LB", 35, "CB", 30, "SS", 15, "DE", 10, "DT", 5, "FS", 5])
		"Smash":
			if air < 4: return st.pick_pos(["LB", 44, "DE", 20, "CB", 20, "SS", 10, "FS", 5, "DT", 1])
			if air <= 7: return st.pick_pos(["LB", 5, "DE", 0, "CB", 85, "SS", 5, "FS", 5, "DT", 0])
			if air <= 18: return st.pick_pos(["LB", 5, "DE", 0, "CB", 30, "SS", 15, "FS", 50, "DT", 0])
			return st.pick_pos(["LB", 0, "DE", 0, "CB", 20, "SS", 0, "FS", 80, "DT", 0])
		"WRScreen":
			return st.pick_pos(["CB", 55, "LB", 20, "SS", 12, "DE", 7, "DT", 4, "FS", 2])
	# DoubleSlants (default)
	if air <= 3: return st.pick_pos(["LB", 45, "DE", 20, "CB", 20, "SS", 10, "FS", 5, "DT", 1])
	return st.pick_pos(["LB", 35, "DE", 0, "CB", 30, "SS", 10, "FS", 25, "DT", 0])


# ---------------------------------------------------------------- resolution

## A pass table plus a YAC table (see PassPlay in the original):
## p1% r1..r2 air yards, p2% r3..r4, p3% r5..r6, p4% incomplete, p5% sack, rest INT;
## then YAC: yp1% yr1..yr2, yp2% yr3..yr4, yp3% yr5..yr6, rest explosive.
func play(play_name: String, p1: int, r1: int, r2: int, p2: int, r3: int, r4: int, p3: int, r5: int, r6: int, p4: int, p5: int,
		yp1: int, yr1: int, yr2: int, yp2: int, yr3: int, yr4: int, yp3: int, yr5: int, yr6: int) -> void:
	var a: int = g.yardline
	pass_play(play_name, p1, r1, r2, p2, r3, r4, p3, r5, r6, p4, p5)
	if not incomplete and not scored_td and not sack and not interception:
		# Yards after catch: beaten coverage and a better runner after the catch leave more
		# room to run (4% per point of edge).
		var e: float = g.last_matchup.net() - g.talent.yac_edge(target)
		if absf(e) > 0.01:
			var b := Matchup.shift_run_buckets(yp1, yp2, yp3, e, 4)
			yp1 = Matchup.java_round(b[0])
			yp2 = Matchup.java_round(b[1])
			yp3 = Matchup.java_round(b[2])
		yac(yp1, yr1, yr2, yp2, yr3, yr4, yp3, yr5, yr6, a, play_name)


func pass_play(play_name: String, p1f: float, r1: int, r2: int, p2f: float, r3: int, r4: int, p3f: float, r5: int, r6: int, p4f: float, p5f: float) -> void:
	incomplete = false
	sack = false
	scored_td = false
	interception = false
	var og: int = g.yardline
	# Coverage vs concept: shifts completions/incompletions, sacks and interceptions.
	var mu: Matchup = g.matchup(play_name)
	var t := Matchup.type_of(play_name)
	var concept_t := Matchup.type_of(g.current_off_play.concept) if g.current_off_play != null else t
	var tp: Dictionary = g.talent.pass_effect(concept_t)
	mu = mu.with_talent(tp.edge, tp.sack, tp.ints, Talent.describe(tp.edge, _passer().name + " and his receivers", "coverage"))
	g.last_matchup = mu
	var deep_bias := t == Matchup.Type.DEEP or t == Matchup.Type.PLAY_ACTION or t == Matchup.Type.HAIL_MARY
	var adj := Matchup.shift_pass_buckets(p1f, p2f, p3f, p4f, p5f, mu, deep_bias)
	var p1: float = adj[0]
	var p2: float = adj[1]
	var p3: float = adj[2]
	var p4: float = adj[3]
	var p5: float = adj[4]
	p2 = p1 + p2
	p3 = p2 + p3
	p4 = p3 + p4
	p5 = p4 + p5
	var r := randf() * 100.0 + 1.0
	g.clock.start_play()
	g.clock.set_play_clock(40)
	if r < p3:
		if r < p1:
			g.add_yards(g.rand(r1, r2))
		elif r < p2:
			g.add_yards(g.rand(r3, r4))
		else:
			g.add_yards(g.rand(r5, r6))
		g.tc.air_play_time(g.yardline - og)
		targ = target_pos(play_name, g.yardline - og)
		var dropper: Player = g.st.target(targ)
		if randf() * 100.0 < Talent.drop_chance(dropper):
			_dropped(dropper, og)
			return
	elif r < p4:
		_passer().attempts += 1
		incomplete = true
		var inc_yds := _incomplete_yds(int(p1), r1, r2, int(p2), r3, r4, int(p3), r5, r6, int(p4))
		targ = target_pos(play_name, inc_yds)
		g.tc.air_play_time(inc_yds)
		var inc: Player = g.st.target(targ)
		g.rec.kind = "inc"
		g.rec.target = inc
		g.rec.air = inc_yds
		g.clock.stop_clock()
		g.set_message(_passer().name + " throws it incomplete, intended for " + inc.name)
		g.add_alert("Incomplete", Color.RED)
		inc.targets += 1
		g.add_down()
		if g.down > 4:
			g.events.turnover()
	elif r < p5:
		sack = true
		if tp.sack >= 1.0:
			mu.talent_note = "Talent edge DEFENSE (pass rush beat the protection)"
		_sacked()
	else:
		interception = true
		g.add_alert("INTERCEPTION", Color.RED)
		_passer().attempts += 1
		_passer().ints_thrown += 1
		_picked_off(int(p1), r1, r2, int(p2), r3, r4, int(p3), r5, r6, int(p4), play_name)
	target = g.st.target(targ)
	if r < p3 and not incomplete:
		g.rec.kind = "catch"
		g.rec.target = target
		g.rec.air = g.yardline - og
		g.rec.gain = g.yardline - og
		g.rec.td = g.yardline >= 100
	if r < p3:
		g.set_message(_passer().name + " hits " + target.name + " at the " + g.spot(g.yardline) + ".")
	if g.yardline >= 100 and not interception and not sack and not incomplete:
		scored_td = true
		g.set_message("%s finds %s in the end zone. %d-yard TOUCHDOWN!" % [_passer().name, target.name, 100 - og])
		g.events.score_td()
		var qb := _passer()
		qb.pass_tds += 1
		qb.completions += 1
		qb.attempts += 1
		qb.pass_yds += 100 - og
		target.targets += 1
		target.catches += 1
		target.rec_yds += 100 - og
		target.rec_tds += 1
		target.check_long_rec(100 - og)


## Cumulative thresholds (Java: "instead of a 1-100 probability, 1..p4").
func _incomplete_yds(p1: int, r1: int, r2: int, p2: int, r3: int, r4: int, p3: int, r5: int, r6: int, p4: int) -> int:
	p2 = p1 + p2
	p3 = p2 + p3
	p4 = p3 + p4
	var air: int = g.rand(1, p4)
	if air < p1:
		return g.rand(r1, r2)
	if air < p2:
		return g.rand(r3, r4)
	return g.rand(r5, r6)


func _picked_off(p1: int, r1: int, r2: int, p2: int, r3: int, r4: int, p3: int, r5: int, r6: int, p4: int, play_name: String) -> void:
	p2 = p1 + p2
	p3 = p2 + p3
	p4 = p3 + p4
	var air: int = g.rand(1, p4)
	var og: int = g.yardline
	if air < p1:
		g.add_yards(g.rand(r1, r2))
	elif air < p2:
		g.add_yards(g.rand(r3, r4))
	else:
		g.add_yards(g.rand(r5, r6))
	g.tc.air_play_time(g.yardline - og)
	var interceptor := interceptor_pos(play_name, g.yardline - og)
	var intended: Player = g.st.target(target_pos(play_name, g.yardline - og))
	g.rec.kind = "int"
	g.rec.target = intended
	g.rec.air = g.yardline - og
	g.set_message(_passer().name + " throws it to " + intended.name + ". ")
	intended.targets += 1
	g.events.turnover()
	_pick_return(interceptor)


func _pick_return(interceptor: String) -> void:
	var picker: Player = g.st.defensive_player(interceptor, true, "pick")
	var ret: int = g.rand(1, 100)
	var og: int = g.yardline
	if og >= 100:
		g.add_message("Picked by " + picker.name + " for an immediate Touchdown!")
		picker.pick_six += 1
		g.add_alert("PICK SIX", Color.RED)
	elif og > 0:
		g.add_message("Picked off by " + picker.name + " at the " + g.spot(og) + "!")
	else:
		g.add_message("Picked in the endzone by " + picker.name + "!")
	if og <= 0:
		var picked_yard: int = g.rand(-4, -1)
		if ret < 75:
			g.yardline = 20
			g.add_message("Touchback.")
		elif ret < 98:
			g.add_yards(g.rand(10, 35))
			g.add_message("Returned %d yards to the %s." % [g.yardline - picked_yard, g.spot(g.yardline)])
			g.tc.interception_return_time(g.yardline - picked_yard)
			picker.int_return_yds += g.yardline
		else:
			g.yardline = 100
			g.add_message("Returned %d yards for a TOUCHDOWN!" % (100 - picked_yard))
			picker.pick_six += 1
			g.tc.interception_return_time(100 - picked_yard)
			picker.int_return_yds += 100 - picked_yard
			g.events.score_td()
	elif og >= 100:
		g.events.score_td()
	else:
		if ret < 35:
			g.add_yards(g.rand(0, 2))
		elif ret < 75:
			g.add_yards(g.rand(3, 10))
		elif ret < 94:
			g.add_yards(g.rand(11, 35))
		else:
			g.add_yards(100)
		if g.yardline >= 100:
			g.yardline = 100
			g.add_message("Returned %d yards for a PICK SIX!" % (100 - og))
			g.events.score_td()
			g.tc.interception_return_time(100 - og)
			picker.int_return_yds += 100 - og
			picker.pick_six += 1
			g.add_alert("PICK SIX", Color.RED)
		else:
			g.add_message("Returned %d yards to the %s." % [g.yardline - og, g.spot(g.yardline)])
			g.tc.interception_return_time(g.yardline - og)
			picker.int_return_yds += g.yardline - og
	picker.ints += 1
	g.rec.picker = picker
	g.rec.ret_end = 100 - g.yardline     # back in the passing team's frame


func yac(p1: int, r1: int, r2: int, p2: int, r3: int, r4: int, p3: int, r5: int, r6: int, pass_og: int, play_name: String) -> void:
	var downs_turnover := false
	var a: int = g.yardline - pass_og
	var init_yd: int = g.yardline
	var og: int = g.yardline - a
	p2 = p1 + p2
	p3 = p2 + p3
	var r: int = g.rand(1, 100)
	if r < p1:
		g.add_yards(g.rand(r1, r2))
	elif r < p2:
		g.add_yards(g.rand(r3, r4))
	elif r < p3:
		g.add_yards(g.rand(r5, r6))
	else:
		_explosive_yac(r6)
	var gain: int = g.yardline - og
	g.rec.gain = gain
	g.rec.td = g.yardline >= 100
	if g.yardline >= 100:
		g.events.score_td()
		_passer().pass_tds += 1
		target.rec_tds += 1
		g.tc.yac_time(100 - init_yd)
		g.add_message("He takes it the rest of the way: %d-yard TOUCHDOWN!" % (100 - pass_og))
	elif gain >= g.distance:
		g.add_message(_after_catch(gain - a) + "Gain of %d, FIRST DOWN!" % (g.yardline - pass_og))
		g.down = 1
		g.distance = 10 if 100 - g.yardline >= 10 else 100 - g.yardline
	elif g.down == 4:
		g.add_message("Stopped short of the line to gain. Turnover on downs!")
		downs_turnover = true
	else:
		var b: int = g.yardline - pass_og
		if b > 0:
			g.add_message(_after_catch(gain - a) + "Gain of %d." % b)
		elif b < 0:
			g.add_message(_after_catch(gain - a) + "Loss of %d." % absi(b))
		else:
			g.add_message(_after_catch(gain - a) + "No gain.")
		g.add_down()
		g.distance -= gain
	if g.yardline < 100:
		g.add_message(g.st.tackler(play_name, g.yardline - pass_og, true))
		g.tc.yac_time(gain - a)
	var qb := _passer()
	qb.completions += 1
	qb.attempts += 1
	qb.pass_yds += gain
	target.catches += 1
	target.targets += 1
	target.rec_yds += gain
	target.check_long_rec(gain)
	g.gain_message(gain)
	if g.yardline < 100 and not downs_turnover:
		g.events.check_fumbles(g.talent.fumble_chance(target), false)
	if downs_turnover:
		g.add_alert("TURNOVER ON DOWNS", Color.RED)
		g.events.turnover()
		g.events.check_fumbles(g.talent.fumble_chance(target), true)


func _explosive_yac(min_yac: int) -> void:
	var r: int = g.rand(1, 100)
	var remaining: int = 100 - g.yardline
	if r <= 7:
		g.add_yards(g.rand(min_yac, mini(min_yac + 20, remaining)))
	elif r <= 9:
		g.add_yards(g.rand(min_yac + 10, mini(min_yac + 40, remaining)))
	else:
		g.add_yards(remaining)


func _sacked() -> void:
	g.add_down()
	var r: int = g.rand(1, 100)
	var sack_yds: int
	if r < 80:
		sack_yds = g.rand(4, 8)
	elif r < 90:
		sack_yds = g.rand(1, 4)
	else:
		sack_yds = g.rand(9, 14)
	g.tc.sack_time(sack_yds)
	g.rec.kind = "sack"
	g.rec.gain = -mini(sack_yds, g.yardline)
	g.add_yards(-sack_yds)
	g.distance += sack_yds
	_passer().add_sack_taken(sack_yds)
	g.add_alert("Loss of " + str(sack_yds), Color.RED)
	g.set_message("%s is SACKED at the %s for a loss of %d." % [_passer().name, g.spot(g.yardline), sack_yds])
	g.st.track_sack()
	var strip := _strip_sack_chance()
	if g.down > 4:
		if g.yardline > 0:
			g.add_alert("Turnover!", Color.RED)
			g.events.turnover()
			g.events.check_fumbles(strip, true)
		else:
			g.events.check_fumbles(strip, false)
	else:
		g.events.check_fumbles(strip, false)


## Strip-sack chance (percent): ball security vs how hard the rusher hits.
func _strip_sack_chance() -> float:
	if g.fumble_changer > 0:
		return float(g.fumble_changer)
	return clampf(2.0 + (75 - _passer().r("CAR")) * 0.04, 0.8, 4.0)


## "6 yards after the catch. " (empty when there were none).
static func _after_catch(yac_yds: int) -> String:
	if yac_yds <= 0:
		return ""
	return str(yac_yds) + (" yard" if yac_yds == 1 else " yards") + " after the catch. "


func _dropped(dropper: Player, og: int) -> void:
	incomplete = true
	var qb := _passer()
	g.rec.kind = "drop"
	g.rec.target = dropper
	g.rec.air = g.yardline - og
	g.set_message(qb.name + " puts it right on " + dropper.name + "'s hands... DROPPED.")
	qb.attempts += 1
	dropper.targets += 1
	g.add_down()
	g.add_alert("Incomplete", Color.RED)
	g.add_yards(-(g.yardline - og))
	if g.down > 4:
		g.events.turnover()
		g.add_alert("Turnover", Color.RED)
	g.clock.stop_clock()
