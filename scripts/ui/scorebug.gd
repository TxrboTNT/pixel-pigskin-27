class_name Scorebug
extends RefCounted
## The broadcast scorebug: team panels (logo, abbreviation, record, score, timeouts) around a
## center block (quarter, game clock, play clock) with down & distance in an orange band.
##
## `s` (from GameScreen._bug_state): {at, ht: Team, sa, sh: int, q, time, dd: String, pc: int,
##   poss: 0 none / 1 away / 2 home, to_a, to_h: int, rec_a, rec_h: String ("" = none),
##   status: "" or "FINAL" / "HALFTIME" / "END 1ST", urgent: bool, day: String}

const RED := Color8(230, 50, 50)
## How tall each bug is on screen (canvas px).
const HEIGHT := {"PIX": 74.0}

static var _faces := {}
static var _fonts := {}


static func draw(g: Gfx, _net: String, s: Dictionary, cx: float, y: float, h: float) -> void:
	_pix(g, s, cx, y + h / 2.0)


# ================================================================ drawing in reference coordinates

## Maps the reference box (x0, y0)-(x1, y1) onto the screen, centered on (cx, cy), HEIGHT[net] tall.
static func _begin(g: Gfx, net: String, cx: float, cy: float, x0: float, y0: float, x1: float, y1: float) -> void:
	var k: float = HEIGHT[net] / (y1 - y0)
	g.push()
	g.translate(cx - (x0 + x1) / 2.0 * k, cy - (y0 + y1) / 2.0 * k)
	g.scale(k, k)


static func _face(kind: String) -> Font:
	if not _faces.has(kind):
		var f := SystemFont.new()
		match kind:
			"heavy":
				f.font_names = ["Arial Black", "Helvetica Neue", "Arial"]
				f.font_weight = 900
			"italic":
				f.font_names = ["Arial Black", "Helvetica Neue", "Arial"]
				f.font_weight = 900
				f.font_italic = true
			_:
				f.font_names = ["Helvetica Neue", "Arial"]
				f.font_weight = 700
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		_faces[kind] = f
	return _faces[kind]


## A font whose capital letters are `cap` px tall.
static func _font(kind: String, cap: float) -> UiFont:
	var size := maxi(6, roundi(cap / 0.72))
	var key := kind + str(size)
	if not _fonts.has(key):
		_fonts[key] = UiFont.new(_face(kind), size)
	return _fonts[key]


## Text with its capitals centered vertically on `cy`. align: 0 left, 1 center, 2 right.
static func _t(g: Gfx, kind: String, cap: float, s: String, x: float, cy: float, c: Color, align: int = 1, shadow: float = 0.0) -> float:
	var f := _font(kind, cap)
	var w := f.width(s)
	var lx := x - (w / 2.0 if align == 1 else (w if align == 2 else 0.0))
	var ty := cy + cap / 2.0 - f.ascent()
	if shadow > 0:
		g.text(f, s, lx + shadow * 0.6, ty + shadow, Color(0, 0, 0, 0.5))
	g.text(f, s, lx, ty, c)
	return w


## "1st" as a big "1" and a smaller "ST" (or "st"), sharing the baseline. Returns its width.
static func _ordinal(g: Gfx, kind: String, cap: float, q: String, x: float, cy: float, c: Color, align: int = 1,
		lower: bool = false, draw_it: bool = true) -> float:
	var num := q
	var suf := ""
	if q.length() > 1 and q.substr(0, 1).is_valid_int():
		num = q.substr(0, 1)
		suf = q.substr(1)
	suf = suf.to_lower() if lower else suf.to_upper()
	num = num.to_upper()
	var big := _font(kind, cap)
	var small := _font(kind, cap * (0.78 if lower else 0.72))
	var w := big.width(num) + small.width(suf) + (1.0 if suf != "" else 0.0)
	if not draw_it:
		return w
	var lx := x - (w / 2.0 if align == 1 else (w if align == 2 else 0.0))
	var base := cy + cap / 2.0
	g.text(big, num, lx, base - big.ascent(), c)
	g.text(small, suf, lx + big.width(num) + 1, base - small.ascent(), c)
	return w


## Down & distance, e.g. "1ST & 10" with a small-caps ordinal (or "1st & 10" when `lower`).
static func _down(g: Gfx, kind: String, cap: float, dd: String, x: float, cy: float, c: Color, align: int = 1, lower: bool = false) -> void:
	var parts := dd.split(" ", false, 1)
	if parts.size() < 2 or not parts[0].substr(0, 1).is_valid_int():
		_t(g, kind, cap, dd.to_upper(), x, cy, c, align)
		return
	var rest := " " + (parts[1] if lower else parts[1].to_upper())
	var f := _font(kind, cap)
	var w := _ordinal(g, kind, cap, parts[0], 0, 0, c, 0, lower, false) + f.width(rest)
	var lx := x - (w / 2.0 if align == 1 else (w if align == 2 else 0.0))
	lx += _ordinal(g, kind, cap, parts[0], lx, cy, c, 0, lower)
	g.text(f, rest, lx, cy + cap / 2.0 - f.ascent(), c)


static func _logo(g: Gfx, t: Team, cx: float, cy: float, bw: float, bh: float) -> void:
	var lg := t.logo()
	if lg == null:
		return
	var sc := minf(bw / lg.get_width(), bh / lg.get_height())
	g.image(lg, cx - lg.get_width() * sc / 2.0, cy - lg.get_height() * sc / 2.0, lg.get_width() * sc, lg.get_height() * sc)


## Three timeout marks centered on `cx` (the used ones dimmed).
static func _dashes(g: Gfx, cx: float, y: float, left: int, w: float, h: float, gap: float, c: Color, r: float = 0.0) -> void:
	var x := cx - (w * 3 + gap * 2) / 2.0
	for i in 3:
		var col := c if i < left else Color(c.r, c.g, c.b, c.a * 0.25)
		if r > 0:
			g.rrect(x + i * (w + gap), y, w, h, r, col)
		else:
			g.rect(x + i * (w + gap), y, w, h, col)


## Horizontal gradient in strips (left color -> right color).
static func _hgrad(g: Gfx, x: float, y: float, w: float, h: float, c0: Color, c1: Color) -> void:
	var n := 32
	for i in n:
		g.rect(x + w * i / n, y, w / n + 0.6, h, c0.lerp(c1, float(i) / (n - 1)))


## Vertical gradient (top color -> bottom color).
static func _vgrad(g: Gfx, x: float, y: float, w: float, h: float, c0: Color, c1: Color) -> void:
	var n := 16
	for i in n:
		g.rect(x, y + h * i / n, w, h / n + 0.6, c0.lerp(c1, float(i) / (n - 1)))


## The team's color for a background panel (very light primaries use the other color).
static func _col(t: Team) -> Color:
	return t.alt if Gfx.luminance(t.primary) > 0.72 else t.primary


## A team color that shows up against black (very dark primaries use the other color).
static func _bright(t: Team) -> Color:
	return t.alt if Gfx.luminance(t.primary) < 0.06 else t.primary


static func _score(s: Dictionary, side: int) -> String:
	return str(s.sa if side == 0 else s.sh)


static func _to(s: Dictionary, side: int) -> int:
	return s.to_a if side == 0 else s.to_h


static func _team(s: Dictionary, side: int) -> Team:
	return s.at if side == 0 else s.ht


static func _clock_col(s: Dictionary, c: Color) -> Color:
	return RED if s.urgent else c


static func _pc_col(s: Dictionary, c: Color) -> Color:
	return RED if int(s.pc) <= 5 else c


# ================================================================ the bug  (reference box 0,0 - 1000,134)

const ORANGE := Color8(240, 120, 40)


static func _pix(g: Gfx, s: Dictionary, cx: float, cy: float) -> void:
	_begin(g, "PIX", cx, cy, 0, 0, 1000, 134)
	g.rrect(5, 8, 1000, 134, 14, Color(0, 0, 0, 0.35))
	g.rrect(0, 0, 1000, 134, 14, Color8(14, 18, 28))
	for side in 2:
		var t := _team(s, side)
		var px := 6.0 if side == 0 else 644.0
		g.rrect(px, 6, 350, 122, 10, _col(t))
		_vgrad(g, px + 4, 6, 342, 58, Color(1, 1, 1, 0.16), Color(1, 1, 1, 0.0))
		_logo(g, t, px + 60.0 if side == 0 else px + 290.0, 64, 96, 90)
		var ax := px + 172.0 if side == 0 else px + 178.0
		_t(g, "heavy", 30, t.abbr, ax, 38, Color.WHITE, 1, 2)
		var rec: String = s.rec_a if side == 0 else s.rec_h
		if rec != "":
			_t(g, "bold", 17, rec, ax, 74, Color(1, 1, 1, 0.82))
		_dashes(g, ax, 102, _to(s, side), 26, 6, 8, Color.WHITE, 3)
		var sx := px + 292.0 if side == 0 else px + 58.0
		g.rrect(sx - 46, 14, 92, 106, 8, Color(0, 0, 0, 0.3))
		_t(g, "heavy", 54, _score(s, side), sx, 62, Color.WHITE, 1, 2)
		if s.poss == side + 1:
			g.rrect(sx - 15, 98, 30, 14, 7, Color8(150, 78, 32))
			g.rect(sx - 6, 104, 12, 2, Color.WHITE)
	g.rect(356, 6, 288, 72, Color8(26, 32, 48))
	if s.status != "":
		_t(g, "heavy", 26, s.status, 500, 42, Color.WHITE)
	else:
		_ordinal(g, "heavy", 22, s.q, 368, 42, Color8(255, 190, 120), 0)
		_t(g, "heavy", 32, s.time, 500, 42, _clock_col(s, Color.WHITE))
		g.rrect(572, 20, 60, 44, 6, RED if int(s.pc) <= 5 else Color8(64, 74, 98))
		_t(g, "bold", 22, "%02d" % int(s.pc), 602, 42, Color.WHITE)
	g.rect(356, 80, 288, 48, ORANGE)
	var dd := str(s.dd) if s.status == "" and str(s.dd) != "" else "PIXEL PIGSKIN"
	_down(g, "heavy", 24, dd, 500, 104, Color.WHITE)
	g.pop()
