class_name RunEngine
extends RefCounted
## Run plays: the tuned outcome tables for each run concept, and how a run resolves.

const ENGINES := ["HBDive", "QBSneak", "StrongToss", "InsideZone", "JetSweepPlay", "OutsideZone", "PowerO", "Duo"]

var g  # Game


func _init(game) -> void:
	g = game


## Runs the play table for this engine (picked by down & distance).
func run_concept(engine: String) -> void:
	var dist: int = g.distance
	var down: int = g.down
	var two_pt: bool = g.play_filter == "TWO POINT"
	var second_long := dist > 8 and down == 2
	var late_mid := (dist > 5 and dist < 10) and (down == 3 or down == 4)
	var late_long := dist > 10 and (down == 3 or down == 4)
	match engine:
		"Duo":
			if two_pt:
				g.specials.two_point_run("RB", 40)
				return
			if second_long: run_play("RB", 25, -4, 2, 62, 2, 8, 10, 8, 22, "Duo", -1)
			elif late_mid: run_play("RB", 35, -4, 2, 50, 2, 5, 10, 6, 25, "Duo", -1)
			elif late_long: run_play("RB", 45, -2, 5, 50, 7, 10, 4, 13, 20, "Duo", -1)
			else: run_play("RB", 25, -4, 2, 60, 2, 7, 10, 7, 25, "Duo", -1)
		"HBDive":
			if two_pt:
				g.specials.two_point_run("RB", 40)
				return
			if second_long: run_play("RB", 35, -2, 0, 55, 1, 3, 9, 4, 6, "HBDive", -1)
			elif late_mid: run_play("RB", 25, -1, 0, 60, 1, 3, 15, 4, 6, "HBDive", -1)
			elif late_long: run_play("RB", 45, -2, 0, 45, 1, 2, 9, 3, 5, "HBDive", -1)
			else: run_play("RB", 10, -1, 0, 75, 1, 2, 12, 3, 4, "HBDive", -1)
		"InsideZone":
			if second_long: run_play("RB", 30, -2, 1, 55, 2, 6, 12, 7, 12, "InsideZone", -1)
			elif late_mid: run_play("RB", 35, -2, 1, 50, 2, 5, 10, 6, 10, "InsideZone", -1)
			elif late_long: run_play("RB", 45, -2, 7, 50, 7, dist - 2, 4, dist - 2, dist + 9, "InsideZone", -1)
			else: run_play("RB", 25, -2, 1, 55, 2, 6, 15, 7, 15, "InsideZone", -1)
		"JetSweepPlay":
			if second_long: run_play("WR", 50, -6, -1, 35, 1, 5, 12, 6, 25, "JetSweepPlay", 2)
			elif late_mid: run_play("WR", 55, -4, 0, 30, 1, 4, 10, 5, 20, "JetSweepPlay", 2)
			elif late_long: run_play("WR", 30, -6, -1, 50, 1, 7, 7, dist - 4, dist + 8, "JetSweepPlay", 2)
			else: run_play("WR", 35, -5, 0, 35, 1, 6, 15, 7, 40, "JetSweepPlay", 2)
		"OutsideZone":
			if second_long: run_play("RB", 25, -4, 2, 62, 2, 8, 10, 8, 22, "OutsideZone", 1)
			elif late_mid: run_play("RB", 35, -4, 2, 50, 2, 5, 10, 6, 25, "OutsideZone", 1)
			elif late_long: run_play("RB", 45, -2, 5, 50, 7, 10, 4, 13, 20, "OutsideZone", 1)
			else: run_play("RB", 25, -4, 2, 60, 2, 7, 10, 7, 25, "OutsideZone", 1)
		"PowerO":
			if two_pt:
				g.specials.two_point_run("RB", 40)
				return
			if second_long: run_play("RB", 30, -2, 1, 55, 2, 6, 12, 7, 12, "PowerO", 0)
			elif late_mid: run_play("RB", 35, -2, 1, 50, 2, 5, 10, 6, 10, "PowerO", 0)
			elif late_long: run_play("RB", 45, -2, 7, 40, 7, 9, 14, 11, 20, "PowerO", 0)
			else: run_play("RB", 25, -2, 1, 55, 2, 6, 15, 7, 15, "PowerO", 0)
		"QBSneak":
			if second_long or late_mid or late_long: run_play("QB", 10, -1, 0, 70, 1, 1, 20, 2, 3, "QBSneak", -2)
			else: run_play("QB", 15, -1, 0, 75, 1, 1, 10, 2, 3, "QBSneak", -2)
		_:  # StrongToss
			if second_long: run_play("RB", 30, -4, 1, 50, 2, 6, 18, 10, 35, "StrongToss", 2)
			elif late_mid: run_play("RB", 55, -3, 1, 35, 2, dist, 9, dist, 15, "StrongToss", 2)
			elif late_long: run_play("RB", 70, -1, 9, 24, dist - 9, dist - 4, 5, dist, dist + 12, "StrongToss", 2)
			else: run_play("RB", 40, -3, 1, 30, 2, 7, 25, 8, 30, "StrongToss", 2)


## Who makes the tackle on this run, by gain.
func tackler_pos(play_name: String, gain: int) -> String:
	var st: StatTrackers = g.st
	match play_name:
		"Duo":
			if gain < 0: return st.pick_pos(["LB", 30, "DT", 20, "DE", 30, "SS", 10, "CB", 7, "FS", 3])
			if gain <= 4: return st.pick_pos(["LB", 40, "DT", 13, "DE", 17, "SS", 10, "CB", 10, "FS", 10])
			if gain <= 12: return st.pick_pos(["SS", 30, "CB", 25, "LB", 25, "FS", 15, "DE", 5, "DT", 0])
			return st.pick_pos(["FS", 50, "CB", 25, "SS", 20, "LB", 5, "DE", 0, "DT", 0])
		"HBDive":
			if gain <= 3: return st.pick_pos(["DT", 50, "LB", 30, "DE", 10, "SS", 10, "CB", 0, "FS", 0])
			if gain <= 10: return st.pick_pos(["LB", 40, "SS", 30, "FS", 20, "DT", 10, "DE", 0, "CB", 0])
			return st.pick_pos(["FS", 60, "SS", 30, "CB", 10, "LB", 0, "DE", 0, "DT", 0])
		"InsideZone":
			if gain < 0: return st.pick_pos(["LB", 30, "DT", 35, "DE", 20, "SS", 10, "CB", 2, "FS", 3])
			if gain <= 4: return st.pick_pos(["LB", 35, "DT", 25, "DE", 20, "SS", 15, "CB", 5, "FS", 0])
			if gain <= 12: return st.pick_pos(["SS", 30, "CB", 25, "LB", 25, "FS", 15, "DE", 5, "DT", 0])
			return st.pick_pos(["FS", 50, "CB", 25, "SS", 20, "LB", 5, "DE", 0, "DT", 0])
		"JetSweepPlay":
			if gain <= 0: return st.pick_pos(["DE", 35, "LB", 30, "CB", 15, "SS", 10, "DT", 10, "FS", 0])
			if gain <= 7: return st.pick_pos(["CB", 40, "SS", 25, "LB", 20, "DE", 10, "FS", 5, "DT", 0])
			return st.pick_pos(["FS", 40, "CB", 30, "SS", 20, "LB", 10, "DE", 0, "DT", 0])
		"OutsideZone":
			if gain < 0: return st.pick_pos(["LB", 30, "DT", 10, "DE", 40, "SS", 10, "CB", 7, "FS", 3])
			if gain <= 4: return st.pick_pos(["LB", 40, "DT", 10, "DE", 20, "SS", 10, "CB", 10, "FS", 10])
			if gain <= 12: return st.pick_pos(["SS", 30, "CB", 25, "LB", 25, "FS", 15, "DE", 5, "DT", 0])
			return st.pick_pos(["FS", 50, "CB", 25, "SS", 20, "LB", 5, "DE", 0, "DT", 0])
		"PowerO":
			if gain < 0: return st.pick_pos(["LB", 30, "DT", 30, "DE", 25, "SS", 10, "CB", 2, "FS", 3])
			if gain <= 4: return st.pick_pos(["LB", 35, "DT", 25, "DE", 20, "SS", 15, "CB", 5, "FS", 0])
			if gain <= 12: return st.pick_pos(["SS", 30, "CB", 25, "LB", 25, "FS", 15, "DE", 5, "DT", 0])
			return st.pick_pos(["FS", 50, "CB", 25, "SS", 20, "LB", 5, "DE", 0, "DT", 0])
		"QBSneak":
			if gain <= 1: return st.pick_pos(["DT", 60, "LB", 25, "DE", 10, "SS", 5, "CB", 0, "FS", 0])
			if gain <= 3: return st.pick_pos(["LB", 40, "DT", 30, "SS", 20, "DE", 10, "CB", 0, "FS", 0])
			return st.pick_pos(["SS", 40, "FS", 30, "LB", 20, "CB", 10, "DE", 0, "DT", 0])
	# StrongToss (also the default, e.g. fake kick runs)
	if gain <= 1: return st.pick_pos(["DE", 40, "CB", 30, "LB", 20, "SS", 10, "DT", 0, "FS", 0])
	if gain <= 8: return st.pick_pos(["CB", 30, "SS", 25, "LB", 20, "DE", 15, "FS", 10, "DT", 0])
	return st.pick_pos(["FS", 50, "CB", 25, "SS", 20, "LB", 5, "DE", 0, "DT", 0])


## Resolves a run from a 4-bucket table: p1% r1..r2 yards, p2% r3..r4, p3% r5..r6, else explosive.
func run_play(pos: String, p1: int, r1: int, r2: int, p2: int, r3: int, r4: int, p3: int, r5: int, r6: int,
		play_name: String, modifier: int) -> void:
	var downs := false
	var rusher := target_rusher(pos)
	# The defensive call and the players' ratings shift the odds: each point of edge moves
	# ~6% between the "stuffed" bucket and the good/explosive buckets, and nudges yardage.
	var mu: Matchup = g.matchup(play_name)
	var t := Matchup.type_of(g.current_off_play.concept if g.current_off_play != null else play_name)
	var tal: float = g.talent.run_edge(t, rusher)
	mu = mu.with_talent(tal, 0.0, 0.0, Talent.describe(tal, "blocking, " + rusher.name, "run defense"))
	g.last_matchup = mu
	var net := mu.net()
	if absf(net) > 0.01:
		var b := Matchup.shift_run_buckets(p1, p2, p3, net, 6)
		p1 = Matchup.java_round(b[0])
		p2 = Matchup.java_round(b[1])
		p3 = Matchup.java_round(b[2])
		var dy := -roundi(net)
		# A good defensive call means more stops, not huge losses: the "stuffed" bucket
		# drops at most one extra yard.
		var dy_loss := maxi(dy, -1)
		r1 += dy_loss; r2 += dy_loss; r3 += dy; r4 += dy; r5 += dy; r6 += dy
	if play_name == "QBSneak":
		# The QB falls forward behind the center: never more than a yard lost.
		r1 = maxi(r1, -1); r2 = maxi(r2, -1); r3 = maxi(r3, -1)
		r4 = maxi(r4, -1); r5 = maxi(r5, -1); r6 = maxi(r6, -1)
	var og: int = g.yardline
	var tdn: int = 100 - g.yardline
	p2 = p1 + p2
	p3 = p2 + p3
	var r := randi_range(1, 100)
	var td := false
	g.clock.start_play()
	g.clock.set_play_clock(40)
	if r < p1:
		g.add_yards(g.rand(r1, r2))
	elif r < p2:
		g.add_yards(g.rand(r3, r4))
	elif r < p3:
		g.add_yards(g.rand(r5, r6))
	else:
		explosive_run(r6, rusher)
	var gain: int = g.yardline - og
	g.rec.kind = "run"
	g.rec.carrier = rusher
	g.rec.gain = gain
	g.rec.td = g.yardline >= 100
	if gain < 0 and g.down != 4:
		g.set_message("%s is dropped for a loss of %d." % [rusher.name, absi(gain)])
		g.add_down()
		g.distance -= gain
	elif gain == 0 and g.down != 4:
		g.set_message(rusher.name + " is stuffed at the line of scrimmage for no gain!")
		g.add_down()
	elif g.yardline >= 100:
		rusher.rush_tds += 1
		g.events.score_td()
		g.set_message("%s breaks free! %d-yard rushing TOUCHDOWN!" % [rusher.name, tdn])
		td = true
	elif gain >= g.distance:
		g.set_message("%s runs for %d to the %s. FIRST DOWN!" % [rusher.name, gain, g.spot(g.yardline)])
		g.down = 1
		g.distance = 10 if 100 - g.yardline >= 10 else 100 - g.yardline
	elif g.down == 4:
		g.set_message(rusher.name + " is stopped short of the line to gain. Turnover on downs!")
		downs = true
	else:
		g.set_message("%s runs for %d to the %s." % [rusher.name, gain, g.spot(g.yardline)])
		g.add_down()
		g.distance -= gain
	rusher.rush_att += 1
	rusher.rush_yds += gain
	rusher.check_long(gain)
	if not td and not downs:
		g.add_message(g.st.tackler(play_name, gain, false))
	if not downs:
		g.gain_message(gain)
	else:
		# Credit the tackle to the defense before possession changes.
		g.add_message(g.st.tackler(play_name, gain, false))
		if g.yardline > 0:
			# Exactly one change of possession (at the 0 it's a safety instead).
			g.events.turnover()
			g.add_alert("TURNOVER ON DOWNS", Color.RED)
	if not td:
		g.events.check_fumbles(g.talent.fumble_chance(rusher), downs)
	g.tc.calculate_run_time(gain, modifier)


## A big run. Speed decides how often the back can't be caught (about 3% for an average
## starter, up to ~6% for the fastest backs).
func explosive_run(min_yds: int, rusher: Player = null) -> void:
	var r: int = g.rand(1, 100)
	var remaining: int = 100 - g.yardline
	var breakaway := 97
	if rusher != null:
		breakaway = clampi(97 - roundi((rusher.r("SPD") - 88) * 0.35), 93, 99)
	if r <= 85:
		g.add_yards(g.rand(min_yds, mini(min_yds + 12, remaining)))
	elif r <= breakaway:
		g.add_yards(g.rand(min_yds + 5, mini(min_yds + 30, remaining)))
	else:
		g.add_yards(remaining)


## The ball carrier (the QB keeps it on read options via the carrier override).
func target_rusher(pos: String) -> Player:
	if g.carrier_override != "":
		pos = g.carrier_override
	var ro: Roster = g.offense_roster()
	var r: int = g.rand(1, 100)
	if pos == "RB":
		return ro.rb(1 if r < 70 else (2 if r < 95 else 3))
	if pos == "WR":
		var depth := 1 if r < 20 else (2 if r < 40 else (3 if r < 80 else (4 if r < 90 else (5 if r < 96 else 6))))
		return ro.wr(depth)
	return ro.qb(1)
