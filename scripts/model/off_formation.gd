class_name OffFormation
extends RefCounted
## An offensive formation: personnel, where each skill player lines up, and its plays.
## Alignment coordinates are in yards: x across the field (negative = left of the ball),
## y relative to the line of scrimmage (negative = backfield).

var name: String
var group: String     # SHOTGUN, UNDER_CENTER
var personnel: Personnel
## Role -> Vector2(x, y). Roles: X, Z, Y, H, A (receivers/TEs), F (fullback), RB, QB. Insertion-ordered.
var spots := {}
var plays: Array = []  # of OffPlay


func _init(n: String, g: String, p: Personnel) -> void:
	name = n
	group = g
	personnel = p


func at(role: String, x: float, y: float) -> OffFormation:
	spots[role] = Vector2(x, y)
	return self


func is_shotgun() -> bool:
	return spots.has("QB") and spots["QB"].y <= -3.5
