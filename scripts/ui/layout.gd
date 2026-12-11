class_name Layout
extends RefCounted
## Screen layout in canvas units. The canvas is always 1470 wide; its height follows the
## window's shape. The field takes whatever height is left after the fixed-size scorebug
## and bottom panels, so nothing is ever cut off.

const WIDTH := 1470
const YARD := 11
## Original art/offsets were authored at 14 px per yard; used to scale details.
const FIELD_SCALE := YARD / 14.0
const FIELD_PLAY_WIDTH := 100 * YARD
const FIELD_TOTAL_WIDTH := 120 * YARD
## X of the left goal line (the left endzone sits to the left of this).
const FIELD_X := int((WIDTH - FIELD_TOTAL_WIDTH) / 2.0) + 10 * YARD
const FIELD_Y := 14
const CONTENT_X := FIELD_X - 10 * YARD
const CONTENT_W := FIELD_TOTAL_WIDTH
const SCOREBUG_H := 52
const PANEL_GAP := 30
const PANEL_W := int((CONTENT_W - PANEL_GAP) / 2.0)
const CARD_GAP := 12
const CARD_W := int((PANEL_W - 2 * CARD_GAP) / 3.0)
const CARD_IMG_H := 121          # round(CARD_W * 326 / 556): playbook art ratio
const CARD_LABEL_H := 30
const CARD_H := CARD_IMG_H + CARD_LABEL_H
const PANEL_HEADER_H := 24
const PANEL_STATUS_H := 26
const PANEL_H := PANEL_HEADER_H + CARD_H + PANEL_STATUS_H
const INFO_H := 142
const BOTTOM_MARGIN := 12
const BOTTOM_BLOCK := 18 + SCOREBUG_H + 22 + PANEL_H + 10 + INFO_H + BOTTOM_MARGIN
const PBP_W := 792               # round(CONTENT_W * 0.6)
const LEADERS_X := CONTENT_X + PBP_W + 16
const LEADERS_W := CONTENT_W - PBP_W - 16

static var height := 861
static var field_height := 861 - FIELD_Y - BOTTOM_BLOCK
static var scorebug_y := 0
static var panel_y := 0
static var info_y := 0


## Recomputes the vertical layout for a canvas this tall.
static func update(canvas_height: float) -> void:
	height = clampi(int(canvas_height), 760, 1100)
	field_height = height - FIELD_Y - BOTTOM_BLOCK
	scorebug_y = FIELD_Y + field_height + 18
	panel_y = scorebug_y + SCOREBUG_H + 22
	info_y = panel_y + PANEL_H + 10


## Left edge of player 1's (0) or player 2's (1) panel.
static func panel_x(player: int) -> float:
	return CONTENT_X + player * (PANEL_W + PANEL_GAP)


## Left edge of card i (0..2) inside a player's panel.
static func card_x(player: int, i: int) -> float:
	return panel_x(player) + i * (CARD_W + CARD_GAP)


static func cards_y() -> float:
	return panel_y + PANEL_HEADER_H


static func field_center_x() -> float:
	return FIELD_X + 50.0 * YARD


static func field_center_y() -> float:
	return FIELD_Y + field_height / 2.0
