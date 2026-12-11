class_name Personnel
extends RefCounted
## Offensive personnel groupings, named the NFL way: first digit = running backs,
## second digit = tight ends (the rest of the 5 eligible players are receivers).

var id: String
var backs: int
var tight_ends: int

static var _cache := {}


func _init(personnel_id: String, b: int, t: int) -> void:
	id = personnel_id
	backs = b
	tight_ends = t


## Personnel.of("P11") - always the same instance, so == works.
static func of(personnel_id: String) -> Personnel:
	if _cache.is_empty():
		for spec in [["P10", 1, 0], ["P11", 1, 1], ["P12", 1, 2], ["P13", 1, 3], ["P21", 2, 1], ["P22", 2, 2], ["P23", 2, 3]]:
			_cache[spec[0]] = Personnel.new(spec[0], spec[1], spec[2])
	return _cache[personnel_id]


static func all() -> Array:
	of("P11")
	return _cache.values()


func receivers() -> int:
	return 5 - backs - tight_ends


func code() -> String:
	return str(backs) + str(tight_ends)


## How "heavy" the grouping is compared to standard 11 personnel (-1 spread .. +3 goal line).
func weight() -> int:
	return backs + tight_ends - 2


func describe() -> String:
	return "%d RB, %d TE, %d WR" % [backs, tight_ends, receivers()]
