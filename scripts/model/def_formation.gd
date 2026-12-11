class_name DefFormation
extends RefCounted
## A defensive formation (front + package) and the calls run out of it.

var name: String
var pkg: DefPackage
var group: String     # BASE, SUB, HEAVY, SPECIAL
var plays: Array = []  # of DefPlay


func _init(n: String, p: DefPackage, g: String) -> void:
	name = n
	pkg = p
	group = g


func call_play(n: String, call_id: String) -> DefFormation:
	plays.append(DefPlay.new(self, n, DefensiveCall.of(call_id)))
	return self
