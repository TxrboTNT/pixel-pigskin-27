class_name StatTrackers
extends RefCounted
## Picks which player gets credit for targets, tackles, sacks and kicks.

const MAX_REROLLS := 50

var g  # Game


func _init(game) -> void:
	g = game


## Picks from `list` with depth-chart weights scaled by how good each player is at the
## job (rating 75 = 1x, 85 = ~1.7x, 65 = ~0.55x).
func _weighted(list: Array, depth_w: Array, rating: Callable) -> Player:
	var n := mini(list.size(), depth_w.size())
	if n == 0:
		return null
	var w := []
	var total := 0.0
	for i in n:
		var q := pow(maxf(30.0, rating.call(list[i])) / 75.0, 4.0)
		w.append(depth_w[i] * q)
		total += depth_w[i] * q
	var roll := randf() * total
	for i in n:
		roll -= w[i]
		if roll <= 0:
			return list[i]
	return list[n - 1]


## Target share by depth among the receivers on the field.
const WR_SHARE := [40.0, 30.0, 22.0, 12.0, 8.0]
const TE_SHARE := [75.0, 22.0, 10.0]
const RB_SHARE := [62.0, 30.0, 8.0]


## A pass target / ball carrier of the offense at this position ("WR", "TE", else RB):
## one of the players the personnel grouping put on the field, better receivers more often.
func target(pos: String) -> Player:
	var ro: Roster = g.offense_roster()
	var pers: Personnel = g.current_off_play.formation.personnel if g.current_off_play != null else null
	var n_wr := pers.receivers() if pers != null else 3
	var n_te := pers.tight_ends if pers != null else 1
	if pos == "TE" and (n_te == 0 or ro.tes.is_empty()):
		pos = "WR"
	elif pos == "WR" and (n_wr == 0 or ro.wrs.is_empty()):
		pos = "TE"
	var catcher := func(p: Player) -> float: return (p.route(1) + p.hands()) / 2.0
	var pl: Player = null
	match pos:
		"WR": pl = _weighted(ro.wrs, WR_SHARE.slice(0, maxi(1, n_wr)), catcher)
		"TE": pl = _weighted(ro.tes, TE_SHARE.slice(0, maxi(1, n_te)), catcher)
		_: pl = _weighted(ro.rbs, RB_SHARE, func(p: Player) -> float: return (p.hands() + p.yac()) / 2.0)
	return pl if pl != null else ro.rb(1)


const CB_DEPTH := [45.0, 30.0, 15.0, 10.0]
const FRONT_DEPTH := [60.0, 30.0, 6.0, 4.0]
const FS_DEPTH := [90.0, 10.0]


## A defender at this position. is_pick: called after the interception already flipped
## possession. kind ("tackle", "sack", "pick") decides which rating gets the credit.
func defensive_player(pos: String, is_pick: bool, kind: String = "tackle") -> Player:
	var player: Roster = g.player_roster if is_pick else g.cpu_roster
	var cpu: Roster = g.cpu_roster if is_pick else g.player_roster
	var ro: Roster = player if g.player_ball else cpu
	var rating: Callable
	match kind:
		"sack": rating = func(p: Player) -> float: return p.pass_rush()
		"pick": rating = func(p: Player) -> float: return p.ball_skills()
		_: rating = func(p: Player) -> float: return p.tackling()
	var pl: Player = null
	match pos:
		"CB": pl = _weighted(ro.cbs, CB_DEPTH, rating)
		"DE": pl = _weighted(ro.des, FRONT_DEPTH, rating)
		"DT": pl = _weighted(ro.dts, FRONT_DEPTH, rating)
		"LB": pl = _weighted(ro.lbs, FRONT_DEPTH, rating)
		"FS": pl = _weighted(ro.fs_list, FS_DEPTH, rating)
		_: pl = ro.ss(1)
	if pl == null:
		pl = ro.ss(1) if ro.ss(1) != null else ro.all_players[0]
	return pl


## Weighted position pick from ["LB", 35, "CB", 18, ...].
func pick_pos(spec: Array) -> String:
	var total := 0
	for i in range(1, spec.size(), 2):
		total += spec[i]
	var roll: int = g.rand(1, total)
	var acc := 0
	for i in range(0, spec.size(), 2):
		acc += spec[i + 1]
		if roll <= acc:
			return spec[i]
	return spec[spec.size() - 2]


func _tackler_position(play_name: String, gain: int, is_pass: bool) -> String:
	return g.pass_engine.tackler_pos(play_name, gain) if is_pass else g.run_engine.tackler_pos(play_name, gain)


## Credits the tackle(s) and returns the play-by-play line.
func tackler(play_name: String, gain: int, is_pass: bool) -> String:
	var kind := type_of_tackle(gain)
	var t1 := defensive_player(_tackler_position(play_name, gain, is_pass), false)
	var t2 := defensive_player(_tackler_position(play_name, gain, is_pass), false)
	var i := 0
	while i < MAX_REROLLS and t1.name == t2.name:
		t2 = defensive_player(_tackler_position(play_name, gain, is_pass), false)
		i += 1
	if t1.name == t2.name:
		kind = 1   # couldn't find a second player: solo tackle
	if g.rec.has("kind") and g.rec.tackler == null:
		g.rec.tackler = t1
	if gain < 0:
		t1.tfls += 1
		t1.solo_tackles += 1
		if kind == 1:
			return t1.name + " with the TFL!"
		t2.assist_tackles += 1
		return t1.name + " with the TFL assisted by " + t2.name + "!"
	if kind == 1:
		t1.solo_tackles += 1
		return t1.name + " with the tackle!"
	elif kind == 2:
		t1.assist_tackles += 1
		t2.assist_tackles += 1
		return t1.name + " and " + t2.name + " with the tackle!"
	t1.solo_tackles += 1
	t2.assist_tackles += 1
	return t1.name + " with the tackle helped by " + t2.name


func type_of_tackle(gain: int) -> int:
	var r: int = g.rand(1, 100)
	if gain < 0:
		return 1 if r <= 85 else 2
	elif gain <= 5:
		return 1 if r <= 40 else (2 if r <= 80 else 3)
	elif gain <= 10:
		return 1 if r <= 60 else (2 if r <= 85 else 3)
	elif gain <= 25:
		return 1 if r <= 75 else 3
	return 1 if r <= 90 else 3


func track_sack() -> void:
	var s1 := defensive_player(_sacker_pos(), false, "sack")
	var s2 := defensive_player(_sacker_pos(), false, "sack")
	if g.rec.has("kind"):
		g.rec.sacker = s1
	if g.rand(1, 100) <= 75:
		s1.sacks += 1.0
		s1.solo_tackles += 1
		g.add_message(" " + s1.name + " with the Sack!")
		return
	var i := 0
	while i < MAX_REROLLS and s1.name == s2.name:
		s2 = defensive_player(_sacker_pos(), false, "sack")
		i += 1
	if s1.name == s2.name:
		s1.sacks += 1.0
		s1.solo_tackles += 1
		g.add_message(" " + s1.name + " with the Sack!")
		return
	s1.sacks += 0.5
	s1.solo_tackles += 1
	s2.sacks += 0.5
	s2.solo_tackles += 1
	g.add_message(" " + s1.name + " and " + s2.name + " combine for the Sack!")


func _sacker_pos() -> String:
	return pick_pos(["DE", 56, "DT", 20, "LB", 10, "CB", 5, "SS", 5, "FS", 4])


func kicker() -> Player:
	return g.offense_roster().k


func punter() -> Player:
	return g.offense_roster().p


func kick_returner() -> Player:
	return g.offense_roster().kr


func punt_returner() -> Player:
	return g.offense_roster().pr
