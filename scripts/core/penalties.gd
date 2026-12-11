class_name Penalties
extends RefCounted
## Flags. Pre-snap fouls (false start, offside, encroachment, neutral zone infraction) are dead
## balls, enforced on the spot: no play. Fouls during a play are rolled from what happened in it
## (a lineman who got beat holds, a corner in a contested catch interferes, a rusher arriving
## late hits the passer...), and the team that didn't foul chooses: ACCEPT (the play is wiped
## and the yards enforced, NFL style: from the previous spot, the spot of the foul, or the end
## of the run; half the distance to the goal; automatic first downs; loss of down) or DECLINE
## (the play stands). A CPU side chooses by field position; a human gets the choice on screen.
##
## A foul: {id, name, off: fouled by the team that had the ball at the snap, player (Player),
## yards, enforce ("previous" | "spot" | "end"), spot (yards past the line, for spot fouls),
## auto_first, loss_of_down, kick (kick play), decidable}.

var g  # Game

const STAT_FIELDS := ["completions", "attempts", "pass_yds", "pass_tds", "ints_thrown", "sacks_taken", "sack_yds_lost",
		"rush_att", "rush_yds", "rush_tds", "longest_rush", "catches", "rec_yds", "rec_tds", "targets", "longest_catch",
		"solo_tackles", "assist_tackles", "sacks", "ints", "pick_six", "int_return_yds", "tfls",
		"fg_made", "fg_att", "long_fg", "xp_made", "xp_att", "punts", "punt_yds", "punt_tb", "punt_in20", "longest_punt",
		"kr_att", "kr_yds", "kr_long", "kr_td", "pr_att", "pr_yds", "pr_long", "pr_td"]
const STATE_FIELDS := ["yardline", "down", "distance", "player_ball", "cpu_ball", "player_score", "cpu_score",
		"trigger_kickoff", "pat", "play_filter", "safety_kickoff"]

## How often (per snap) and what they cost. Live-play chances are scaled by what happened.
const PRE_SNAP := {
	"FALSE_START": ["False start", true, 5, 0.017],
	"OFFSIDE": ["Offside", false, 5, 0.0035],
	"ENCROACHMENT": ["Encroachment", false, 5, 0.0012],
	"NEUTRAL_ZONE": ["Neutral zone infraction", false, 5, 0.002],
}

var rng := RandomNumberGenerator.new()
## Tests / screenshots: the next snap draws this foul (a PRE_SNAP id, "HOLDING", "DPI", ...).
var force := ""


func _init(game) -> void:
	g = game
	rng.randomize()


static func _foul(id: String, name: String, off: bool, pl: Player, yards: int, enforce := "previous") -> Dictionary:
	return {id = id, name = name, off = off, player = pl, yards = yards, enforce = enforce, spot = 0.0,
			auto_first = false, loss_of_down = false, kick = false, decidable = true}


static func _pl(a) -> Player:
	return a.player if a is SimAgent else null


func _pick(list: Array) -> SimAgent:
	var l := list.filter(func(a): return a != null and a.player != null)
	return l[rng.randi_range(0, l.size() - 1)] if not l.is_empty() else null


# ================================================================ pre-snap

## A dead-ball foul before the snap (or {}): enforced at once, no play.
func roll_presnap() -> Dictionary:
	if g.play_filter != "ALL" or g.trigger_kickoff or g.pat:
		return {}
	var mult := 1.4 if g.clock.quarter >= 4 and absi(g.player_score - g.cpu_score) <= 8 else 1.0      # nerves
	var forced := force if PRE_SNAP.has(force) else ""
	if forced != "":
		force = ""
	for id in PRE_SNAP:
		var spec: Array = PRE_SNAP[id]
		if (forced == "" and rng.randf() < float(spec[3]) * mult) or forced == id:
			var ro: Roster = g.offense_roster() if spec[1] else g.defense_roster()
			var pool: Array = (ro.group("OL").slice(0, 5) + ro.group("TE").slice(0, 1) + ro.group("WR").slice(0, 3)) if spec[1] \
					else (ro.group("DE").slice(0, 2) + ro.group("DT").slice(0, 2) + ro.group("LB").slice(0, 2))
			var pl: Player = pool[rng.randi_range(0, pool.size() - 1)] if not pool.is_empty() else null
			var f := _foul(id, spec[0], spec[1], pl, spec[2])
			f.decidable = false
			return f
	return {}


# ================================================================ during the play

## Fouls on a scrimmage snap, from how it went. Returns {} or a foul (offsetting fouls come
## back as one with id "OFFSETTING").
func roll_scrimmage(sim: PlaySim) -> Dictionary:
	if g.play_filter == "TWO POINT":
		return {}
	var r := sim.result
	var ev: Array = r.get("events", [])
	var how: String = r.get("how", "")
	var types := {}
	for e in ev:
		types[e.type] = types.get(e.type, 0) + 1
	var passing: bool = types.has("throw") or how == "incomplete" or how == "sack" or not sim.is_run
	var throw_ev := {}
	for e in ev:
		if e.type == "throw":
			throw_ev = e
	var press: float = throw_ev.get("press", 0.0)
	var target = r.get("target")
	var contested := false
	var catch_ev := {}
	for e in ev:
		if e.type == "catch":
			catch_ev = e
	if catch_ev.get("dd", 9.0) < 1.3 or r.get("broken_up") != null:
		contested = true
	var air: float = throw_ev.get("air", 0.0)
	var ol := sim.offense.filter(func(a): return a.role == "OL")
	var off_f := {}
	var def_f := {}
	if force != "" and not PRE_SNAP.has(force):
		var fid := force
		force = ""
		match fid:
			"HOLDING":
				return _foul("HOLDING", "Holding", true, _pl(_pick(ol)), 10)
			"DPI":
				var dpi := _foul("DPI", "Defensive pass interference", false, _pl(_pick(sim.defense.filter(func(a): return a.role in ["CB", "S", "NB"]))), 0, "spot")
				dpi.spot = maxf(8.0, air)
				dpi.auto_first = true
				return dpi
			"ROUGHING_PASSER":
				var rp := _foul("ROUGHING_PASSER", "Roughing the passer", false, _pl(_pick(sim.defense.filter(func(a): return a.role == "DL"))), 15)
				rp.auto_first = true
				return rp
	# ---- offense ----
	var beaten := []
	for e in ev:
		if e.type == "beat" and e.get("blocker") is SimAgent:
			beaten.append(e.blocker)
	var hold_p := (0.007 if passing else 0.01) + 0.012 * beaten.size()
	if rng.randf() < hold_p:
		var h: SimAgent = beaten[0] if not beaten.is_empty() else _pick(ol)
		off_f = _foul("HOLDING", "Holding", true, _pl(h), 10)
	elif passing and contested and air > 8.0 and rng.randf() < 0.05:
		off_f = _foul("OPI", "Offensive pass interference", true, _pl(target), 10)
	elif passing and r.get("thrown_away", false) and press > 0.55 and rng.randf() < 0.45:
		off_f = _foul("GROUNDING", "Intentional grounding", true, _pl(sim.qb), 10)
		off_f.loss_of_down = true
	elif rng.randf() < 0.004:
		off_f = _foul("ILLEGAL_FORMATION", "Illegal formation", true, _pl(_pick(sim.offense)), 5)
	elif passing and rng.randf() < 0.002:
		off_f = _foul("INELIGIBLE", "Ineligible man downfield", true, _pl(_pick(ol)), 5)
	elif not passing and rng.randf() < 0.004:
		off_f = _foul("BLOCK_IN_BACK", "Illegal block in the back", true, _pl(_pick(sim.offense)), 10)
	elif rng.randf() < 0.0015:
		off_f = _foul("UNNECESSARY_ROUGHNESS", "Unnecessary roughness", true, _pl(_pick(sim.offense)), 15)
	# ---- defense ----
	var tackler = r.get("tackler")
	var dbest = r.get("broken_up")
	if dbest == null and target is SimAgent:
		dbest = sim._nearest(target.pos, sim.defense)
	if passing and contested and air > 6.0 and rng.randf() < (0.11 if how == "incomplete" else 0.025):
		def_f = _foul("DPI", "Defensive pass interference", false, _pl(dbest), 0, "spot")
		def_f.spot = maxf(1.0, air)
		def_f.auto_first = true
	elif passing and rng.randf() < (0.016 if sim.call != null and sim.call.man else 0.006):
		def_f = _foul("DEF_HOLDING", "Defensive holding", false, _pl(_pick(sim.defense.filter(func(a): return a.role in ["CB", "NB", "S", "LB"]))), 5)
		def_f.auto_first = true
	elif passing and how != "sack" and press > 0.5 and rng.randf() < 0.035:
		var rusher := sim._nearest(sim.qb.pos if sim.qb != null else Vector2.ZERO, sim.defense.filter(func(a): return a.rusher))
		def_f = _foul("ROUGHING_PASSER", "Roughing the passer", false, _pl(rusher), 15)
		def_f.auto_first = true
	elif passing and rng.randf() < 0.003:
		def_f = _foul("ILLEGAL_CONTACT", "Illegal contact", false, _pl(_pick(sim.defense.filter(func(a): return a.role in ["CB", "NB", "S"]))), 5)
		def_f.auto_first = true
	elif tackler is SimAgent and how == "tackle" and rng.randf() < 0.0025:
		def_f = _foul("FACE_MASK", "Face mask", false, _pl(tackler), 15, "end")
		def_f.auto_first = true
	elif tackler is SimAgent and how == "tackle" and r.get("end_y", 0.0) > 8.0 and rng.randf() < 0.004:
		def_f = _foul("HORSE_COLLAR", "Horse collar tackle", false, _pl(tackler), 15, "end")
		def_f.auto_first = true
	elif rng.randf() < 0.003:
		def_f = _foul("ILLEGAL_HANDS", "Illegal use of hands", false, _pl(_pick(sim.defense.filter(func(a): return a.role == "DL"))), 5)
		def_f.auto_first = true
	elif how == "tackle" and rng.randf() < 0.002:
		def_f = _foul("UNNECESSARY_ROUGHNESS", "Unnecessary roughness", false, _pl(tackler) if tackler is SimAgent else _pl(_pick(sim.defense)), 15, "end")
		def_f.auto_first = true
	if not off_f.is_empty() and not def_f.is_empty():
		var o := _foul("OFFSETTING", "Offsetting penalties", true, null, 0)
		o.decidable = false
		o.both = [off_f, def_f]
		return o
	return off_f if not off_f.is_empty() else def_f


## Fouls on a punt: running into / roughing the kicker (by the return team; the punting team
## chooses), or a block in the back / holding on the return (always enforced, from where the
## return ended).
func roll_punt(sim: PlaySim) -> Dictionary:
	var r := rng.randf()
	var ret := sim.defense
	if r < 0.006:
		var f := _foul("RUNNING_INTO_KICKER", "Running into the kicker", false, _pl(_pick(ret)), 5)
		f.kick = true
		return f
	if r < 0.008:
		var f2 := _foul("ROUGHING_KICKER", "Roughing the kicker", false, _pl(_pick(ret)), 15)
		f2.kick = true
		f2.auto_first = true
		return f2
	return _return_foul(sim, ret, 0.025)


func roll_kickoff(sim: PlaySim) -> Dictionary:
	return _return_foul(sim, sim.defense, 0.025)


func _return_foul(_sim: PlaySim, ret: Array, p: float) -> Dictionary:
	if rng.randf() >= p:
		return {}
	var hold := rng.randf() < 0.35
	var f := _foul("RETURN_HOLDING" if hold else "RETURN_BLOCK_IN_BACK", "Holding" if hold else "Illegal block in the back", true, _pl(_pick(ret)), 10)
	f.kick = true
	f.decidable = false
	f.return_foul = true          # by the receiving team, after the change of possession
	return f


# ================================================================ enforcement

## The state after accepting, from the state before the snap (`b`) and after the play (`a`).
## Field positions are from the snap offense's side.
func accept_state(f: Dictionary, b: Dictionary, a: Dictionary) -> Dictionary:
	var s := b.duplicate()
	s.erase("stats")
	s.trigger_kickoff = false
	s.pat = false
	s.play_filter = "ALL"
	s.safety_kickoff = false
	var yl0: int = b.yardline
	var line_to_gain: int = yl0 + int(b.distance)
	if f.id == "OFFSETTING":
		return s
	var yards: int = f.yards
	if f.get("return_foul", false):
		# The receiving team (now on offense after the kick) loses 10 from where the return ended.
		var s2 := a.duplicate()
		s2.erase("stats")
		var pen := mini(yards, int(int(a.yardline) / 2.0))
		s2.yardline = int(a.yardline) - pen
		s2.distance = mini(10, 100 - int(s2.yardline))
		s2.down = 1
		return s2
	if f.off:
		var base := yl0
		var pen2 := mini(yards, int(base / 2.0))
		s.yardline = base - pen2
		s.down = int(b.down) + (1 if f.loss_of_down else 0)
		s.distance = line_to_gain - int(s.yardline)
		if int(s.down) > 4:
			# Loss of down on 4th: the ball goes over.
			s.player_ball = not b.player_ball
			s.cpu_ball = not b.cpu_ball
			s.yardline = 100 - int(s.yardline)
			s.down = 1
			s.distance = mini(10, 100 - int(s.yardline))
		return s
	# Defensive foul.
	var base2 := yl0
	if f.enforce == "spot":
		base2 = yl0 + int(round(f.spot))
		if base2 >= 100:
			s.yardline = 99           # interference in the end zone: ball at the 1
			s.down = 1
			s.distance = 1
			return s
		s.yardline = base2
	elif f.enforce == "end" and a.player_ball == b.player_ball and int(a.player_score) == int(b.player_score) \
			and int(a.cpu_score) == int(b.cpu_score) and not a.trigger_kickoff and not a.pat:
		base2 = int(a.yardline)
		s.yardline = base2 + mini(yards, int((100 - base2) / 2.0))
	else:
		s.yardline = base2 + mini(yards, int((100 - base2) / 2.0))
	if f.kick:
		# Against the return team on a punt: the punting team keeps it, 4th down replayed
		# (roughing: first down).
		if f.auto_first or int(s.yardline) >= line_to_gain:
			s.down = 1
			s.distance = mini(10, 100 - int(s.yardline))
		else:
			s.distance = line_to_gain - int(s.yardline)
		return s
	if f.auto_first or int(s.yardline) >= line_to_gain:
		s.down = 1
		s.distance = mini(10, 100 - int(s.yardline))
	else:
		s.distance = line_to_gain - int(s.yardline)
	return s


## How good a state is for the team that had the ball at the snap (`b`'s offense): points
## scored on the play plus a rough expected-points value of where the ball is.
static func value(s: Dictionary, b: Dictionary) -> float:
	var p1_off: bool = b.player_ball
	var pts := 0.0
	if p1_off:
		pts = (int(s.player_score) - int(b.player_score)) - (int(s.cpu_score) - int(b.cpu_score))
	else:
		pts = (int(s.cpu_score) - int(b.cpu_score)) - (int(s.player_score) - int(b.player_score))
	if s.trigger_kickoff or s.pat:
		return pts - 0.6 + (0.95 if s.pat else 0.0)
	var ep := -1.4 + 0.075 * int(s.yardline) - 0.04 * int(s.distance) - 0.45 * (int(s.down) - 1)
	if int(s.down) == 4:
		# 4th and more than a couple, out of field goal range: it's a punt.
		ep -= 0.6 if (int(s.distance) <= 2 or int(s.yardline) >= 63) else 1.6
	var same: bool = s.player_ball == b.player_ball
	return pts + (ep if same else -ep)


## Accept or decline for the team that didn't foul (true = accept).
static func best_choice(f: Dictionary, acc: Dictionary, dec: Dictionary, b: Dictionary) -> bool:
	var va := value(acc, b)
	var vd := value(dec, b)
	# The snap offense fouled: the defense wants the offense's value low.
	return va < vd if f.off else va > vd


## "2nd & 20 at KC 25", "Touchdown", "PHI ball, 1st & 10 at PHI 35".
static func describe(s: Dictionary, b: Dictionary, g) -> String:
	if s.pat and not b.pat:
		return "Touchdown stands"
	if s.trigger_kickoff and not b.trigger_kickoff:
		return "Score stands (kickoff next)"
	var off_team: Team = g.player_team if s.player_ball else g.cpu_team
	var def_team: Team = g.cpu_team if s.player_ball else g.player_team
	var yl: int = s.yardline
	var where := ("%s %d" % [off_team.abbr, yl]) if yl < 50 else ("%s %d" % [def_team.abbr, 100 - yl] if yl > 50 else "the 50")
	var dd: String = ["1st", "2nd", "3rd", "4th"][clampi(int(s.down), 1, 4) - 1] + " & " + ("Goal" if yl + int(s.distance) >= 100 else str(s.distance))
	var change := "" if s.player_ball == b.player_ball else off_team.abbr + " ball, "
	return "%s%s at %s" % [change, dd, where]


## "10 yards from the previous spot, repeat 2nd down" and the like.
static func terms(f: Dictionary, b: Dictionary) -> String:
	if f.id == "OFFSETTING":
		return "Offsetting fouls. Replay %s down" % ["1st", "2nd", "3rd", "4th"][clampi(int(b.down), 1, 4) - 1]
	if f.get("return_foul", false):
		return "10 yards from the end of the return"
	var t := ""
	if f.enforce == "spot":
		t = "Spot foul"
	elif f.enforce == "end":
		t = "%d yards, added to the end of the run" % f.yards
	else:
		t = "%d yards from the previous spot" % f.yards
	if f.auto_first:
		t += ", automatic first down"
	elif f.loss_of_down:
		t += ", loss of down"
	elif f.off or f.get("kick", false):
		t += ", repeat the down"
	return t


## "Holding, offense, #72 Tunsil".
static func call_text(f: Dictionary, g, b: Dictionary) -> String:
	if f.id == "OFFSETTING":
		return "Offsetting penalties: %s, %s" % [f.both[0].name, f.both[1].name]
	var p1_off: bool = b.player_ball
	var fouling: Team
	if f.get("return_foul", false):
		fouling = g.cpu_team if p1_off else g.player_team      # the receiving team
	else:
		fouling = (g.player_team if p1_off else g.cpu_team) if f.off else (g.cpu_team if p1_off else g.player_team)
	var side := "offense" if f.off else "defense"
	if f.get("kick", false):
		side = "receiving team"
	var who := ""
	if f.player != null:
		who = ", #%d %s" % [f.player.number, f.player.name.split(" ")[-1]]
	return "%s, %s %s%s" % [f.name, fouling.abbr, side, who]
