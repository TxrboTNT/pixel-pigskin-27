class_name Screen
extends Node2D
## Base class for the four screens. Each screen draws everything itself in _draw()
## through a Gfx helper and receives input as Controls commands.

const BG := Color8(18, 22, 30)
const ACCENT := Color8(250, 189, 22)
const MUTED := Color8(170, 170, 170)
const GOOD := Color8(90, 220, 120)
const BAD := Color8(240, 100, 90)

var main  # Main
var gfx: Gfx


func _init() -> void:
	gfx = Gfx.new(self)


func _process(delta: float) -> void:
	tick(delta * 1000.0)
	queue_redraw()


func _draw() -> void:
	gfx.begin()
	render(gfx)


## Called when the screen becomes active.
func enter() -> void:
	pass


func leave() -> void:
	pass


## Per-frame update, in milliseconds.
func tick(_delta_ms: float) -> void:
	pass


func render(_g: Gfx) -> void:
	pass


func on_command(_cmd: Dictionary) -> void:
	pass
