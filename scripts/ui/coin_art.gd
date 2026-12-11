class_name CoinArt
extends RefCounted
## The silver coin-toss coin.
## Heads: the home team's logo struck in silver, the team name around the top of the rim
## and its founding year around the bottom. Tails: "2026 GAME COIN" around the top, a
## shield with stars and a football in the middle, "TAILS" at the bottom.

const RIM_DARK := Color8(128, 131, 139)
const RIM := Color8(176, 179, 186)
const FACE := Color8(206, 209, 215)
const FACE_LIGHT := Color8(228, 230, 235)
const ENGRAVE := Color8(96, 99, 108)
const ENGRAVE_HI := Color8(250, 251, 253)


## squash: horizontal scale 0..1 while the coin spins (1 = facing the viewer).
static func draw(g: Gfx, home: Team, heads: bool, cx: float, cy: float, r: float, squash: float) -> void:
	if squash < 0.14:
		_draw_edge(g, cx, cy, r, squash)
		return
	g.push()
	g.translate(cx, cy)
	g.scale(squash, 1.0)
	_draw_face(g, home, heads, r)
	g.pop()


static func _draw_edge(g: Gfx, cx: float, cy: float, r: float, squash: float) -> void:
	var w := maxf(5, 2 * r * squash + 6)
	g.rrect(cx - w / 2.0, cy - r, w, 2 * r, 3, RIM_DARK)
	g.rect(cx - w / 2.0 + 1.5, cy - r + 2, w - 3, 2 * r - 4, RIM)
	var y := cy - r + 4
	while y < cy + r - 3:
		g.rect(cx - w / 2.0 + 1.5, y, w - 3, 1, Color8(110, 112, 120))   # reeded edge
		y += 3.5


static func _draw_face(g: Gfx, home: Team, heads: bool, r: float) -> void:
	# Rim with reeding, then a raised inner border, then the field of the coin.
	g.circle(0, 0, r, RIM_DARK)
	g.circle(0, 0, r - 2, RIM)
	for deg in range(0, 360, 5):
		var a := deg_to_rad(deg)
		g.line(cos(a) * (r - 1), sin(a) * (r - 1), cos(a) * (r - 6), sin(a) * (r - 6), RIM_DARK, 1.0)
	var inner := r * 0.9
	g.circle(0, 0, inner, Color8(150, 153, 161))
	var field := inner - 2.5
	# Soft radial sheen: brighter toward the upper left, like polished metal.
	for i in 10:
		var t := i / 9.0
		var rr := field * (1 - t * 0.55)
		var off := -field * 0.12 * t
		g.circle(off, off, rr, FACE.lerp(FACE_LIGHT, t))
	# Inner lettering ring.
	var ring := r * 0.62
	g.ci.draw_arc(Vector2.ZERO, ring - 0.8, 0, TAU, 120, Color8(160, 163, 171, 204), 1.6, true)
	var text_r := r * 0.755
	if heads:
		_arc_text(g, Teams.full_name(home), text_r, true)
		var year := Teams.founded(home)
		_arc_text(g, "ESTABLISHED " + str(year) if year > 0 else home.name.to_upper(), text_r, false)
		var logo := home.logo()
		var max_w := ring * 1.62
		var max_h := ring * 1.25
		var s := minf(max_w / logo.get_width(), max_h / logo.get_height())
		var lw := logo.get_width() * s
		var lh := logo.get_height() * s
		var silver := Assets.silver(home.abbr)
		g.image(silver, -lw / 2.0 + 1.2, -lh / 2.0 + 1.6, lw, lh, Color(0, 0, 0, 0.35))   # struck shadow
		g.image(silver, -lw / 2.0, -lh / 2.0, lw, lh)
	else:
		_arc_text(g, "2026 GAME COIN", text_r, true)
		_arc_text(g, "TAILS", text_r, false)
		_draw_shield(g, ring * 0.78)
		for side in [-1, 1]:
			for k in [-1, 0, 1]:
				var a := deg_to_rad(180 + k * 16 if side < 0 else k * 16)
				_star(g, cos(a) * text_r, sin(a) * text_r, r * 0.055)


## Lettering that follows the rim: across the top, or along the bottom (still upright).
static func _arc_text(g: Gfx, text: String, radius: float, top: bool) -> void:
	var f := Fonts.coin
	var spacing := 1.5
	var total := 0.0
	for i in text.length():
		total += f.width(text.substr(i, 1)) + spacing
	total -= spacing
	var span := total / radius
	var a := -PI / 2 - span / 2 if top else PI / 2 + span / 2
	for i in text.length():
		var ch := text.substr(i, 1)
		var cw := f.width(ch)
		var step := (cw + spacing) / radius
		var mid := a + (cw / 2.0) / radius if top else a - (cw / 2.0) / radius
		var px := cos(mid) * radius
		var py := sin(mid) * radius
		var rot := rad_to_deg(mid + PI / 2 if top else mid - PI / 2)
		g.push()
		g.rotate_about(px, py, rot)
		var tx := px - cw / 2.0
		var ty := py - f.height() / 2.0
		g.text(f, ch, tx + 0.8, ty + 0.8, ENGRAVE_HI)
		g.text(f, ch, tx, ty, ENGRAVE)
		g.pop()
		a = a + step if top else a - step


## A shield with a row of stars and a football, embossed.
static func _draw_shield(g: Gfx, s: float) -> void:
	g.push()
	g.translate(1.5, 2)
	g.poly(_shield(s), Color(0, 0, 0, 0.18))
	g.pop()
	g.poly(_shield(s), ENGRAVE)
	g.poly(_shield(s * 0.9), FACE_LIGHT)
	# Top band with stars.
	var band_y := -s * 0.62
	g.rect(-s * 0.72, band_y - s * 0.14, s * 1.44, s * 0.34, Color8(178, 181, 189))
	for i in range(-3, 4):
		if i != 0:
			_star(g, i * s * 0.2, band_y + s * 0.02, s * 0.07)
	# Football in the middle.
	var fw := s * 0.95
	var fh := s * 0.5
	var fy := s * 0.18
	g.oval(-fw / 2.0, fy - fh / 2.0, fw, fh, ENGRAVE)
	g.oval(-fw / 2.0 + 2.5, fy - fh / 2.0 + 2.5, fw - 5, fh - 5, Color8(186, 189, 196))
	g.rect(-fw * 0.22, fy - 1, fw * 0.44, 2, ENGRAVE)
	for i in range(-2, 3):
		g.rect(i * fw * 0.09 - 0.75, fy - fh * 0.16, 1.5, fh * 0.32, ENGRAVE)


static func _shield(s: float) -> Array:
	var p := [[-0.78, -0.92], [-0.3, -0.84], [0, -1.0], [0.3, -0.84], [0.78, -0.92],
			[0.82, -0.2], [0.66, 0.45], [0, 1.0], [-0.66, 0.45], [-0.82, -0.2]]
	var out := []
	for q in p:
		out.append(q[0] * s)
		out.append(q[1] * s)
	return out


static func _star(g: Gfx, cx: float, cy: float, r: float) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2 + i * PI / 5
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(Vector2(cx + cos(a) * rr, cy + sin(a) * rr))
	g.push()
	g.translate(0.6, 0.6)
	g.poly_v(pts, ENGRAVE_HI)
	g.pop()
	g.poly_v(pts, ENGRAVE)
