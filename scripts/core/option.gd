class_name Option
extends RefCounted
## One card a player can pick: a formation, a play, a defensive call, a kick, etc.

enum Kind { OFF_FORMATION, OFF_PLAY, DEF_FORMATION, DEF_PLAY, SPECIAL, KICK, RETURN, PAT }

# SPECIAL codes
const FIELD_GOAL := 1
const PUNT := 2
const SPIKE := 3
const FAKE_SPIKE := 4
const KNEEL := 5
const FAKE_FG_PASS := 6
const FAKE_FG_RUN := 7
const FAKE_PUNT_PASS := 8
const FAKE_PUNT_RUN := 9
# KICK codes
const KICKOFF := 1
const ONSIDE := 2
const SQUIB := 3
const SAFETY_KICK := 4
# RETURN codes
const RETURN := 1
const HANDS_TEAM := 2
# PAT codes
const EXTRA_POINT := 1
const GO_FOR_TWO := 2

var kind: Kind
var name: String
## Small chip on the card: RUN / PASS / ZONE / MAN / 11 / 4-2-5 ...
var tag: String
## One-line hint shown on text cards / defensive cards.
var hint: String
var code: int
var off_formation: OffFormation
var off_play: OffPlay
var def_formation: DefFormation
var def_play: DefPlay
## Coach suggestion: why the coach likes this call ("" = not a suggestion).
var coach := ""


func _init(k: Kind, n: String, t: String, h: String, c: int) -> void:
	kind = k
	name = n
	tag = t
	hint = h
	code = c


static func of_off_formation(f: OffFormation) -> Option:
	var o := Option.new(Kind.OFF_FORMATION, f.name, f.personnel.code(), f.personnel.describe(), 0)
	o.off_formation = f
	return o


static func of_off_play(p: OffPlay) -> Option:
	var o := Option.new(Kind.OFF_PLAY, p.name, p.tag(), "", 0)
	o.off_formation = p.formation
	o.off_play = p
	return o


static func of_def_formation(f: DefFormation) -> Option:
	var o := Option.new(Kind.DEF_FORMATION, f.name, f.pkg.front(), f.pkg.label, 0)
	o.def_formation = f
	return o


static func of_def_play(p: DefPlay) -> Option:
	var o := Option.new(Kind.DEF_PLAY, p.name, p.call.tag(), p.call.description, 0)
	o.def_formation = p.formation
	o.def_play = p
	return o


static func of(k: Kind, n: String, t: String, h: String, c: int) -> Option:
	return Option.new(k, n, t, h, c)


## Picking this opens the next level instead of locking in a call.
func is_folder() -> bool:
	return kind == Kind.OFF_FORMATION or kind == Kind.DEF_FORMATION
