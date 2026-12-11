class_name Injuries
extends RefCounted
## Franchise injuries: who gets hurt in a game, what it is and how long he's out.
##
## A player's current injury is `d.inj = {t: type, wk: games left to miss, tot: games out when
## it happened (99 = the rest of the season), new: true until the week it happened ends}`.
## Every injury also goes into his history `d.ih = [{y, w, t, out, tm, miss}]`
## (out: games he was expected to miss, -1 = season-ending; miss: games he actually missed).

## Chance a starter on the field all game gets hurt badly enough to miss time (before the
## position / durability / age factors). About one injury per team per game, like the NFL.
const BASE := 0.036
const SEASON := 99
## [type, fewest games out, most games out, how common]. SEASON = out for the season.
const TYPES := [
	["Ankle sprain", 1, 3, 16.0],
	["Hamstring strain", 1, 4, 14.0],
	["Concussion", 1, 2, 9.0],
	["Knee sprain", 1, 4, 8.0],
	["High ankle sprain", 3, 6, 6.0],
	["Shoulder sprain", 1, 3, 6.0],
	["Groin strain", 1, 3, 5.0],
	["Calf strain", 1, 3, 5.0],
	["Quad strain", 1, 3, 4.0],
	["Back spasms", 1, 2, 4.0],
	["Rib injury", 1, 3, 4.0],
	["Hip pointer", 1, 2, 3.0],
	["Broken hand", 2, 5, 3.0],
	["Turf toe", 2, 6, 3.0],
	["Torn ACL", SEASON, SEASON, 3.5],
	["Torn MCL", 6, 10, 1.5],
	["Dislocated elbow", 3, 6, 1.5],
	["Broken collarbone", 6, 10, 1.5],
	["Torn Achilles", SEASON, SEASON, 2.0],
	["Foot fracture", 6, 10, 2.0],
	["Broken leg", 10, SEASON, 1.0],
	["Torn pectoral", 10, SEASON, 1.0],
]
## Injuries that cost a step for good (speed, acceleration, agility).
const LASTING := {"Torn ACL": 3, "Torn Achilles": 4, "Broken leg": 2}
## How exposed each position is to contact.
const POS_RISK := {"QB": 0.7, "RB": 1.5, "FB": 1.2, "WR": 1.1, "TE": 1.2, "OL": 1.0, "DE": 1.05, "DT": 1.0,
		"LB": 1.2, "CB": 1.1, "FS": 1.0, "SS": 1.1, "K": 0.08, "P": 0.06}


static func is_out(d: Dictionary) -> bool:
	return int(d.get("inj", {}).get("wk", 0)) > 0


## "Out 3 weeks", "Out for the season", "Questionable" ...
static func status(d: Dictionary) -> String:
	if not is_out(d):
		return "Healthy"
	var wk := int(d.inj.wk)
	if wk >= SEASON:
		return "Out for the season"
	return "Out %d week%s" % [wk, "" if wk == 1 else "s"]


static func short_status(d: Dictionary) -> String:
	if not is_out(d):
		return ""
	var wk := int(d.inj.wk)
	return "OUT (SEASON)" if wk >= SEASON else "OUT %dW" % wk


## Rolls injuries for the players who played in a game (`played`: player dicts, starters
## first by position). Returns the players hurt.
static func roll(played: Array, rng: RandomNumberGenerator) -> Array:
	var hurt := []
	var seen := {}
	for d in played:
		if is_out(d):
			continue
		# Starters play every snap; backups and rotation players far fewer.
		var n: int = seen.get(d.p, 0)
		seen[d.p] = n + 1
		var starters: int = Roster.STARTERS.get(d.p, 1)
		var snaps := 1.0 if n < starters else (0.45 if n < starters + 1 else 0.15)
		var durable := clampf(1.7 - float(d.get("a", {}).get("INJ", 80)) / 100.0, 0.6, 1.3)
		var age := 1.0 + maxf(0.0, float(d.age) - 28.0) * 0.03
		if rng.randf() < BASE * snaps * durable * age * POS_RISK.get(d.p, 1.0):
			hurt.append(d)
	return hurt


## Picks an injury: [type, games out (SEASON = rest of the season)]. Tough players (TGH)
## come back a little sooner.
static func pick(d: Dictionary, rng: RandomNumberGenerator) -> Array:
	var total := 0.0
	for t in TYPES:
		total += float(t[3])
	var r := rng.randf() * total
	var chosen: Array = TYPES[0]
	for t in TYPES:
		r -= float(t[3])
		if r <= 0.0:
			chosen = t
			break
	var lo: int = chosen[1]
	var hi: int = chosen[2]
	var out: int
	if lo >= SEASON:
		out = SEASON
	elif hi >= SEASON:
		out = SEASON if rng.randf() < 0.5 else rng.randi_range(lo, lo + 6)
	else:
		out = rng.randi_range(lo, hi)
		if out > 1 and float(d.get("a", {}).get("TGH", 70)) >= 88 and rng.randf() < 0.4:
			out -= 1
	return [chosen[0], out]
