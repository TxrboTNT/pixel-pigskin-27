class_name KeyHint
extends RefCounted
## Draws key hints with key boxes. Text in square brackets becomes a key, everything else
## is plain text: "[Q] [W] [E] pick    [A] / [D] page 1/5".
##   [Q]      keyboard keycap (light)
##   [(A)]    controller face button (round, Xbox colors)
##   [LB] [RB]        bumpers (shoulder-button shape)
##   [LT] [RT]        triggers
##   [VIEW] [START]   the View / Menu buttons (their icons)
##   [DPAD] [DPAD-UP] [DPAD-DOWN] [DPAD-LEFT] [DPAD-RIGHT] [DPAD-UD] [DPAD-LR]
##                    D-pad cross with the direction(s) to press lit up

const CAP := Color8(236, 236, 240)
const CAP_EDGE := Color8(150, 152, 160)
const CAP_TEXT := Color8(22, 24, 30)
const PAD_CAP := Color8(52, 56, 66)
const PAD_EDGE := Color8(20, 22, 28)
const PAD_BUTTONS := ["LB", "RB", "LT", "RT", "VIEW", "START"]
const PAD_LIT := Color8(250, 250, 252)
const PAD_DIM := Color8(78, 84, 98)
const FACE_COLORS := {"A": Color8(96, 184, 68), "B": Color8(222, 64, 58), "X": Color8(52, 120, 226), "Y": Color8(236, 184, 30)}
const PAD := 5.0
const MARGIN := 3.0


static func _is_face(key: String) -> bool:
	return key.length() == 3 and key.begins_with("(") and key.ends_with(")")


static func _is_dpad(key: String) -> bool:
	return key == "DPAD" or key == "D-PAD" or key.begins_with("DPAD-")


static func cap_width(f: UiFont, key: String) -> float:
	var h := f.height() + 4
	if _is_face(key):
		return h
	if _is_dpad(key):
		return roundf(h * 1.35)
	match key:
		"LB", "RB": return maxf(h * 1.9, f.width(key) + 3 * PAD)
		"LT", "RT": return maxf(h * 1.15, f.width(key) + 2 * PAD)
		"VIEW", "START": return h * 1.45
	return maxf(h, f.width(key) + 2 * PAD)


## Draws one key whose text lines up with plain text drawn at y; returns its width.
static func cap(gfx: Gfx, f: UiFont, key: String, x: float, y: float) -> float:
	var h := f.height() + 4
	var w := cap_width(f, key)
	var top := y - 2
	if _is_face(key):
		var letter := key.substr(1, 1)
		var col: Color = FACE_COLORS.get(letter, CAP)
		var r := h / 2.0
		gfx.circle(x + r, top + r + 1.5, r, col.darkened(0.45))
		gfx.circle(x + r, top + r, r, col)
		gfx.text(f, letter, x + r - f.width(letter) / 2.0, y, Color.WHITE)
		return w
	if _is_dpad(key):
		_dpad(gfx, key, x, top + (h - w) / 2.0, w)
		return w
	match key:
		"LB", "RB":
			# Shoulder button: tall rounded outer corner, flatter inner corner.
			var big := h * 0.85
			var small := h * 0.3
			var left := key == "LB"
			gfx.rrect4(x, top + 2, w, h, big if left else small, small if left else big, 3, 3, PAD_EDGE)
			gfx.rrect4(x, top, w, h - 1, big if left else small, small if left else big, 3, 3, PAD_CAP)
			gfx.rect(x + 4, top + 2, w - 8, 1.5, Color8(96, 102, 118))
			gfx.text(f, key, x + (w - f.width(key)) / 2.0, y + 1, Color.WHITE)
			return w
		"LT", "RT":
			# Trigger: taller, round on top, narrowing grip at the bottom.
			var tt := top - 3
			var th := h + 4
			gfx.rrect4(x, tt + 2, w, th, w / 2.0, w / 2.0, 4, 4, PAD_EDGE)
			gfx.rrect4(x, tt, w, th - 1, w / 2.0, w / 2.0, 4, 4, PAD_CAP)
			gfx.rrect4(x + 3, tt + th - 7, w - 6, 4, 2, 2, 2, 2, Color8(34, 37, 46))
			gfx.text(f, key, x + (w - f.width(key)) / 2.0, y - 1, Color.WHITE)
			return w
		"VIEW", "START":
			gfx.rrect(x, top + 2, w, h, h / 2.0, PAD_EDGE)
			gfx.rrect(x, top, w, h - 1, h / 2.0, PAD_CAP)
			var cx := x + w / 2.0
			var cy := top + (h - 1) / 2.0
			var s := h * 0.22
			if key == "VIEW":
				# Two overlapping windows.
				gfx.rect(cx - s * 1.1, cy - s * 0.9, s * 1.6, s * 1.2, PAD_LIT)
				gfx.rect(cx - s * 0.95, cy - s * 0.75, s * 1.3, s * 0.9, PAD_CAP)
				gfx.rect(cx - s * 0.5, cy - s * 0.3, s * 1.6, s * 1.2, PAD_LIT)
			else:
				# Menu: three lines.
				for i in 3:
					gfx.rect(cx - s * 1.1, cy - s * 0.9 + i * s * 0.8, s * 2.2, s * 0.32, PAD_LIT)
			return w
	var pad_btn := key in PAD_BUTTONS
	gfx.rrect(x, top + 2, w, h, h / 2.0 if pad_btn else 4.0, PAD_EDGE if pad_btn else CAP_EDGE)
	gfx.rrect(x, top, w, h - 1, h / 2.0 if pad_btn else 4.0, PAD_CAP if pad_btn else CAP)
	gfx.text(f, key, x + (w - f.width(key)) / 2.0, y, Color.WHITE if pad_btn else CAP_TEXT)
	return w


## D-pad cross in a size x size box; the arms named in the key are lit, an arrow on each.
static func _dpad(gfx: Gfx, key: String, x: float, y: float, size: float) -> void:
	var dirs: Array
	match key:
		"DPAD-UP": dirs = ["up"]
		"DPAD-DOWN": dirs = ["down"]
		"DPAD-LEFT": dirs = ["left"]
		"DPAD-RIGHT": dirs = ["right"]
		"DPAD-UD": dirs = ["up", "down"]
		"DPAD-LR": dirs = ["left", "right"]
		_: dirs = ["up", "down", "left", "right"]
	var arm := size * 0.36
	var cx := x + size / 2.0
	var cy := y + size / 2.0
	var r := size * 0.1
	# Shadow + base cross.
	gfx.rrect(x, cy - arm / 2.0 + 1.5, size, arm, r, PAD_EDGE)
	gfx.rrect(cx - arm / 2.0, y + 1.5, arm, size, r, PAD_EDGE)
	gfx.rrect(x, cy - arm / 2.0, size, arm, r, PAD_CAP)
	gfx.rrect(cx - arm / 2.0, y, arm, size, r, PAD_CAP)
	var reach := size / 2.0 - arm / 2.0     # length of one arm from the center square
	var t := arm * 0.3                      # arrow half-size
	var ink := Color8(28, 30, 38)
	for d in dirs:
		var ax := cx
		var ay := cy
		match d:
			"up":
				gfx.rrect4(cx - arm / 2.0, y, arm, reach + 1, r, r, 0, 0, PAD_LIT)
				ay = y + reach * 0.5
				gfx.poly([ax - t, ay + t * 0.55, ax + t, ay + t * 0.55, ax, ay - t * 0.75], ink)
			"down":
				gfx.rrect4(cx - arm / 2.0, y + size - reach - 1, arm, reach + 1, 0, 0, r, r, PAD_LIT)
				ay = y + size - reach * 0.5
				gfx.poly([ax - t, ay - t * 0.55, ax + t, ay - t * 0.55, ax, ay + t * 0.75], ink)
			"left":
				gfx.rrect4(x, cy - arm / 2.0, reach + 1, arm, r, 0, 0, r, PAD_LIT)
				ax = x + reach * 0.5
				gfx.poly([ax + t * 0.55, ay - t, ax + t * 0.55, ay + t, ax - t * 0.75, ay], ink)
			"right":
				gfx.rrect4(x + size - reach - 1, cy - arm / 2.0, reach + 1, arm, 0, r, r, 0, PAD_LIT)
				ax = x + size - reach * 0.5
				gfx.poly([ax - t * 0.55, ay - t, ax - t * 0.55, ay + t, ax + t * 0.75, ay], ink)
	gfx.circle(cx, cy, arm * 0.18, Color8(40, 44, 54))


## Width of the text, including leading/trailing spaces.
static func _text_width(f: UiFont, s: String) -> float:
	return f.width("." + s + ".") - f.width("..")


static func width(f: UiFont, markup: String) -> float:
	var w := 0.0
	var i := 0
	while i < markup.length():
		var open := markup.find("[", i)
		var close := -1 if open < 0 else markup.find("]", open)
		if open < 0 or close < 0:
			w += _text_width(f, markup.substr(i))
			break
		if open > i:
			w += _text_width(f, markup.substr(i, open - i))
		w += cap_width(f, markup.substr(open + 1, close - open - 1)) + 2 * MARGIN
		i = close + 1
	return w


## Draws mixed text/keys starting at x; returns the total width.
static func draw(gfx: Gfx, f: UiFont, markup: String, x: float, y: float, c: Color) -> float:
	var cx := x
	var i := 0
	while i < markup.length():
		var open := markup.find("[", i)
		var close := -1 if open < 0 else markup.find("]", open)
		if open < 0 or close < 0:
			var rest := markup.substr(i)
			gfx.text(f, rest, cx, y, c)
			cx += _text_width(f, rest)
			break
		if open > i:
			var s := markup.substr(i, open - i)
			gfx.text(f, s, cx, y, c)
			cx += _text_width(f, s)
		cx += MARGIN
		cx += cap(gfx, f, markup.substr(open + 1, close - open - 1), cx, y)
		cx += MARGIN
		i = close + 1
	return cx - x


static func draw_centered(gfx: Gfx, f: UiFont, markup: String, center_x: float, y: float, c: Color) -> void:
	draw(gfx, f, markup, center_x - width(f, markup) / 2.0, y, c)


static func draw_right(gfx: Gfx, f: UiFont, markup: String, right_x: float, y: float, c: Color) -> void:
	draw(gfx, f, markup, right_x - width(f, markup), y, c)
