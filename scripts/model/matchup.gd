class_name Matchup
extends RefCounted
## How an offensive play fares against a defensive call.
##
## `edge` is from the defense's point of view (-4..+4): positive means the defense has
## the play covered, negative means the offense has it beat. The play engines use it to
## shift their outcome odds.

enum Type { INSIDE_RUN, OUTSIDE_RUN, QB_RUN, SCREEN, QUICK, INTERMEDIATE, DEEP, PLAY_ACTION, HAIL_MARY, FAKE }

var edge: int
## Extra sack chance, in percentage points.
var sack_shift: float
## Extra interception chance, in percentage points.
var int_shift: float
## Short explanation shown after the play ("" when nothing notable).
var note: String
## Offense-positive edge from the players' ratings (see Talent), on top of the scheme edge.
var talent := 0.0
## Short explanation of the talent edge ("" when it didn't matter much).
var talent_note := ""

static var _neutral: Matchup
static var _readable_re: RegEx
static var _edge_cache := {}


func _init(e: int, sack: float, ints: float, n: String) -> void:
	edge = e
	sack_shift = sack
	int_shift = ints
	note = n


## Neutral matchup (no defense called).
static func neutral() -> Matchup:
	if _neutral == null:
		_neutral = Matchup.new(0, 0.0, 0.0, "")
	return _neutral


## Concept names (the original engine names plus the playbook's concepts).
static func type_of(play_name: String) -> Type:
	match play_name:
		"HBDive", "InsideZone", "PowerO", "Duo", "Counter", "Trap", "Iso", "Draw", "QBDraw":
			return Type.INSIDE_RUN
		"StrongToss", "OutsideZone", "JetSweepPlay", "Stretch", "Pitch", "ReadOption":
			return Type.OUTSIDE_RUN
		"QBSneak":
			return Type.QB_RUN
		"WRScreen", "HBScreen", "Bubble", "Tunnel":
			return Type.SCREEN
		"Mesh", "DoubleSlants", "FakeSpike", "Stick", "Spacing", "Snag", "SlantFlat", "QuickOut", "Shallow", "Texas":
			return Type.QUICK
		"Smash", "Dagger", "CurlFlat", "Levels", "YCross", "Flood", "Drive", "Mills":
			return Type.INTERMEDIATE
		"FourVerts", "Scissors", "Seattle":
			return Type.DEEP
		"HailMary":
			return Type.HAIL_MARY
		"PARead", "PASlide", "PABoot", "PAShot", "PACross":
			return Type.PLAY_ACTION
		"FakeKickPass", "FakeKickRun":
			return Type.FAKE
	return Type.QUICK


## "DoubleSlants" -> "Double Slants", "HBDive" -> "HB Dive", "JetSweepPlay" -> "Jet Sweep".
static func readable(play_name: String) -> String:
	if _readable_re == null:
		_readable_re = RegEx.create_from_string("(?<=[a-z])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])")
	return _readable_re.sub(play_name, " ", true).replace(" Play", "")


static func is_run(t: Type) -> bool:
	return t == Type.INSIDE_RUN or t == Type.OUTSIDE_RUN or t == Type.QB_RUN


const MAN := ["COVER_0", "COVER_1", "COVER_1_ROBBER", "COVER_2_MAN", "RUN_BLITZ", "GOAL_LINE"]
const ZONE := ["COVER_2", "TAMPA_2", "COVER_3", "FIRE_ZONE", "COVER_4", "COVER_6", "PREVENT"]
const SOFT_CORNERS := ["COVER_3", "COVER_4", "COVER_6", "PREVENT"]
const BLITZ := ["COVER_0", "FIRE_ZONE", "RUN_BLITZ"]


## Play-specific counters on top of the general ratings (offense-positive = negative number).
static func concept_bonus(play: String, d: DefensiveCall) -> int:
	var c := d.id
	match play:
		# ---- quick game ----
		"Mesh", "Shallow":
			if c in MAN: return -2
			return 1 if c == "TAMPA_2" or c == "COVER_1_ROBBER" else 0
		"Drive":
			if c in MAN: return -2
			return 1 if c == "TAMPA_2" else 0
		"DoubleSlants", "SlantFlat":
			if c in ["COVER_3", "COVER_4", "COVER_6", "PREVENT", "COVER_0"]: return -1
			if c in ["COVER_1_ROBBER", "TAMPA_2"]: return 1
			return 0
		"Stick":
			if c == "COVER_3": return -2
			if c in ["COVER_4", "COVER_6", "PREVENT"]: return -1
			if c in ["COVER_1_ROBBER", "COVER_2_MAN"]: return 1
			return 0
		"Spacing":
			return -1 if c in ZONE else 1
		"Snag":
			if c == "COVER_3": return -2
			if c == "COVER_2": return -1
			if c == "COVER_2_MAN": return 1
			return 0
		"QuickOut":
			if c in SOFT_CORNERS: return -1
			if c == "COVER_2": return 2
			return 1 if c == "COVER_2_MAN" else 0
		"Texas":
			return -1 if (c in MAN or c == "FIRE_ZONE") else 0
		# ---- intermediate ----
		"Smash":
			if c == "COVER_2" or c == "TAMPA_2": return -2
			return 1 if c == "COVER_2_MAN" else 0
		"Dagger":
			if c == "COVER_3": return -2
			if c == "COVER_1": return -1
			if c in ["COVER_4", "COVER_1_ROBBER"]: return 1
			return 0
		"CurlFlat":
			if c == "COVER_3": return -2
			if c == "FIRE_ZONE": return -1
			if c in ["COVER_2", "TAMPA_2"]: return 1
			return 0
		"Levels":
			if c in ["COVER_3", "COVER_4"]: return -1
			return 1 if c == "COVER_1_ROBBER" else 0
		"YCross":
			if c == "COVER_1": return -2
			if c in ["COVER_3", "COVER_0"]: return -1
			if c in ["TAMPA_2", "COVER_1_ROBBER"]: return 1
			return 0
		"Flood":
			if c == "COVER_3": return -2
			if c == "COVER_6": return -1
			if c in ["COVER_2_MAN", "COVER_4"]: return 1
			return 0
		"Mills":
			if c == "COVER_4": return -2
			if c in ["COVER_6", "COVER_2"]: return -1
			return 1 if c == "COVER_1" else 0
		# ---- deep ----
		"FourVerts":
			if c in ["COVER_3", "FIRE_ZONE"]: return -3
			if c == "COVER_1": return -1
			if c in ["COVER_4", "PREVENT"]: return 1
			return 0
		"Seattle":
			if c == "COVER_2": return -2
			if c == "TAMPA_2": return -1
			return 1 if c == "COVER_3" else 0
		"Scissors":
			if c == "COVER_2": return -2
			if c == "COVER_4": return -1
			return 1 if c == "COVER_1" else 0
		# ---- screens ----
		"Bubble":
			return -1 if c in SOFT_CORNERS else 0
		"Tunnel":
			return -1 if c in BLITZ else 0
		# ---- play action ----
		"PASlide", "PABoot":
			return -1 if c in ["RUN_BLITZ", "COVER_0", "COVER_1"] else 0
		"PAShot":
			if c == "RUN_BLITZ": return -2
			if c in ["COVER_1", "COVER_3"]: return -1
			if c == "COVER_4": return 1
			return 2 if c == "PREVENT" else 0
		"PACross":
			return -1 if c in ["COVER_1", "COVER_3"] else 0
		# ---- runs ----
		"Counter":
			return -1 if c in ["RUN_BLITZ", "COVER_0", "FIRE_ZONE"] else 0
		"Trap":
			return -1 if c in ["FIRE_ZONE", "COVER_0"] else 0
		"Draw", "QBDraw":
			if c in ["PREVENT", "COVER_4", "COVER_2_MAN", "COVER_6"]: return -2
			return 1 if c in ["RUN_BLITZ", "GOAL_LINE"] else 0
		"Iso":
			return -1 if c in ["COVER_2", "TAMPA_2"] else 0
		"Stretch", "Pitch":
			return 1 if c == "FIRE_ZONE" else 0
		"ReadOption":
			if c in ["COVER_0", "COVER_1"]: return -1
			return 1 if c == "RUN_BLITZ" else 0
	return 0


## Personnel matchup, Head Coach style: heavy offensive personnel against a light defensive
## package favors the run (and makes passing harder against all those defensive backs);
## spread personnel against a base defense favors the pass.
static func personnel_edge(off: Personnel, def: DefPackage, t: Type) -> int:
	if off == null or def == null or def.id == "SPECIAL" or t == Type.FAKE:
		return 0
	var diff := off.weight() - def.weight     # > 0: offense heavier than the defense expects
	var e: int
	if is_run(t):
		e = -diff
	elif t == Type.PLAY_ACTION:
		e = diff - (1 if off.weight() >= 1 else 0)   # heavy sets sell the run fake
	elif t == Type.SCREEN:
		e = int(diff / 2.0)     # Java integer division truncates toward zero
	else:
		e = diff
	return clampi(e, -2, 2)


static func evaluate(play_name: String, d: DefensiveCall) -> Matchup:
	if d == null:
		return neutral()
	var t := type_of(play_name)
	# Fakes and real plays against a special-teams unit.
	if t == Type.FAKE:
		if d.is_special_teams():
			return Matchup.new(-3, 0.0, 0.0, "The fake catches the " + d.display_name + " unit napping!")
		return Matchup.new(2, 1.0, 0.0, "The defense stayed home and sniffed out the fake.")
	if d.is_special_teams():
		return Matchup.new(-3, -2.0, 0.0, d.display_name + " unit was caught on the field for a real play!")
	var base := 0
	match t:
		Type.INSIDE_RUN, Type.QB_RUN: base = d.run_in
		Type.OUTSIDE_RUN: base = d.run_out
		Type.SCREEN: base = d.screen_d
		Type.QUICK: base = d.short_d
		Type.INTERMEDIATE: base = d.mid_d
		Type.DEEP, Type.HAIL_MARY: base = d.deep_d
		Type.PLAY_ACTION: base = java_round((d.mid_d + d.deep_d) / 2.0) + d.pa_d
	var e := clampi(base + concept_bonus(play_name, d), -4, 4)
	var sack := 0.0
	var ints := 0.0
	if not is_run(t):
		var exposure := 0.0
		match t:
			Type.DEEP, Type.HAIL_MARY, Type.PLAY_ACTION: exposure = 2.5
			Type.INTERMEDIATE: exposure = 1.5
			Type.QUICK: exposure = 0.75
		sack = d.pressure * exposure
		ints = d.ballhawk * 0.6 + maxi(0, e) * 0.8
	var n := ""
	if e != 0:
		var size := "Big edge" if absi(e) >= 3 else ("Edge" if absi(e) == 2 else "Slight edge")
		n = size + " " + ("OFFENSE" if e < 0 else "DEFENSE") + ":  " + readable(play_name) + " vs " + d.display_name
	return Matchup.new(e, sack, ints, n)


## Just the edge, cached (the CPU coach scores thousands of these).
static func edge_of(play_name: String, d: DefensiveCall) -> int:
	var key := play_name + "|" + d.id
	if not _edge_cache.has(key):
		_edge_cache[key] = evaluate(play_name, d).edge
	return _edge_cache[key]


## Java's Math.round (half rounds up, toward +infinity).
static func java_round(x: float) -> int:
	return int(floor(x + 0.5))


## A matchup built from already-combined parts.
static func of(e: int, sack: float, ints: float, n: String) -> Matchup:
	return Matchup.new(clampi(e, -4, 4), sack, ints, n)


## Total defense-positive edge: the scheme edge minus the offense's talent edge.
func net() -> float:
	return float(edge) - talent


## A copy carrying a talent edge and extra sack / interception shifts.
func with_talent(t: float, extra_sack: float, extra_ints: float, t_note: String) -> Matchup:
	var m := Matchup.new(edge, sack_shift + extra_sack, int_shift + extra_ints, note)
	m.talent = t
	m.talent_note = t_note
	return m


## Same matchup with the edge nudged (e.g. a fake spike catching the defense relaxed).
func with_edge_delta(delta: int) -> Matchup:
	if delta == 0:
		return self
	var m := Matchup.new(clampi(edge + delta, -4, 4), sack_shift, int_shift, note)
	m.talent = talent
	m.talent_note = talent_note
	return m


## Shifts a 4-bucket run/YAC table {bad, ok, good, explosive} (percent, sums to 100).
## Each point of edge moves `per_point`% toward the bad bucket (or away from it).
static func shift_run_buckets(bad: float, ok: float, good: float, e: float, per_point: float) -> Array:
	var explosive := maxf(0.0, 100.0 - bad - ok - good)
	var b := [bad, ok, good, explosive]
	var amount := absf(e) * per_point
	if e > 0:
		var i := 3
		while i >= 1 and amount > 0:
			var take := minf(b[i], amount)
			b[i] -= take
			b[0] += take
			amount -= take
			i -= 1
	elif e < 0:
		var take := minf(b[0] * 0.8, amount)
		b[0] -= take
		b[2] += take * 0.7
		b[3] += take * 0.3
	return b


## Shifts a pass table {comp1, comp2, comp3, incomplete, sack} (interception is the
## remainder to 100). Edge moves 5% per point between completions and incompletions;
## pressure adds sacks and ball-hawking safeties add interceptions.
static func shift_pass_buckets(c1: float, c2: float, c3: float, inc: float, sack: float, m: Matchup, deep_bias: bool) -> Array:
	var c := [c1, c2, c3]
	var comp := c1 + c2 + c3
	var e := m.net()
	if e > 0:
		var amt := minf(5.0 * e, comp * 0.6)
		_take_from_completions(c, amt)
		inc += amt
	elif e < 0:
		var amt := minf(5.0 * -e, maxf(0.0, inc - 3))
		inc -= amt
		var w := [0.1, 0.3, 0.6] if deep_bias else [c1, c2, c3]
		var wsum: float = w[0] + w[1] + w[2]
		for i in 3:
			c[i] += amt * (1.0 / 3.0 if wsum == 0 else w[i] / wsum)
	if m.sack_shift > 0:
		_take_from_completions(c, m.sack_shift)
		sack += m.sack_shift
	elif m.sack_shift < 0:
		var give := minf(-m.sack_shift, maxf(0.0, sack - 0.5))
		sack -= give
		inc += give
	if m.int_shift > 0:
		_take_from_completions(c, m.int_shift)   # interception = whatever is left to 100
	elif m.int_shift < 0:
		# Fewer picks: those throws fall incomplete instead.
		var picks := maxf(0.0, 100.0 - (c[0] + c[1] + c[2] + inc + sack))
		inc += minf(-m.int_shift, picks * 0.7)
	return [c[0], c[1], c[2], inc, sack]


static func _take_from_completions(c: Array, amt: float) -> void:
	var total: float = c[0] + c[1] + c[2]
	if total <= 0:
		return
	var f := maxf(0.0, (total - amt) / total)
	for i in 3:
		c[i] *= f
