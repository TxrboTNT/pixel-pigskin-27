class_name UiFont
extends RefCounted
## A font at a fixed size, with the measuring helpers the screens need.

var font: Font
var size: int


func _init(f: Font, s: int) -> void:
	font = f
	size = s


func width(text: String) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


func height() -> float:
	return font.get_height(size)


func ascent() -> float:
	return font.get_ascent(size)
