class_name Kicking
extends RefCounted
## Kickoffs (deep, onside, squib, safety kick), punts, field goals and extra points.

var g  # Game
var _muff := false
var _return_bonus := 0
var _punter: Player
var _pr: Player


func _init(game) -> void:
	g = game


static func _yard_str(yl: int) -> String:
	if yl == 50:
		return "50"
	return "own " + str(yl) if yl < 50 else "opponent's " + str(100 - yl)


# ---------------------------------------------------------------- kickoffs

## Deep kickoff. Against the hands team, returns are shorter and can't go the distance.
func kickoff_return(hands_team: bool = false) -> void:
	var k: Player = g.st.kicker()
	g.events.turnover()
	var kr: Player = g.st.kick_returner()
	var r: int = g.rand(1, 100)
	if hands_team and r >= 90:
		r = g.rand(50, 89)
	# Ball fielded between -2 (2 yards deep) and the 5 yard line.
	var loc: int = g.rand(-2, 5)
	# A big leg kicks more touchbacks; a dangerous returner breaks more long ones.
	var touchback := clampi(50 + (k.r("KPW") - 96) * 3, 30, 65)
	var quality := kr.returner() - 88.0
	var house := clampi(97 - roundi(quality / 3.0), 94, 99)
	g.rec.kind = "kickoff"
	g.rec.returner = kr
	if r < touchback:
		g.rec.touchback = true
		g.rec.end_abs = 75
		g.yardline = 25
		g.set_message(k.name + " kicks into the endzone for a Touchback.")
		g.add_alert("Touchback", Color.ORANGE)
		return
	kr.kr_att += 1
	var ret: int
	if r < 80:
		ret = g.rand(15, 30)
	elif r < 90:
		ret = g.rand(30, 40)
	elif r < house:
		ret = g.rand(40, (100 - loc) - 10)
	else:
		ret = 100 - loc
	if ret < 100 - loc:
		ret = clampi(ret + roundi(quality / 3.0), 5, 100 - loc - 1)
	if hands_team:
		ret = maxi(5, ret - g.rand(5, 9))
	var final_yard := loc + ret
	# Spots for the play view, in the kicking team's frame.
	g.rec.land_abs = 100 - loc
	g.rec.end_abs = maxi(0, 100 - final_yard)
	g.rec.td = final_yard >= 100
	if final_yard >= 100:
		g.yardline = 100
		kr.kr_td += 1
		g.events.score_td()
		g.set_pat(true)
		kr.check_long_kr(ret)
		kr.kr_yds += ret
		g.tc.kick_return_time(ret)
		var where := (k.name + " kicks it to the " + str(loc) + " yard line") if loc >= 0 \
				else (k.name + " kicks it " + str(absi(loc)) + " yards deep in the endzone")
		g.set_message(where + " and " + kr.name + " returns it " + str(ret) + " yards for a TOUCHDOWN!")
		return
	g.yardline = final_yard
	kr.check_long_kr(ret)
	kr.kr_yds += ret
	g.add_return_message(ret, 28, 21, true)
	g.tc.kick_return_time(ret)
	if loc >= 0:
		g.set_message("%s kicks it to the %d. %s brings it back %d yards to the %s." % [k.name, loc, kr.name, ret, g.spot(g.yardline)])
	else:
		g.set_message("%s kicks it %d yards deep. %s takes it out to the %s." % [k.name, absi(loc), kr.name, g.spot(g.yardline)])
	# After the message, so a fumble is reported instead of being overwritten.
	g.events.check_fumbles(_return_fumble(kr), false)


## Onside kick. Recovery odds depend on whether the receiving team expected it.
func onside_kick(hands_team: bool, from_yard: int) -> void:
	var k: Player = g.st.kicker()
	var spot: int = from_yard + g.rand(10, 13)
	var recover := 7 if hands_team else 25
	g.clock.change_game_seconds(g.rand(2, 4) * 60)
	g.down = 1
	g.distance = 10
	g.yardline = spot
	g.rec.kind = "onside"
	g.rec.land_abs = spot
	g.rec.end_abs = spot
	g.rec.kick_recovers = false
	if g.rand(1, 100) <= recover:
		g.rec.kick_recovers = true
		g.set_message(k.name + " pops up the onside kick... and the kicking team RECOVERS at the " + _yard_str(spot) + "!")
		g.add_alert("ONSIDE RECOVERED!", Color.GREEN)
	else:
		g.events.turnover()
		g.set_message(k.name + " tries the onside kick, but it's recovered by the receiving team" \
				+ ("'s hands team" if hands_team else "") + " at the " + _yard_str(g.yardline) + ".")
		g.add_alert("HANDS TEAM RECOVERS" if hands_team else "ONSIDE FAILS", Color.ORANGE)
	g.clock.stop_clock()


## Squib kick: low line drive. No touchback and no big return, but good field position for the offense.
func squib_kick(hands_team: bool) -> void:
	var k: Player = g.st.kicker()
	g.events.turnover()
	var kr: Player = g.st.kick_returner()
	var fielded: int = g.rand(15, 28)
	var ret: int = g.rand(1, 8) if hands_team else g.rand(3, 13)
	kr.kr_att += 1
	kr.kr_yds += ret
	kr.check_long_kr(ret)
	g.yardline = fielded + ret
	g.rec.kind = "squib"
	g.rec.returner = kr
	g.rec.land_abs = 100 - fielded
	g.rec.end_abs = 100 - g.yardline
	g.tc.kick_return_time(ret)
	g.set_message("%s squibs it. %s picks it up at the %d and returns it %d yards to the %s." % [k.name, kr.name, fielded, ret, _yard_str(g.yardline)])
	g.add_return_message(ret, 12, 4, false)
	g.events.check_fumbles(_return_fumble(kr) * 0.5, false)
	g.down = 1
	g.distance = 10


## Free kick after a safety (punted from the 20).
func safety_kick() -> void:
	var k: Player = g.st.punter()
	g.events.turnover()
	var spr: Player = g.st.kick_returner()
	g.yardline = g.rand(25, 35)
	var og: int = g.yardline
	var td := false
	g.rec.kind = "safety_kick"
	g.rec.returner = spr
	g.rec.land_abs = 100 - og
	var r: int = g.rand(1, 100)
	if r < 60:
		g.add_yards(g.rand(10, 25))
	elif r < 90:
		g.add_yards(g.rand(25, 35))
	elif r < 97:
		g.add_yards(g.rand(35, 54))
	else:
		td = true
		g.events.score_td()
		g.yardline = 100
		g.set_message("%s kicks it to the %d yard line to %s who returns for a Touchdown of %d yards!" % [k.name, og, spr.name, 100 - og])
		g.set_pat(true)
		spr.kr_att += 1
		spr.check_long_kr(100 - og)
		spr.kr_yds += 100 - og
		spr.kr_td += 1
		g.tc.kick_return_time(100 - og)
	g.rec.td = td
	g.rec.end_abs = 100 - g.yardline
	if not td:
		var ret: int = g.yardline - og
		g.set_message("%s punts the safety kick to %s at the %d, returned %d yards to the %s." % [k.name, spr.name, og, ret, g.spot(g.yardline)])
		spr.kr_att += 1
		spr.check_long_kr(ret)
		spr.kr_yds += ret
		g.tc.kick_return_time(ret)
		g.add_return_message(ret, 20, 0, false)
		g.events.check_fumbles(_return_fumble(spr), false)
	g.down = 1
	g.distance = 10


## Chance (percent) a kick returner loses the ball.
func _return_fumble(returner: Player) -> float:
	if g.fumble_changer > 0:
		return float(g.fumble_changer)
	return clampf(0.5 + (90 - returner.r("CAR")) * 0.06, 0.4, 3.0)


# ---------------------------------------------------------------- punts

func punt() -> void:
	var p: int = randi_range(1, 100)
	_punter = g.st.punter()
	var init_yd: int = g.yardline
	_punter.punts += 1
	g.rec.kind = "punt"
	var d: DefensiveCall = g.defense_call
	if d != null and d.id == "PUNT_BLOCK" and g.rand(1, 100) <= 9:
		g.rec.result = "block"
		g.clock.stop_clock()
		g.set_message(_punter.name + "'s punt is BLOCKED! The defense recovers.")
		g.add_alert("PUNT BLOCKED!", Color.RED)
		g.add_yards(-g.rand(6, 12))
		g.rec.end_abs = g.yardline
		var in_endzone: bool = g.yardline <= 0
		g.events.turnover()
		if in_endzone:
			g.yardline = 100
			g.add_message("Recovered in the end zone for a TOUCHDOWN!")
			g.events.score_td()
		return
	# Leg strength adds distance; accuracy keeps short punts out of the end zone.
	var leg := roundi((_punter.r("KPW") - 94) / 2.0)
	if g.yardline <= 30:
		g.add_yards(leg)
		if p < 5: g.add_yards(g.rand(25, 39))
		elif p < 20: g.add_yards(g.rand(40, 47))
		elif p < 70: g.add_yards(g.rand(48, 60))
		else: g.add_yards(g.rand(61, 70))
	elif g.yardline <= 50:
		g.add_yards(leg)
		if p < 10: g.add_yards(g.rand(20, 34))
		elif p < 30: g.add_yards(g.rand(35, 43))
		elif p < 80: g.add_yards(g.rand(44, 55))
		else: g.add_yards(g.rand(56, 65))
	else:
		p += roundi((_punter.r("KAC") - 82) / 2.0)
		if p < 15: g.yardline = 100
		elif p < 40: g.yardline = g.rand(95, 99)
		elif p < 65: g.yardline = g.rand(90, 95)
		elif p < 90: g.yardline = g.rand(80, 90)
		else: g.yardline = g.rand(65, 80)
	var dist: int = g.yardline - init_yd
	g.rec.land_abs = g.yardline
	g.set_message(_punter.name + " punts it " + str(dist) + " yards.")
	g.events.turnover()
	_punt_return(dist, init_yd)
	g.rec.returner = _pr
	g.rec.end_abs = g.yardline if _muff else 100 - g.yardline
	if not g.rec.has("result"):
		g.rec.result = "tb"


func _punt_return(punt_dist: int, init_yd: int) -> void:
	_pr = g.st.punt_returner()
	_muff = false
	var r: int = randi_range(1, 100)
	var call: DefensiveCall = g.defense_call
	var return_unit := call != null and call.id == "PUNT_RETURN"
	_return_bonus = g.rand(3, 7) if return_unit else (0 if call == null else -g.rand(2, 5))
	_return_bonus += roundi((_pr.returner() - 88.0) / 3.0)
	if g.yardline > 0 and g.yardline >= 10:
		if return_unit and g.rand(1, 100) <= 35:
			_return(3, 10, 11, 20, 21, 40, punt_dist)
			_finish()
			return
		if call != null and not return_unit and g.rand(1, 100) <= 30:
			_fair_catch(punt_dist)
			_finish()
			return
	if g.yardline > 0:
		_punter.punt_yds += punt_dist
		_punter.check_long_punt(punt_dist)
	if g.yardline <= 0:
		_leave(punt_dist)
		_punter.punt_yds += 100 - init_yd
		_punter.check_long_punt(100 - init_yd)
		_punter.punt_tb += 1
		g.yardline = 20
	elif g.yardline < 10 and punt_dist < 50:
		if r < 75: _fair_catch(punt_dist)
		elif r < 95: _leave(punt_dist)
		else: _return(0, 5, 6, 12, 13, 20, punt_dist)
	elif punt_dist < 35:
		if r < 70: _leave(punt_dist)
		elif r < 95: _return(5, 15, 16, 25, 26, 45, punt_dist)
		else: _fair_catch(punt_dist)
	elif punt_dist < 45:
		if r < 45: _fair_catch(punt_dist)
		elif r < 90: _leave(punt_dist)
		else: _return(0, 7, 8, 15, 16, 25, punt_dist)
	elif punt_dist < 55:
		if r < 40: _fair_catch(punt_dist)
		elif r < 50: _leave(punt_dist)
		else: _return(3, 10, 11, 20, 21, 35, punt_dist)
	else:
		if r < 5: _fair_catch(punt_dist)
		elif r < 30: _leave(punt_dist)
		else: _return(5, 12, 13, 25, 26, 50, punt_dist)
	_finish()


## Inside-the-20 stat for the punter, once the return is over.
func _finish() -> void:
	if _muff:
		if g.yardline > 80:
			_punter.punt_in20 += 1
	elif g.yardline < 20:
		_punter.punt_in20 += 1


func _try_muff(chance: float) -> void:
	if g.rand_double(1, 100) <= chance:
		g.events.turnover()
		g.rec.result = "muff"
		g.add_message(_pr.name + " MUFFS it, and the kicking team recovers!")
		g.add_alert("MUFFED!", Color.RED)
		_muff = true


func _fair_catch(punt_dist: int) -> void:
	_try_muff(2)
	if _muff:
		return
	g.rec.result = "fair"
	g.tc.punt_hangtime(punt_dist, "fairCatch")
	g.add_message(_pr.name + " calls for a fair catch at the " + g.spot(g.yardline) + ".")
	g.add_alert("Fair Catch", Color.ORANGE)


func _leave(punt_dist: int) -> void:
	g.tc.punt_hangtime(punt_dist, "leave")
	g.rec.result = "leave" if g.yardline > 0 else "tb"
	if g.yardline > 0:
		g.add_message(_pr.name + " lets it bounce. Downed at the " + g.spot(g.yardline) + ".")
		g.add_alert("No Return", Color.ORANGE)
	else:
		g.add_message("It bounces into the end zone for a touchback (net " + str(punt_dist - 20) + ").")
		g.add_alert("Touchback", Color.ORANGE)


func _return(s1: int, e1: int, s2: int, e2: int, s3: int, e3: int, punt_dist: int) -> void:
	g.tc.punt_hangtime(punt_dist, "return")
	_try_muff(2)
	if _muff:
		return
	_pr.pr_att += 1
	g.rec.result = "return"
	var r: int = g.rand(1, 100)
	var caught_at: int = g.yardline
	var ret := 0
	if r < 50: ret += g.rand(s1, e1)
	elif r < 80: ret += g.rand(s2, e2)
	elif r < 99: ret += g.rand(s3, e3)
	else: ret += 100 - caught_at
	ret = maxi(0, ret + _return_bonus)
	var yds := mini(100 - caught_at, ret)
	g.add_yards(yds)
	g.tc.punt_return_time(yds)
	var intro: String = " " + _pr.name + " catches it at the " + g.spot(caught_at)
	if g.yardline >= 100:
		var td_yds := yds if caught_at <= 50 else 100 - caught_at
		g.rec.td = true
		g.add_message(intro + " and takes it " + str(td_yds) + " yards for a TOUCHDOWN!")
		g.events.score_td()
		_pr.pr_td += 1
		_pr.pr_yds += td_yds
		_pr.check_long_pr(td_yds)
	else:
		g.add_message(intro + " and returns it " + str(yds) + " to the " + g.spot(g.yardline) + ".")
		_pr.pr_yds += yds
		_pr.check_long_pr(yds)
		g.add_return_message(yds, 10, 0, false)


# ---------------------------------------------------------------- field goals / PAT

## Chance (0..1) that this kicker makes a kick of `dist` yards. Kick power sets his range,
## accuracy his ceiling: an average NFL kicker (KPW 96, KAC 87) makes ~94% from 40,
## ~78% from 50 and ~35% from 60.
static func fg_chance(kicker: Player, dist: int) -> float:
	var kpw := kicker.r("KPW") if kicker != null else 90
	var kac := kicker.r("KAC") if kicker != null else 80
	var cap := clampf(0.97 + (kac - 87) * 0.002, 0.9, 0.995)
	var d50 := 57.0 + (kpw - 96) * 0.6 + (kac - 87) * 0.3
	return cap / (1.0 + exp((dist - d50) / 5.0))


func field_goal() -> void:
	var kicker: Player = g.st.kicker()
	kicker.fg_att += 1
	var r := randf()
	g.clock.change_game_seconds(3 * 60)
	# FG Block: the defense sells out to get a hand on it.
	var block_unit: bool = g.defense_call != null and g.defense_call.id == "FG_BLOCK"
	var block_chance := 9 if block_unit else 1
	var yl: int = g.yardline
	g.rec.kind = "fg"
	if yl >= 47 and g.rand(1, 100) <= block_chance:
		g.rec.blocked = true
		g.clock.stop_clock()
		g.set_message("%s's %d-yard try is BLOCKED!" % [kicker.name, 100 - yl + 17])
		g.add_alert("FIELD GOAL BLOCKED!", Color.RED)
		# Defense takes over where the ball was kicked from (7 yards behind the line).
		g.add_yards(-7)
		g.events.turnover()
		return
	var chance := fg_chance(kicker, 100 - yl + 17)
	if block_unit:
		chance -= 0.03   # hurried kick
	g.rec.good = r < chance
	if r < chance:
		_score_fg(kicker)
	else:
		_fg_miss(kicker)


func _fg_miss(kicker: Player) -> void:
	g.clock.stop_clock()
	var length: int = 100 - g.yardline + 17
	g.set_message("%s kicks it from %d yards, and it is NO GOOD!" % [kicker.name, length])
	if length > 99:
		g.yardline = 1
	elif length > 29:
		g.add_yards(-7)
	else:
		g.yardline = 80
	g.events.turnover()
	g.add_alert("Kick is NO GOOD", Color.RED)


func _score_fg(kicker: Player) -> void:
	g.clock.stop_clock()
	kicker.fg_made += 1
	var dist: int = 100 - g.yardline + 17
	if dist > kicker.long_fg:
		kicker.long_fg = dist
	g.set_message("%s kicks it from %d yards, and it is GOOD!" % [kicker.name, dist])
	if g.player_ball:
		g.player_score += 3
	if g.cpu_ball:
		g.cpu_score += 3
	g.set_trigger_kickoff(true)
	g.add_alert("Kick is GOOD", Color.GREEN)
	g.yardline = 35


func extra_point() -> void:
	var kicker: Player = g.st.kicker()
	kicker.xp_att += 1
	g.rec.kind = "xp"
	g.rec.good = false
	if randf() < fg_chance(kicker, 33):
		g.rec.good = true
		kicker.xp_made += 1
		g.set_message("The extra point is good!")
		g.add_alert("Extra Point is good", Color.GREEN)
		if g.player_ball:
			g.player_score += 1
		if g.cpu_ball:
			g.cpu_score += 1
	else:
		g.add_alert("Extra Point is no good", Color.RED)
		g.set_message("The extra point is NO GOOD!")
	g.yardline = 35
	g.set_pat(false)
	g.set_trigger_kickoff(true)
