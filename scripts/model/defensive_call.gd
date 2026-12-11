class_name DefensiveCall
extends RefCounted
## Every coverage/pressure family a defensive play can be.
##
## Ratings are from the defense's point of view, roughly -4..+4:
##   positive = this defense is good against that kind of play, negative = that kind of play beats it.
##   run_in / run_out : inside runs / outside runs
##   short_d / mid_d / deep_d : pass coverage by depth (0-5 / 6-15 / 16+ yards)
##   screen_d : screens;  pa_d : discipline vs play action;  pressure : rush heat;  ballhawk : INT chance

var id: String
var display_name: String
var category: String      # COVERAGE, PRESSURE, SPECIAL
var deep: int
var man: bool
var rushers: int
var run_in: int
var run_out: int
var short_d: int
var mid_d: int
var deep_d: int
var screen_d: int
var pa_d: int
var pressure: int
var ballhawk: int
var description: String

static var _all: Array = []
static var _by_id := {}


func _init(spec: Array) -> void:
	id = spec[0]
	display_name = spec[1]
	category = spec[2]
	deep = spec[3]
	man = spec[4]
	rushers = spec[5]
	run_in = spec[6]
	run_out = spec[7]
	short_d = spec[8]
	mid_d = spec[9]
	deep_d = spec[10]
	screen_d = spec[11]
	pa_d = spec[12]
	pressure = spec[13]
	ballhawk = spec[14]
	description = spec[15]


## Every call, in declaration order.
static func all() -> Array:
	if _all.is_empty():
		_build()
	return _all


static func of(call_id: String) -> DefensiveCall:
	if _all.is_empty():
		_build()
	return _by_id[call_id]


static func _build() -> void:
	#   id, name, category, deep, man, rushers, runIn, runOut, short, mid, deep, screen, pa, pressure, ballhawk, description
	var specs := [
		["COVER_0", "Cover 0 Blitz", "PRESSURE", 0, true, 6, 2, 1, 1, 0, -3, -3, -1, 3, 0,
			"All-out man blitz, no deep help. Screens and deep shots beat it."],
		["COVER_1", "Cover 1", "COVERAGE", 1, true, 5, 2, 1, 1, 0, 0, -1, -2, 1, 0,
			"Man-free, 8 in the box. Stops the run; crossers and PA hurt it."],
		["COVER_1_ROBBER", "Cover 1 Robber", "COVERAGE", 1, true, 4, 1, 0, 0, 2, -1, 0, -1, 0, 1,
			"Man with a robber sitting on digs and crossers."],
		["COVER_2", "Cover 2", "COVERAGE", 2, false, 4, -2, 1, 2, -1, 0, 2, 1, 0, 1,
			"Corners squat the flats. Smash and the deep middle beat it."],
		["COVER_2_MAN", "2 Man Under", "COVERAGE", 2, true, 4, -2, -1, 2, 2, 1, 0, 0, -1, 0,
			"Tight man under, two safeties deep. Light box vs the run."],
		["TAMPA_2", "Tampa 2", "COVERAGE", 2, false, 4, -3, 0, 1, 2, 1, 1, 1, 0, 1,
			"Mike linebacker drops into the deep middle. Weak against inside runs."],
		["COVER_3", "Cover 3", "COVERAGE", 3, false, 4, 1, 1, -1, 0, 2, 0, -1, 0, 1,
			"Three deep, safety in the box. Seams and flats are soft."],
		["FIRE_ZONE", "Fire Zone", "PRESSURE", 3, false, 5, 0, 2, 0, -1, 1, -2, 0, 2, 1,
			"Zone blitz: 5 rush, 3 deep, 3 under. Screens and hot routes beat it."],
		["COVER_4", "Cover 4", "COVERAGE", 4, false, 4, 0, -1, -2, 1, 3, -1, -1, 0, 1,
			"Quarters. Takes away deep shots; underneath is wide open."],
		["COVER_6", "Cover 6", "COVERAGE", 3, false, 4, -1, 0, -1, 1, 2, 0, 0, 0, 1,
			"Quarter-quarter-half. Balanced vs intermediate and deep."],
		["PREVENT", "Prevent", "COVERAGE", 4, false, 3, -3, -2, -3, 1, 4, -1, 1, -2, 2,
			"Three-man rush, everyone deep. Gives up anything short."],
		["RUN_BLITZ", "Run Blitz", "PRESSURE", 1, true, 6, 3, 2, -1, -1, -2, -1, -3, 1, 0,
			"8-man front selling out vs the run. Play action kills it."],
		["GOAL_LINE", "Goal Line", "PRESSURE", 0, true, 7, 4, 2, 0, -2, -3, -2, -2, 1, 0,
			"Heavy front for short yardage."],
		["FG_BLOCK", "FG Block", "SPECIAL", 0, false, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			"Everyone rushes the kick. Burned by fakes and real plays."],
		["PUNT_RETURN", "Punt Return", "SPECIAL", 0, false, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			"Return unit on the field: better punt returns, weak vs fakes."],
		["PUNT_BLOCK", "Punt Block", "SPECIAL", 0, false, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0,
			"Overload the punt protection. No one back to return."],
	]
	for s in specs:
		var c := DefensiveCall.new(s)
		_all.append(c)
		_by_id[c.id] = c


func is_special_teams() -> bool:
	return category == "SPECIAL"


## Compact name for tight spots (play card hints).
func short_name() -> String:
	match id:
		"COVER_0": return "Cover 0"
		"COVER_1_ROBBER": return "Robber"
		"COVER_2_MAN": return "2 Man"
	return display_name


## Short tag shown on the card.
func tag() -> String:
	if is_special_teams():
		return "SPECIAL"
	if rushers >= 5:
		return "BLITZ"
	return "MAN" if man else "ZONE"
