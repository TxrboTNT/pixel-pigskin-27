class_name MenuStyle
extends RefCounted
## Drawing pieces for the menus (main menu and franchise): slanted menu bars, panels, the
## game's wordmark, a team-colored background and the "now playing" box.

const SKEW := 14.0
const BAR_H := 48.0
const NAVY := Color8(10, 16, 34)
const BAR := Color8(232, 234, 240)
const BAR_TEXT := Color8(16, 22, 38)
const SEL := Color8(26, 100, 204)
const SEL_EDGE := Color8(130, 190, 255)
const ORANGE := Color8(250, 120, 30)
const PANEL := Color(0.03, 0.05, 0.11, 0.86)
const MUTED := Color8(170, 178, 196)

const TRACKS := {"theme.wav": "Pixel Pigskin Theme"}


## Deep navy with slow diagonal streaks and a faded logo of the featured team.
static func background(g: Gfx, w: float, h: float, team: Team, t: float) -> void:
	g.rect(0, 0, w, h + 400, NAVY)
	if team != null:
		var c := team.primary
		for k in 7:
			var x := w * 0.32 + k * 150.0 + fmod(t * 18.0, 150.0)
			g.poly([x, 0, x + 70, 0, x - 230, h, x - 300, h], Color(c.r, c.g, c.b, 0.07))
		var logo := team.logo()
		if logo != null:
			var s := minf(w * 0.55 / logo.get_width(), h * 0.95 / logo.get_height())
			g.image(logo, w * 0.62 - logo.get_width() * s / 2.0, h * 0.48 - logo.get_height() * s / 2.0,
					logo.get_width() * s, logo.get_height() * s, Color(1, 1, 1, 0.07))
	for i in 10:
		g.rect(0, h * i / 10.0, w, h / 10.0 + 1, Color(0, 0, 0, i * 0.025))


## "PIXEL PIGSKIN" with a "27" badge (this game's own name).
static func wordmark(g: Gfx, x: float, y: float, sub: String = "") -> void:
	var f := Fonts.wordmark
	var t1 := "PIXEL PIGSKIN"
	g.text(f, t1, x + 3, y + 3, Color(0, 0, 0, 0.6))
	g.text(f, t1, x, y, Color.WHITE)
	var bx := x + f.width(t1) + 16
	var bw := Fonts.wordmark.width("27") + 24
	g.poly([bx + 10, y + 6, bx + bw + 10, y + 6, bx + bw, y + f.height() - 4, bx, y + f.height() - 4], ORANGE)
	g.text(f, "27", bx + 12, y, Color.WHITE)
	if sub != "":
		g.text(Fonts.bar_small, sub, x + 4, y + f.height() + 2, MUTED)


## A slanted menu bar; returns its rectangle (for mouse clicks).
static func bar(g: Gfx, x: float, y: float, w: float, label: String, selected: bool, f: UiFont = null, badge: String = "") -> Rect2:
	if f == null:
		f = Fonts.bar
	var h := BAR_H
	var pts := [x + SKEW, y, x + w + SKEW, y, x + w, y + h, x, y + h]
	g.poly([pts[0] + 4, pts[1] + 4, pts[2] + 4, pts[3] + 4, pts[4] + 4, pts[5] + 4, pts[6] + 4, pts[7] + 4], Color(0, 0, 0, 0.4))
	g.poly(pts, SEL if selected else BAR)
	if selected:
		g.poly([x + SKEW, y, x + w + SKEW, y, x + w + SKEW - 1.0, y + 3, x + SKEW - 0.5, y + 3], SEL_EDGE)
	var tx := x + 26
	if selected:
		var key := "(A)" if Controls.any_pad() else "ENTER"
		tx += KeyHint.cap(g, Fonts.bar_small, key, tx - 4, y + (h - Fonts.bar_small.height()) / 2.0) + 10
	g.text(f, label, tx, y + (h - f.height()) / 2.0, Color.WHITE if selected else BAR_TEXT)
	if badge != "":
		var bf := Fonts.stat_header
		var bw := bf.width(badge) + 16
		g.rrect(x + w - bw - 8, y + 12, bw, 22, 5, ORANGE if not selected else Color.WHITE)
		g.text(bf, badge, x + w - bw, y + 16, Color.WHITE if not selected else SEL)
	return Rect2(x, y, w + SKEW, h)


static func panel(g: Gfx, x: float, y: float, w: float, h: float, title: String = "") -> void:
	g.rrect(x, y, w, h, 8, PANEL)
	if title != "":
		g.rrect(x, y, w, 30, 8, Color(1, 1, 1, 0.06))
		g.text(Fonts.stat_header, title, x + 14, y + 9, Color8(250, 189, 22))


## The track playing, like a stadium soundtrack ticker.
static func now_playing(g: Gfx, x: float, y: float, track_file: String) -> void:
	var name: String = TRACKS.get(track_file, track_file.get_basename())
	var w := 360.0
	var h := 62.0
	g.rrect(x, y, w, h, 8, Color(0.95, 0.95, 0.97))
	g.rrect(x, y, 10, h, 4, ORANGE)
	g.circle(x + 40, y + h / 2.0, 20, NAVY)
	g.poly([x + 34, y + 20, x + 34, y + 42, x + 52, y + 31], Color.WHITE)
	g.text(Fonts.stat_header, "NOW PLAYING", x + 72, y + 12, Color8(120, 126, 140))
	g.text(Fonts.list_bold, name, x + 72, y + 30, NAVY)


## Hints along the bottom right.
static func hints(g: Gfx, markup: String, right_x: float, y: float) -> void:
	KeyHint.draw_right(g, Fonts.runpass, markup, right_x, y, Color8(220, 224, 234))


static func select_cap() -> String:
	return "[(A)]" if Controls.any_pad() else "[ENTER]"


static func back_cap() -> String:
	return "[(B)]" if Controls.any_pad() else "[ESC]"
