class_name OffPlay
extends RefCounted
## One offensive play in the playbook.
## `engine` is which tuned outcome table (RunPlay/PassPlay) runs it; `concept` is what
## the defensive matchup is judged on (see Matchup).

var formation: OffFormation
var name: String
var kind: String      # RUN, PASS, PLAY_ACTION, SCREEN
var engine: String
var concept: String
## "RB", "QB" or "WR": who carries on a run ("" = the engine's default).
var carrier: String
## Role -> route/assignment code (see PlayArt). Insertion-ordered.
var routes := {}
## The primary read / ball carrier, highlighted on the diagram.
var primary: String
## +1 = play goes to the right, -1 = left (runs and boots).
var side: int


func _init(f: OffFormation, n: String, k: String, eng: String, con: String, car: String,
		prim: String, s: int, route_spec: String) -> void:
	formation = f
	name = n
	kind = k
	engine = eng
	concept = con
	carrier = car
	primary = prim
	side = s
	for part in route_spec.strip_edges().split(" ", false):
		var kv := part.split(":")
		if kv.size() == 2:
			routes[kv[0]] = kv[1]


func is_run() -> bool:
	return kind == "RUN"


## Chip text on the card.
func tag() -> String:
	match kind:
		"RUN": return "RUN"
		"PASS": return "PASS"
		"PLAY_ACTION": return "PA"
	return "SCREEN"
