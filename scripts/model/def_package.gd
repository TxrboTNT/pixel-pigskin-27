class_name DefPackage
extends RefCounted
## Defensive personnel packages: how many linemen, linebackers and defensive backs are on the field.

var id: String
var label: String
var dl: int
var lb: int
var db: int
## How heavy the package is vs a standard nickel (-2 quarter .. +3 goal line).
var weight: int

static var _cache := {}


func _init(pkg_id: String, l: String, d: int, b: int, s: int, w: int) -> void:
	id = pkg_id
	label = l
	dl = d
	lb = b
	db = s
	weight = w


static func of(pkg_id: String) -> DefPackage:
	if _cache.is_empty():
		for s in [["BASE_43", "Base 4-3", 4, 3, 4, 1], ["BASE_34", "Base 3-4", 3, 4, 4, 1],
				["BEAR", "46 Bear", 4, 3, 4, 2], ["NICKEL", "Nickel", 4, 2, 5, 0],
				["NICKEL_335", "Nickel 3-3-5", 3, 3, 5, 0], ["DIME", "Dime", 4, 1, 6, -1],
				["QUARTER", "Quarter", 3, 1, 7, -2], ["GOAL_LINE", "Goal Line", 5, 3, 3, 3],
				["SPECIAL", "Special Teams", 0, 0, 0, 0]]:
			_cache[s[0]] = DefPackage.new(s[0], s[1], s[2], s[3], s[4], s[5])
	return _cache[pkg_id]


func front() -> String:
	return "%d-%d-%d" % [dl, lb, db]
