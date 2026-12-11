class_name DefPlay
extends RefCounted
## One defensive call: a named play out of a formation that plays like a coverage family.

var formation: DefFormation
var name: String
var call: DefensiveCall


func _init(f: DefFormation, n: String, c: DefensiveCall) -> void:
	formation = f
	name = n
	call = c
