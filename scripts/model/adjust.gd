class_name Adjust
extends RefCounted
## Pre-snap adjustments: the offense's motion and the defense's line, linebacker and
## secondary adjustments. Each one helps against some plays and hurts against others; the
## effect is added to the play's matchup (Game.matchup) the same way a coverage call is.
## Edges are from the defense's point of view (positive = defense favored).

const MOTIONS := ["NONE", "JET", "ORBIT", "SHORT"]
const DL := ["NORMAL", "PINCH", "SPREAD", "SLANT"]
const LB := ["NORMAL", "WALK_UP", "DROP", "SPY"]
const DB := ["NORMAL", "PRESS", "BAIL", "SAFETY_DOWN"]
## Line games (the defensive line's stunts): T-E (tackle slants out, end loops inside),
## E-T (end crashes inside, tackle loops around), TWIST (the two inside men cross).
const STUNTS := ["NONE", "TE", "ET", "TWIST"]

const LABEL := {
	"NONE": "No motion", "MANUAL": "Motion", "JET": "Jet motion", "ORBIT": "Orbit motion", "SHORT": "Short motion",
	"NORMAL": "Base",
	"PINCH": "Pinch", "SPREAD": "Wide 9", "SLANT": "Slant",
	"WALK_UP": "Walk up", "DROP": "Drop deep", "SPY": "QB spy",
	"PRESS": "Press", "BAIL": "Off / bail", "SAFETY_DOWN": "Safety down",
	"TE": "T-E stunt", "ET": "E-T stunt", "TWIST": "Tackle twist",
}

## One-line "good against / bad against" for the cards.
const HELP := {
	"NONE": "Line up and go",
	"JET": "Helps outside runs, shows man vs zone",
	"ORBIT": "Helps play action and screens",
	"SHORT": "Beats press, shows man vs zone",
	"PINCH": "+ inside runs   - outside runs",
	"SPREAD": "+ outside runs, more sacks   - inside runs, screens",
	"SLANT": "+ outside runs   - counters, traps, draws",
	"WALK_UP": "+ runs, more pressure   - play action, quick game",
	"DROP": "+ intermediate passes, PA   - runs, draws",
	"SPY": "+ QB runs, read option",
	"PRESS": "+ quick game, screens   - deep shots",
	"BAIL": "+ deep shots, PA   - quick game, screens",
	"SAFETY_DOWN": "+ runs   - deep shots, play action",
	"TE": "Tackle crashes out, end loops in: a free rusher if they don't pass it off   - runs",
	"ET": "End crashes in, tackle loops around the edge   - outside runs",
	"TWIST": "Inside men cross: beats a lazy guard-center exchange   - inside runs",
}

const COUNTERS := ["Counter", "Trap", "Draw", "QBDraw"]


static func label(id: String) -> String:
	return LABEL.get(id, id)


static func help(id: String) -> String:
	return HELP.get(id, "")


## {edge (defense-positive int), sack (extra %), ints (extra %), notes (Array of String)}.
static func effect(concept: String, t: Matchup.Type, call: DefensiveCall, motion: String, dl: String, lb: String, db: String) -> Dictionary:
	var e := 0
	var sack := 0.0
	var ints := 0.0
	var notes := []
	var run := Matchup.is_run(t)
	var man := call != null and call.man
	# ---- defensive line ----
	match dl:
		"PINCH":
			if t == Matchup.Type.INSIDE_RUN or t == Matchup.Type.QB_RUN: e += 1
			elif t == Matchup.Type.OUTSIDE_RUN: e -= 1
			elif not run: sack += 0.3
		"SPREAD":
			if t == Matchup.Type.OUTSIDE_RUN: e += 1
			elif t == Matchup.Type.INSIDE_RUN: e -= 1
			elif t == Matchup.Type.SCREEN: e -= 1
			if not run and t != Matchup.Type.SCREEN: sack += 0.8
		"SLANT":
			if concept in COUNTERS:
				e -= 2
				notes.append("the slant ran right past the " + Matchup.readable(concept))
			elif t == Matchup.Type.OUTSIDE_RUN: e += 1
			elif not run: sack += 0.4
	# ---- linebackers ----
	match lb:
		"WALK_UP":
			if run: e += 1
			elif t == Matchup.Type.PLAY_ACTION:
				e -= 1
				notes.append("walked-up linebackers bit on the fake")
			elif t == Matchup.Type.QUICK or t == Matchup.Type.INTERMEDIATE or t == Matchup.Type.SCREEN: e -= 1
			if not run: sack += 1.0
		"DROP":
			if t == Matchup.Type.INTERMEDIATE or t == Matchup.Type.PLAY_ACTION: e += 1
			elif run:
				e -= 2 if concept in ["Draw", "QBDraw"] else 1
			if not run: sack -= 0.5
		"SPY":
			if concept in ["ReadOption", "QBDraw"]: e += 2
			elif t == Matchup.Type.QB_RUN: e += 1
			if not run: sack -= 0.3
	# ---- secondary ----
	var motion_beats_press := db == "PRESS" and (motion == "JET" or motion == "SHORT")
	match db:
		"PRESS":
			if t == Matchup.Type.QUICK or t == Matchup.Type.SCREEN:
				if motion_beats_press:
					notes.append("motion got the receivers a free release vs press")
				else:
					e += 1
			elif t == Matchup.Type.DEEP or t == Matchup.Type.PLAY_ACTION or t == Matchup.Type.HAIL_MARY:
				e -= 1
				notes.append("pressed corners got beat over the top")
			if not run: ints += 0.3
		"BAIL":
			if t == Matchup.Type.DEEP or t == Matchup.Type.PLAY_ACTION or t == Matchup.Type.HAIL_MARY: e += 1
			elif t == Matchup.Type.QUICK or t == Matchup.Type.SCREEN: e -= 1
		"SAFETY_DOWN":
			if run: e += 1
			elif t == Matchup.Type.DEEP or t == Matchup.Type.PLAY_ACTION or t == Matchup.Type.HAIL_MARY:
				e -= 1
				notes.append("one deep safety left the middle open")
			if not run: sack += 0.5
	# ---- offensive motion ----
	match motion:
		"JET":
			if t == Matchup.Type.OUTSIDE_RUN: e -= 1
			if concept == "JetSweepPlay" or concept == "Pitch" or concept == "Stretch": e -= 1
			if man and (t == Matchup.Type.QUICK or t == Matchup.Type.INTERMEDIATE): e -= 1
		"ORBIT":
			if t == Matchup.Type.PLAY_ACTION or t == Matchup.Type.SCREEN: e -= 1
		"SHORT":
			if (man or db == "PRESS") and t == Matchup.Type.QUICK: e -= 1
	return {edge = clampi(e, -2, 2), sack = sack, ints = ints, notes = notes}


## What the motion shows the offense about the coverage ("" without motion).
static func motion_read(motion: String, call: DefensiveCall) -> String:
	if motion == "NONE" or motion == "" or call == null or call.is_special_teams():
		return ""
	return "MAN - a defender ran with the motion" if call.man else "ZONE - the defense bumped over"


## Best defensive adjustments against the plays this formation can run (the CPU coach
## never sees the actual call). Returns [dl, lb, db] picked by softmax over expected edge.
static func cpu_pick_defense(formation: OffFormation, call: DefensiveCall, p_run: float, motion: String, temperature: float) -> Array:
	var plays: Array = formation.plays if formation != null else []
	var n_run := 0
	for p in plays:
		if p.is_run(): n_run += 1
	var n_pass := plays.size() - n_run
	var combos := []
	var scores := []
	for dl in DL:
		for lb in LB:
			for db in DB:
				var s := 0.0
				for p in plays:
					var w: float = (p_run / maxi(1, n_run)) if p.is_run() else ((1.0 - p_run) / maxi(1, n_pass))
					var ef := effect(p.concept, Matchup.type_of(p.concept), call, motion, dl, lb, db)
					s += w * (ef.edge + ef.sack * 0.35 + ef.ints * 0.5)
				combos.append([dl, lb, db])
				scores.append(s)
	return combos[_softmax_pick(scores, temperature)]


## Best audible for the offense against what it can see (the alignment, and the coverage
## family if motion revealed it). Returns the OffPlay, or null to keep the call.
static func cpu_pick_audible(current: OffPlay, options: Array, call: DefensiveCall, motion: String, dl: String, lb: String, db: String, knows_coverage: bool) -> OffPlay:
	var score := func(p: OffPlay) -> float:
		var ef := effect(p.concept, Matchup.type_of(p.concept), call if knows_coverage else null, motion, dl, lb, db)
		var base := Matchup.edge_of(p.concept, call) if knows_coverage and call != null else 0
		return -(ef.edge + base) - ef.sack * 0.35
	var best: OffPlay = null
	var best_s: float = score.call(current) + 0.75   # only audible for a clear improvement
	for p in options:
		var s: float = score.call(p)
		if s > best_s:
			best_s = s
			best = p
	return best


static func _softmax_pick(scores: Array, temperature: float) -> int:
	var mx: float = scores.max()
	var w := []
	var total := 0.0
	for s in scores:
		var v := exp((s - mx) / maxf(0.05, temperature))
		w.append(v)
		total += v
	var roll := randf() * total
	for i in w.size():
		roll -= w[i]
		if roll <= 0:
			return i
	return w.size() - 1
