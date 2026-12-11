class_name CpuCoach
extends RefCounted
## The computer coach. It drives player 2's play selector with the same information a
## human would have: the situation, the personnel/unit the other team sends out, and
## (on harder levels) the human's run/pass tendencies so far. It never looks at the
## human's locked call.
##
## Offense: decides specials first (kneel, spike, end-of-half kicks, 4th down), then
## scores every play in the playbook by situational fit and by how it should fare
## against the defenses it expects, and picks one (softmax; difficulty sets how sharp).
## Defense: waits to see the offense's personnel, predicts run/pass, and picks the
## package + call that best counters the plays that personnel can run.

## skill: how much matchup edges count; temperature: softmax (lower = sharper);
## random: chance of an outright random call; tendency_prior: prior weight when
## blending in the human's tendencies (0 = ignores them).
const DIFFICULTIES := [
	{label = "ROOKIE", skill = 0.45, temperature = 1.4, random = 0.30, tendency_prior = 0.0},
	{label = "PRO", skill = 1.0, temperature = 0.75, random = 0.05, tendency_prior = 6.0},
	{label = "ALL-PRO", skill = 1.35, temperature = 0.45, random = 0.0, tendency_prior = 3.0},
]

enum Stage { IDLE, SHOWN, LOCKED }

var g  # Game
var me := Controls.P2
var _last_role := PlaySelector.Role.NONE
var _last_snap := -1
var _stage := Stage.IDLE
var _wait_ms := 0.0
var _planned: Option
var _responded_to := ""
var _seen_unit := ""
var _timeout_checked := false


## `side`: which player's selector this coach drives (player 2 normally; player 1 too while
## the game screen supersims).
func _init(game, side: int = Controls.P2) -> void:
	g = game
	me = side


func _my_timeouts() -> int:
	return g.cpu_timeouts if me == Controls.P2 else g.player_timeouts


func _their_timeouts() -> int:
	return g.player_timeouts if me == Controls.P2 else g.cpu_timeouts


func _my_ball() -> bool:
	return g.cpu_ball if me == Controls.P2 else g.player_ball


func _diff() -> Dictionary:
	return DIFFICULTIES[Session.difficulty]


func diff_info() -> Dictionary:
	return _diff()


## The CPU's offense needs to hurry (end of a half, not ahead).
func hurry() -> bool:
	return _end_of_half() and _seconds_left() < 120 and _lead() <= 0


## Pre-snap: how likely the human offense is to run, from the situation, the formation's
## personnel and (on harder levels) the human's tendencies.
func expected_run_rate(pers: Personnel) -> float:
	var p := _base_run_rate(-_lead())
	if pers != null:
		p = _combine(p, _run_share(pers), _run_share(null))
	if _diff().tendency_prior > 0:
		p = g.tendencies.run_rate(g.down, g.distance, p, _diff().tendency_prior)
	return clampf(p, 0.03, 0.95)


# ---------------------------------------------------------------- frame update

func update(delta_ms: float) -> void:
	var sel: PlaySelector = g.selector(me)
	var role := sel.role
	if role != _last_role or g.snap_count != _last_snap:
		_last_role = role
		_last_snap = g.snap_count
		_stage = Stage.IDLE
		_planned = null
		_responded_to = ""
		_seen_unit = ""
		_timeout_checked = false
		_wait_ms = _think(500, 1300)
	if sel.is_passive():
		return
	_wait_ms -= delta_ms
	_maybe_timeout(role)
	match role:
		PlaySelector.Role.OFFENSE:
			_update_offense(sel)
		PlaySelector.Role.DEFENSE:
			_update_defense(sel)
		PlaySelector.Role.KICKING, PlaySelector.Role.RECEIVING, PlaySelector.Role.PAT:
			if _stage == Stage.IDLE and _wait_ms <= 0:
				sel.ai_lock(_pick_by_code(sel, role))
				_stage = Stage.LOCKED


func _update_offense(sel: PlaySelector) -> void:
	if _stage == Stage.IDLE and _wait_ms <= 0:
		_planned = _pick_offense()
		if _planned.off_play != null:
			# Walk the personnel out first (the defense gets to see it), then call the play.
			sel.ai_show_formation(_planned.off_play.formation)
			_stage = Stage.SHOWN
			_wait_ms = _think(450, 1000)
		else:
			sel.ai_lock(_planned)
			_stage = Stage.LOCKED
	elif _stage == Stage.SHOWN and _wait_ms <= 0:
		sel.ai_lock(_planned)
		_stage = Stage.LOCKED


func _update_defense(sel: PlaySelector) -> void:
	var unit: String = g.shown_offense_unit()
	var human_locked: bool = g.selector(1 - me).is_locked()
	# The offense changed personnel after we subbed: re-sub (like a real sideline).
	if _stage == Stage.LOCKED and unit != "" and unit != _responded_to and not human_locked:
		sel.ai_unlock()
		_stage = Stage.IDLE
	if _stage != Stage.IDLE:
		return
	# Give ourselves a moment to "read" whatever just came onto the field.
	if unit != "" and unit != _seen_unit:
		_seen_unit = unit
		_wait_ms = maxf(_wait_ms, _think(400, 900))
	var clock_short: bool = g.clock.play_clock <= 5 * GameClock.UNITS_PER_SECOND
	if (unit == "" and not clock_short) or _wait_ms > 0:
		return
	sel.ai_lock(_pick_defense(unit))
	_responded_to = unit
	_stage = Stage.LOCKED


func _think(lo: int, hi: int) -> float:
	return lo + randi_range(0, maxi(1, hi - lo) - 1)


# ---------------------------------------------------------------- situation helpers (CPU's point of view)

func _quarter() -> int:
	return g.clock.quarter


func _seconds_left() -> int:
	return maxi(0, int(g.clock.game_seconds / float(GameClock.UNITS_PER_SECOND)))


## This coach's score minus the other team's.
func _lead() -> int:
	return (g.cpu_score - g.player_score) * (1 if me == Controls.P2 else -1)


func _end_of_half() -> bool:
	return _quarter() == 2 or _quarter() == 4


## Typical NFL run rate for a situation, from the OFFENSE's point of view.
func _base_run_rate(offense_lead: int) -> float:
	var down: int = g.down
	var dist: int = g.distance
	var yl: int = g.yardline
	var p: float
	if down == 1:
		p = 0.5
	elif down == 2:
		p = 0.6 if dist <= 3 else (0.45 if dist <= 7 else 0.33)
	else:
		p = 0.7 if dist <= 1 else (0.45 if dist <= 3 else (0.15 if dist <= 7 else 0.08))
	var q := _quarter()
	var secs := _seconds_left()
	if q >= 3 and offense_lead < -10: p -= 0.15
	if q == 4 and offense_lead > 0: p += 0.2
	if _end_of_half() and secs < 120 and offense_lead <= 0: p -= 0.3
	if yl + dist >= 100 and yl >= 95: p += 0.15
	return clampf(p, 0.05, 0.9)


# ---------------------------------------------------------------- offense

func _pick_offense() -> Option:
	var two_point: bool = g.play_filter == "TWO POINT"
	if not two_point:
		var special := _special_decision()
		if special != null:
			return special
	var hail_mary_time: bool = _end_of_half() and _seconds_left() <= 8 and g.yardline >= 40 and g.yardline < 70
	var p_run := _base_run_rate(_lead())
	if g.down == 4:
		p_run = 0.65 if g.distance <= 1 else 0.25
	if two_point:
		p_run = 0.4
	elif g.down != 4 and Session.difficulty != 0:
		# Pro and All-League lean on whichever side of their roster wins this matchup.
		p_run = 1.0 / (1.0 + exp(-(_logit(p_run) + 0.8 * g.talent.run_pass_lean())))
	var plays := []
	for p in OffensivePlaybook.all_plays():
		var hail: bool = p.concept == "HailMary"
		if hail != hail_mary_time:
			continue
		plays.append(p)
	var expected := []
	var expected_w := []
	_expected_defense(expected, expected_w)
	var n_run := 0
	var n_pass := 0
	for p in plays:
		if p.is_run(): n_run += 1
		else: n_pass += 1
	var scores := PackedFloat64Array()
	scores.resize(plays.size())
	for i in plays.size():
		var p: OffPlay = plays[i]
		var t := Matchup.type_of(p.concept)
		var share := p_run / maxi(1, n_run) if p.is_run() else (1 - p_run) / maxi(1, n_pass)
		var edge := 0.0
		for k in expected.size():
			var d: DefPlay = expected[k]
			var e := Matchup.edge_of(p.concept, d.call) + Matchup.personnel_edge(p.formation.personnel, d.formation.pkg, t)
			edge += expected_w[k] * clampi(e, -4, 4)
		scores[i] = log(maxf(1e-6, share)) + 0.55 * _fit(p, t) - 0.45 * _diff().skill * edge
	# Run or pass first: matchups may tilt the mix, but only so far from the situational
	# norm (a coach who runs 75% on 1st down is easy to read from the personnel).
	var probs := _softmax(scores)
	var run_mass := 0.0
	for i in plays.size():
		if plays[i].is_run():
			run_mass += probs[i]
	var run: bool
	if n_run == 0 or n_pass == 0:
		run = n_pass == 0
	else:
		run = randf() < clampf(run_mass, p_run - 0.15, p_run + 0.15)
	var idx := []
	for i in plays.size():
		if plays[i].is_run() == run:
			idx.append(i)
	var sub := PackedFloat64Array()
	for i in idx:
		sub.append(scores[i])
	return Option.of_off_play(plays[idx[_choose(sub)]])


## Kneel, spike, end-of-half kicks and 4th-down decisions. null = run a normal play.
func _special_decision() -> Option:
	var q := _quarter()
	var secs := _seconds_left()
	var down: int = g.down
	var dist: int = g.distance
	var yl: int = g.yardline
	var lead := _lead()
	var smart: bool = Session.difficulty != 0
	var fg_dist := 100 - yl + 17
	# Victory formation: the clock can be run out from here.
	if q >= 4 and lead > 0:
		var downs_left := 4 - down + 1
		var burn: int = downs_left * 40 - _their_timeouts() * 38
		if secs <= burn:
			return _special("QB KNEEL", Option.KNEEL)
	# Last-second field goal (end of the first half, or to tie/win at the end).
	if _end_of_half() and secs <= 6 and fg_dist <= 58 and (q == 2 or (lead >= -3 and lead <= 0)):
		return _special("FIELD GOAL", Option.FIELD_GOAL)
	# Spike to stop the clock with no timeouts left.
	if smart and _end_of_half() and g.clock.running and secs <= 24 and secs > 4 and down < 4 \
			and _my_timeouts() == 0 and (q == 2 or lead <= 0):
		return _special("QB SPIKE", Option.SPIKE)
	if down != 4:
		return null
	# ---- 4th down ----
	var fg_range := fg_dist <= 54
	if q == 4 and secs < 180 and lead < 0:
		if lead >= -3 and fg_range and (secs < 60 or dist > 3):
			return _special("FIELD GOAL", Option.FIELD_GOAL)
		return null   # go for it
	if fg_range:
		if dist <= 1 and yl >= 70 and randf() < (0.45 if smart else 0.2):
			return null
		return _special("FIELD GOAL", Option.FIELD_GOAL)
	if yl >= 45:
		var go := 0.0
		if dist <= 1: go = 0.7
		elif dist == 2: go = 0.45
		elif yl >= 58 and dist <= 4: go = 0.3
		if not smart:
			go *= 0.5
		if randf() < go:
			return null
		return _special("PUNT", Option.PUNT)
	if dist <= 1 and yl >= 30 and randf() < 0.25:
		return null
	return _special("PUNT", Option.PUNT)


static func _special(n: String, code: int) -> Option:
	return Option.of(Option.Kind.SPECIAL, n, "KICK", "", code)


## How well a play suits the down, distance, field position and clock.
func _fit(p: OffPlay, t: Matchup.Type) -> float:
	var dist: int = g.distance
	var down: int = g.down
	var yl: int = g.yardline
	var q := _quarter()
	var secs := _seconds_left()
	var lead: int = (1 if _my_ball() else -1) * _lead()   # from the offense's point of view
	# 1st & 10 is a neutral down: "long yardage" only matters from 2nd down on.
	var short_yds := dist <= 2
	var long_yds := dist >= 7 and (down >= 2 or dist >= 15)
	var red_zone := yl >= 80
	var goal_to_go := yl + dist >= 100 and yl >= 92
	var f := 0.0
	match t:
		Matchup.Type.INSIDE_RUN, Matchup.Type.OUTSIDE_RUN:
			if short_yds: f += 1.5
			if long_yds: f -= 1.5
			if long_yds and down >= 2 and (p.concept == "Draw" or p.concept == "QBDraw"): f += 2
			if goal_to_go and t == Matchup.Type.INSIDE_RUN: f += 1
		Matchup.Type.QB_RUN:
			f += 2 if dist <= 1 else -3
		Matchup.Type.SCREEN:
			f += 0.5 if long_yds else (-1.0 if short_yds else 0.0)
		Matchup.Type.QUICK:
			f += 1.0 if (short_yds or dist <= 6) else -0.8
		Matchup.Type.INTERMEDIATE:
			f += 1.5 if long_yds else (-0.5 if short_yds else 0.5)
		Matchup.Type.DEEP:
			f += (1.0 if long_yds else (-1.5 if short_yds else 0.0)) - (2.0 if red_zone else 0.0)
		Matchup.Type.PLAY_ACTION:
			f += 0.8 if down == 1 else (0.5 if (down == 2 and dist <= 5) else (-1.0 if long_yds else 0.0))
		Matchup.Type.HAIL_MARY:
			f += 5
	if g.play_filter == "TWO POINT":
		f += 0.5 if t == Matchup.Type.QUICK else (-3.0 if t == Matchup.Type.DEEP else 0.0)
	var trailing_late := (_end_of_half() and secs < 120 and lead <= 0) or (q == 4 and lead < -8)
	if trailing_late and Matchup.is_run(t) and not short_yds: f -= 2.5
	if trailing_late and t == Matchup.Type.INTERMEDIATE: f += 0.5
	if q == 4 and lead > 0 and secs < 300:
		if Matchup.is_run(t): f += 1.5
		if t == Matchup.Type.DEEP: f -= 1
	return f


## What defenses the CPU offense expects to see in this situation (weights sum to 1).
func _expected_defense(out: Array, weights: Array) -> void:
	var dist: int = g.distance
	var yl: int = g.yardline
	var total := 0.0
	for f in DefensivePlaybook.formations():
		if f.group == "SPECIAL":
			continue
		var pw := _package_weight(f.pkg.id, dist, yl)
		if pw <= 0:
			continue
		for d in f.plays:
			var w: float = pw / f.plays.size()
			out.append(d)
			weights.append(w)
			total += w
	for i in weights.size():
		weights[i] = weights[i] / total


static func _package_weight(pkg: String, dist: int, yl: int) -> float:
	var goal_line := yl >= 92 or dist <= 1
	if dist <= 2 or yl >= 95:
		match pkg:
			"GOAL_LINE": return 3.0 if goal_line else 0.3
			"BEAR": return 2.0
			"BASE_43", "BASE_34": return 3.0
			"NICKEL", "NICKEL_335": return 1.0
			"DIME": return 0.2
		return 0.0
	if dist <= 6:
		match pkg:
			"BASE_43", "BASE_34": return 2.0
			"BEAR": return 0.5
			"NICKEL": return 3.0
			"NICKEL_335": return 1.5
			"DIME": return 1.0
			"QUARTER": return 0.1
		return 0.0
	match pkg:
		"NICKEL": return 2.0
		"NICKEL_335": return 1.5
		"DIME": return 3.0
		"QUARTER": return 1.5 if dist >= 15 else 0.3
		"BASE_43", "BASE_34": return 0.8
		"BEAR": return 0.1
	return 0.0


# ---------------------------------------------------------------- defense

func _pick_defense(unit: String) -> Option:
	var two_point: bool = g.play_filter == "TWO POINT"
	var yl: int = g.yardline
	if unit == "PUNT UNIT":
		var r := randf()
		var block := 0.3 if yl <= 25 else 0.15
		if r < 0.7:
			return _special_defense("PUNT_RETURN")
		if r < 0.7 + block:
			return _special_defense("PUNT_BLOCK")
	elif unit == "FIELD GOAL UNIT":
		if randf() < 0.6:
			return _special_defense("FG_BLOCK")
	var pers: Personnel = g.shown_offense_personnel()
	var human_lead := -_lead()
	# Read the personnel first: heavy sets mostly run, spread sets mostly throw.
	var p_run := _base_run_rate(human_lead)
	if pers != null:
		p_run = _combine(p_run, _run_share(pers), _run_share(null))
	if unit.begins_with("HURRY"):
		p_run = 0.1
	if _diff().tendency_prior > 0:
		p_run = g.tendencies.run_rate(g.down, g.distance, p_run, _diff().tendency_prior)
	p_run = clampf(p_run, 0.03, 0.95)
	# The plays this personnel can run, weighted by run/pass likelihood and how well they fit.
	var likely := []
	var w := []
	var n_run := 0
	var n_pass := 0
	for f in OffensivePlaybook.formations():
		if pers != null and f.personnel != pers:
			continue
		for p in f.plays:
			if p.concept == "HailMary":
				continue
			likely.append(p)
			if p.is_run(): n_run += 1
			else: n_pass += 1
	var total := 0.0
	for p in likely:
		var share := p_run / maxi(1, n_run) if p.is_run() else (1 - p_run) / maxi(1, n_pass)
		var v := share * exp(0.35 * _fit(p, Matchup.type_of(p.concept)))
		w.append(v)
		total += v
	var calls := []
	var heavy := pers != null and pers.weight() >= 2
	for f in DefensivePlaybook.formations():
		if f.group == "SPECIAL":
			continue
		if f.pkg.id == "GOAL_LINE" and yl < 85 and g.distance > 2 and not heavy:
			continue
		calls.append_array(f.plays)
	var scores := PackedFloat64Array()
	scores.resize(calls.size())
	var q := _quarter()
	var secs := _seconds_left()
	for i in calls.size():
		var d: DefPlay = calls[i]
		var edge := 0.0
		for k in likely.size():
			var p: OffPlay = likely[k]
			var t := Matchup.type_of(p.concept)
			var e := Matchup.edge_of(p.concept, d.call) + Matchup.personnel_edge(p.formation.personnel, d.formation.pkg, t)
			edge += (w[k] / total) * clampi(e, -4, 4)
		var s: float = 1.6 * _diff().skill * edge
		# Protect a late lead against the big play.
		if _lead() > 0 and q == 4 and secs < 90 and g.distance >= 8 and d.call.id == "PREVENT":
			s += 0.6
		if two_point and d.call.id == "PREVENT":
			s -= 2
		scores[i] = s
	return Option.of_def_play(calls[_choose(scores)])


## Share of the playbook's plays from this personnel (null = all) that are runs.
static func _run_share(pers: Personnel) -> float:
	var runs := 0
	var all := 0
	for f in OffensivePlaybook.formations():
		if pers != null and f.personnel != pers:
			continue
		for p in f.plays:
			if p.concept == "HailMary":
				continue
			all += 1
			if p.is_run():
				runs += 1
	return 0.5 if all == 0 else (runs + 0.5) / (all + 1.0)


## Adds the evidence from the personnel to the situational run rate (in log-odds).
static func _combine(situation: float, personnel: float, average: float) -> float:
	var l := _logit(situation) + _logit(personnel) - _logit(average)
	return 1.0 / (1.0 + exp(-l))


static func _logit(p: float) -> float:
	p = clampf(p, 0.02, 0.98)
	return log(p / (1 - p))


static func _special_defense(call_id: String) -> Option:
	for f in DefensivePlaybook.formations():
		for d in f.plays:
			if d.call.id == call_id:
				return Option.of_def_play(d)
	push_error("No special-teams call " + call_id)
	return null


# ---------------------------------------------------------------- coach suggestions

## Suggestions for this coach's side right now (the human's COACH tab): up to 3 calls, best
## first, each with `coach` set to a one-line reason. Same reads as the CPU's own calls (the
## situation, the personnel / formation the offense shows, what each call beats) at All-League
## sharpness, but no dice: the same situation always gets the same advice.
var _sugg_key := ""
var _sugg: Array = []
var _best_in := {}


func suggestions() -> Array:
	var role: PlaySelector.Role = g.selector(me).role
	var key := "%d|%d|%d|%d|%d|%s|%s|%d|%d" % [role, g.down, g.distance, g.yardline, _quarter(), g.play_filter,
			g.shown_offense_unit(), _seconds_left() / 15, _lead()]
	if key != _sugg_key:
		_sugg_key = key
		_best_in = {}
		_sugg = _suggest_offense() if role == PlaySelector.Role.OFFENSE else (_suggest_defense() if role == PlaySelector.Role.DEFENSE else [])
	return _sugg


## The coach's favorite play / call inside one formation ("" when it has none): {name: reason}.
func best_in(formation_name: String) -> Dictionary:
	suggestions()
	return _best_in.get(formation_name, {})


## "3rd & 8", "4th & GOAL", "2-PT TRY".
func situation_label() -> String:
	if g.play_filter == "TWO POINT":
		return "2-pt try"
	var dist: String = "Goal" if g.yardline + g.distance >= 100 else str(g.distance)
	return "%s & %s" % [["1st", "2nd", "3rd", "4th"][clampi(g.down, 1, 4) - 1], dist]


func _field_label() -> String:
	var yl: int = g.yardline
	if yl >= 80:
		return "in the red zone"
	if yl < 50:
		return "at your own %d" % yl
	return "at their %d" % (100 - yl) if yl > 50 else "at midfield"


const _TYPE_WHY := {
	Matchup.Type.INSIDE_RUN: "downhill run between the tackles",
	Matchup.Type.OUTSIDE_RUN: "get the edge on the outside run",
	Matchup.Type.QB_RUN: "QB sneak behind the center",
	Matchup.Type.SCREEN: "screen turns their rush against them",
	Matchup.Type.QUICK: "ball out fast to beat pressure",
	Matchup.Type.INTERMEDIATE: "throw past the sticks",
	Matchup.Type.DEEP: "take a shot down the field",
	Matchup.Type.PLAY_ACTION: "play action off the run look",
	Matchup.Type.HAIL_MARY: "everybody deep, throw it up",
}


func _suggest_offense() -> Array:
	var out := []
	var sit := situation_label()
	var two_point: bool = g.play_filter == "TWO POINT"
	var lead: int = _lead()
	var q := _quarter()
	var secs := _seconds_left()
	var special := _special_advice() if not two_point else null
	if special != null:
		out.append(special)
		if special.code in [Option.KNEEL, Option.SPIKE] or (special.code == Option.FIELD_GOAL and secs <= 6):
			return out
	var hail_mary_time: bool = _end_of_half() and secs <= 8 and g.yardline >= 40 and g.yardline < 70
	var p_run := _base_run_rate(lead)
	if g.down == 4:
		p_run = 0.65 if g.distance <= 1 else 0.25
	if two_point:
		p_run = 0.4
	var expected := []
	var expected_w := []
	_expected_defense(expected, expected_w)
	# The defense they'll most likely be in (for the reason line).
	var pkg_w := {}
	var label_dist: int = mini(g.distance, 6) if g.down == 1 else g.distance      # 1st & 10 is a base/nickel down
	for f in DefensivePlaybook.formations():
		if f.group != "SPECIAL":
			pkg_w[f.pkg.label] = pkg_w.get(f.pkg.label, 0.0) + _package_weight(f.pkg.id, label_dist, g.yardline)
	var likely_pkg := ""
	var bw := 0.0
	for pk in pkg_w:
		if pkg_w[pk] > bw:
			bw = pkg_w[pk]
			likely_pkg = pk
	var plays := []
	for p in OffensivePlaybook.all_plays():
		if (p.concept == "HailMary") == hail_mary_time:
			plays.append(p)
	var n_run := 0
	for p in plays:
		if p.is_run(): n_run += 1
	var n_pass := plays.size() - n_run
	var skill: float = DIFFICULTIES[2].skill
	var scored := []
	for p in plays:
		var t := Matchup.type_of(p.concept)
		var share := p_run / maxi(1, n_run) if p.is_run() else (1 - p_run) / maxi(1, n_pass)
		var edge := 0.0
		var beats := {}
		for k in expected.size():
			var d: DefPlay = expected[k]
			var e := Matchup.edge_of(p.concept, d.call) + Matchup.personnel_edge(p.formation.personnel, d.formation.pkg, t)
			edge += expected_w[k] * clampi(e, -4, 4)
			if e < 0:
				beats[d.call.short_name()] = beats.get(d.call.short_name(), 0.0) - expected_w[k] * e
		var sc: float = log(maxf(1e-6, share)) + 0.55 * _fit(p, t) - 0.45 * skill * edge
		# Goal-line sets are for the goal line and short yardage, not 1st & 10 at your own 25.
		if p.formation.personnel.weight() >= 3 and g.distance > 2 and g.yardline < 95:
			sc -= 3.0
		var beat := ""
		var bb := 0.0
		for c in beats:
			if beats[c] > bb:
				bb = beats[c]
				beat = c
		scored.append([sc, p, t, beat])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	# Best in each formation (the star inside a formation's play list).
	for e in scored:
		var fname: String = (e[1] as OffPlay).formation.name
		if not _best_in.has(fname):
			_best_in[fname] = {name = (e[1] as OffPlay).name, why = _off_reason(sit, e[2], e[3], likely_pkg, lead, q, secs)}
	# Top 3 with variety: no two of the same kind of play or from the same formation, and a
	# run and a pass both on the list unless the situation is one-sided.
	var want_run := p_run >= 0.3
	var want_pass := p_run <= 0.8
	var used_t := {}
	var used_f := {}
	var picks := []
	for e in scored:
		if picks.size() + out.size() >= 3:
			break
		var pl: OffPlay = e[1]
		if used_t.has(e[2]) or used_f.has(pl.formation.name):
			continue
		var left := 3 - out.size() - picks.size()
		var has_run := picks.any(func(x): return (x[1] as OffPlay).is_run())
		var has_pass := picks.any(func(x): return not (x[1] as OffPlay).is_run())
		if left == 1 and want_run and not has_run and not pl.is_run():
			continue
		if left == 1 and want_pass and not has_pass and pl.is_run():
			continue
		used_t[e[2]] = true
		used_f[pl.formation.name] = true
		picks.append(e)
	for e in picks:
		var o := Option.of_off_play(e[1])
		o.coach = _off_reason(sit, e[2], e[3], likely_pkg, lead, q, secs)
		if special != null and g.down == 4:
			o.coach = "If you go for it: " + o.coach
		out.append(o)
	return out


func _off_reason(sit: String, t: Matchup.Type, beat: String, pkg: String, lead: int, q: int, secs: int) -> String:
	var why: String = _TYPE_WHY.get(t, "")
	if g.distance <= 2 and Matchup.is_run(t) and g.down >= 3:
		why = "short yardage: lean on the run"
	elif q == 4 and lead > 0 and secs < 300 and Matchup.is_run(t):
		why = "protect the lead, keep the clock moving"
	elif _end_of_half() and secs < 120 and lead <= 0 and not Matchup.is_run(t):
		why = "two-minute drill: " + why
	var vs := (" (beats %s)" % beat) if beat != "" else ""
	return "%s vs likely %s: %s%s" % [sit, pkg, why, vs]


## The 4th-down / clock call the coach would make (no dice), or null to run a play.
func _special_advice() -> Option:
	var q := _quarter()
	var secs := _seconds_left()
	var down: int = g.down
	var dist: int = g.distance
	var yl: int = g.yardline
	var lead := _lead()
	var fg_dist := 100 - yl + 17
	var o: Option = null
	if q >= 4 and lead > 0 and secs <= (4 - down + 1) * 40 - _their_timeouts() * 38:
		o = _special("QB KNEEL", Option.KNEEL)
		o.coach = "Up %d with %d sec left: kneel and run out the clock" % [lead, secs]
	elif _end_of_half() and secs <= 6 and fg_dist <= 58 and (q == 2 or (lead >= -3 and lead <= 0)):
		o = _special("FIELD GOAL", Option.FIELD_GOAL)
		o.coach = "Time for one more snap: kick the %d-yarder" % fg_dist
	elif _end_of_half() and g.clock.running and secs <= 24 and secs > 4 and down < 4 and _my_timeouts() == 0 and (q == 2 or lead <= 0):
		o = _special("QB SPIKE", Option.SPIKE)
		o.coach = "No timeouts and the clock is running: spike it"
	elif down == 4:
		var sit := situation_label()
		var go := false
		if q == 4 and secs < 180 and lead < 0:
			go = not (lead >= -3 and fg_dist <= 54 and (secs < 60 or dist > 3))
		elif fg_dist <= 54:
			go = dist <= 1 and yl >= 70
		elif yl >= 45:
			go = dist <= 1 or (dist <= 2 and yl >= 55) or (yl >= 58 and dist <= 3)
		else:
			go = dist <= 1 and yl >= 35 and q >= 3 and lead < 0
		if go:
			return null              # the plays that follow are the "go for it" calls
		if fg_dist <= 54:
			o = _special("FIELD GOAL", Option.FIELD_GOAL)
			o.coach = "%s %s: take the points, %d-yard try" % [sit, _field_label(), fg_dist]
		else:
			o = _special("PUNT", Option.PUNT)
			o.coach = "%s %s: punt and flip the field" % [sit, _field_label()]
	return o


func _suggest_defense() -> Array:
	var unit: String = g.shown_offense_unit()
	var sit := situation_label()
	if unit == "PUNT UNIT":
		var a := _special_defense("PUNT_RETURN")
		a.coach = "Punt unit is out: set up the return"
		var b := _special_defense("PUNT_BLOCK")
		b.coach = "Pinned deep: send everyone after the punt" if g.yardline <= 25 else "Gamble: rush the punter"
		return [b, a] if g.yardline <= 25 else [a, b]
	if unit == "FIELD GOAL UNIT":
		var fb := _special_defense("FG_BLOCK")
		fb.coach = "Field goal unit: overload a side and block it"
		return [fb]
	var pers: Personnel = g.shown_offense_personnel()
	var human_lead := -_lead()
	var p_run := _base_run_rate(human_lead)
	if pers != null:
		p_run = _combine(p_run, _run_share(pers), _run_share(null))
	if unit.begins_with("HURRY"):
		p_run = 0.1
	p_run = clampf(p_run, 0.03, 0.95)
	var likely := []
	var w := []
	var n_run := 0
	var n_pass := 0
	for f in OffensivePlaybook.formations():
		if pers != null and f.personnel != pers:
			continue
		for p in f.plays:
			if p.concept == "HailMary":
				continue
			likely.append(p)
			if p.is_run(): n_run += 1
			else: n_pass += 1
	var total := 0.0
	for p in likely:
		var share := p_run / maxi(1, n_run) if p.is_run() else (1 - p_run) / maxi(1, n_pass)
		var v := share * exp(0.35 * _fit(p, Matchup.type_of(p.concept)))
		w.append(v)
		total += v
	var heavy := pers != null and pers.weight() >= 2
	var skill: float = DIFFICULTIES[2].skill
	var scored := []
	for f in DefensivePlaybook.formations():
		if f.group == "SPECIAL":
			continue
		if f.pkg.id == "GOAL_LINE" and g.yardline < 85 and g.distance > 2 and not heavy:
			continue
		for d in f.plays:
			var edge := 0.0
			var stops := {}
			for k in likely.size():
				var p: OffPlay = likely[k]
				var t := Matchup.type_of(p.concept)
				var e := Matchup.edge_of(p.concept, d.call) + Matchup.personnel_edge(p.formation.personnel, d.formation.pkg, t)
				edge += (w[k] / total) * clampi(e, -4, 4)
				if e > 0:
					stops[t] = stops.get(t, 0.0) + w[k] / total * e
			var sc: float = 1.6 * skill * edge
			if d.call.id == "PREVENT":
				if _lead() > 0 and _quarter() == 4 and _seconds_left() < 90 and g.distance >= 8:
					sc += 0.6
				elif not (_end_of_half() and _seconds_left() < 30) and g.distance < 15:
					sc -= 1.5           # soft coverage mid-game just gives up the sticks
			if g.play_filter == "TWO POINT" and d.call.id == "PREVENT":
				sc -= 2
			var stop_t := -1
			var sb := 0.0
			for t in stops:
				if stops[t] > sb:
					sb = stops[t]
					stop_t = t
			scored.append([sc, d, stop_t])
	scored.sort_custom(func(a, b): return a[0] > b[0])
	var read := "%s personnel" % pers.code() if pers != null else "No personnel shown yet"
	var lean := "run" if p_run >= 0.5 else "pass"
	var pct := int(round((p_run if p_run >= 0.5 else 1.0 - p_run) * 100.0))
	var head := "%s, %s: %d%% %s" % [read, sit, pct, lean]
	for e in scored:
		var fname: String = (e[1] as DefPlay).formation.name
		if not _best_in.has(fname):
			_best_in[fname] = {name = (e[1] as DefPlay).name, why = _def_reason(head, e[1], e[2])}
	var out := []
	var used_call := {}
	var used_pkg := {}
	for e in scored:
		var d: DefPlay = e[1]
		if used_call.has(d.call.id) or used_pkg.has(d.formation.pkg.id):
			continue
		used_call[d.call.id] = true
		used_pkg[d.formation.pkg.id] = true
		var o := Option.of_def_play(d)
		o.coach = _def_reason(head, d, e[2])
		out.append(o)
		if out.size() == 3:
			break
	return out


const _STOP_WHY := {
	Matchup.Type.INSIDE_RUN: "stuffs the inside run",
	Matchup.Type.OUTSIDE_RUN: "sets the edge vs outside runs",
	Matchup.Type.QB_RUN: "plugs the sneak",
	Matchup.Type.SCREEN: "sniffs out screens",
	Matchup.Type.QUICK: "jumps the quick game",
	Matchup.Type.INTERMEDIATE: "takes away the sticks",
	Matchup.Type.DEEP: "keeps everything in front",
	Matchup.Type.PLAY_ACTION: "doesn't bite on play action",
}


func _def_reason(head: String, d: DefPlay, stop_t: int) -> String:
	var why: String = _STOP_WHY.get(stop_t, "a balanced call")
	return "%s. %s look: %s" % [head, d.formation.pkg.label, why]


# ---------------------------------------------------------------- kickoffs, returns, PATs

func _pick_by_code(sel: PlaySelector, role: PlaySelector.Role) -> Option:
	var code: int
	var q := _quarter()
	var secs := _seconds_left()
	var lead := _lead()
	var late_q4 := q == 4 and secs < 180
	match role:
		PlaySelector.Role.KICKING:
			if late_q4 and lead < 0 and lead >= -16: code = Option.ONSIDE
			elif g.safety_kickoff: code = Option.SAFETY_KICK
			elif _end_of_half() and secs < 25 and randf() < 0.5: code = Option.SQUIB
			else: code = Option.KICKOFF
		PlaySelector.Role.RECEIVING:
			code = Option.HANDS_TEAM if (late_q4 and lead > 0 and lead <= 16) else Option.RETURN
		_:
			# Two-point chart for the 4th quarter (lead already includes the touchdown).
			var chart := q >= 4 and lead in [-2, -5, -9, -10, -12, 1, 4, 5, 12]
			code = Option.GO_FOR_TWO if (chart and Session.difficulty != 0) else Option.EXTRA_POINT
	var opts := sel.options()
	for o in opts:
		if o.code == code:
			return o
	return opts[0]


# ---------------------------------------------------------------- timeouts

func _maybe_timeout(role: PlaySelector.Role) -> void:
	if _timeout_checked or Session.difficulty == 0 or _wait_ms > 600:
		return
	_timeout_checked = true
	var c: GameClock = g.clock
	if not c.running or not _end_of_half() or _seconds_left() > 120 or _seconds_left() < 3 or _my_timeouts() == 0:
		return
	var on_offense := role == PlaySelector.Role.OFFENSE
	var want_clock := (_quarter() == 2 or _lead() <= 0) if on_offense else _lead() < 0
	if want_clock:
		g.call_timeout(me)


# ---------------------------------------------------------------- choice

## Picks an index: softmax over scores, with the difficulty's temperature and randomness.
func _choose(scores: PackedFloat64Array) -> int:
	if randf() < _diff().random:
		return randi_range(0, scores.size() - 1)
	var p := _softmax(scores)
	var r := randf()
	for i in p.size():
		r -= p[i]
		if r <= 0:
			return i
	return p.size() - 1


## Probabilities from scores at the difficulty's temperature.
func _softmax(scores: PackedFloat64Array) -> PackedFloat64Array:
	var mx := -INF
	for s in scores:
		mx = maxf(mx, s)
	var p := PackedFloat64Array()
	p.resize(scores.size())
	var sum := 0.0
	for i in scores.size():
		p[i] = exp((scores[i] - mx) / _diff().temperature)
		sum += p[i]
	for i in p.size():
		p[i] /= sum
	return p
