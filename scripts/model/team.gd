class_name Team
extends RefCounted

var name: String
var abbr: String
var primary: Color
## Darker shade of the primary color (scorebug score boxes).
var alt: Color
var secondary: Color


func _init(team_name: String, abbreviation: String, primary_color: Color, secondary_color: Color) -> void:
	name = team_name
	abbr = abbreviation
	primary = primary_color
	secondary = secondary_color
	alt = Color(primary.r * 0.65, primary.g * 0.65, primary.b * 0.65)


func logo() -> Texture2D:
	return Assets.logo(abbr)
