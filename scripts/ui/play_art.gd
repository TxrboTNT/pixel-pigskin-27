class_name PlayArt
extends RefCounted
## Draws play diagrams procedurally: formation alignment, routes, run paths and blocking,
## in the style of a coach's call sheet.
## Diagram space is in yards: x from -24 (left) to 24 (right), y from -9 (backfield) to
## 21 (downfield), line of scrimmage at y = 0.

const FIELD := Color8(30, 34, 33)
const YARD_LINE := Color8(255, 255, 255, 18)
const LOS := Color8(110, 150, 255, 140)
const ROUTE := Color8(232, 212, 72)
const PRIMARY := Color8(245, 92, 70)
const RUN_PATH := Color8(245, 92, 70)
const BLOCK := Color8(200, 200, 200, 204)
const PULL := Color8(255, 160, 60)
const OFFENSE := Color8(240, 240, 240)
const DEFENSE := Color8(240, 90, 90)
const DEEP_ZONE := Color8(70, 130, 255, 76)
const DEEP_EDGE := Color8(120, 170, 255, 217)
const UNDER_ZONE := Color8(250, 200, 40, 61)
const UNDER_EDGE := Color8(250, 210, 60, 217)
const MAN_LINE := Color8(240, 110, 110, 217)
const REFERENCE := Color8(240, 240, 240, 89)

const X_MIN := -24.0
const X_MAX := 24.0
const Y_MIN := -9.0
const Y_MAX := 21.0
const OL_X := [-4.0, -2.0, 0.0, 2.0, 4.0]
## Generic 11-personnel offense used as a reference on defensive diagrams.
const REF_RECEIVERS := [Vector2(-20, -0.4), Vector2(-11, -1), Vector2(6, -0.5), Vector2(20, -0.4)]


## Maps diagram yards onto a card rectangle. y_min/y_max: the slice of the field shown.
class Box:
	var x: float
	var y: float
	var w: float
	var h: float
	var y_min: float
	var y_max: float

	func _init(bx: float, by: float, bw: float, bh: float, ymin: float = -9.0, ymax: float = 21.0) -> void:
		x = bx; y = by; w = bw; h = bh; y_min = ymin; y_max = ymax

	func px(yd: float) -> float:
		return x + (yd - PlayArt.X_MIN) / (PlayArt.X_MAX - PlayArt.X_MIN) * w

	func py(yd: float) -> float:
		return y + (y_max - yd) / (y_max - y_min) * h


static func _background(g: Gfx, b: Box) -> void:
	g.rect(b.x, b.y, b.w, b.h, FIELD)
	for yd in range(-5, 21, 5):
		if yd > b.y_min and yd < b.y_max:
			g.rect(b.x, b.py(yd), b.w, 1, YARD_LINE)
	g.rect(b.x, b.py(0) - 0.5, b.w, 1.5, LOS)


# ---------------------------------------------------------------- offense

## Formation only (for the formation picker).
static func draw_formation(g: Gfx, f: OffFormation, x: float, y: float, w: float, h: float) -> void:
	var b := Box.new(x, y, w, h, -8.5, 5)
	_background(g, b)
	_draw_offense(g, b, f, "")


## Full play: routes, run paths and blocking over the formation.
static func draw_play(g: Gfx, p: OffPlay, x: float, y: float, w: float, h: float) -> void:
	var b := Box.new(x, y, w, h)
	_background(g, b)
	_draw_line_blocking(g, b, p)
	for role in p.routes:
		if p.formation.spots.has(role):
			var s: Vector2 = p.formation.spots[role]
			_draw_assignment(g, b, p, role, p.routes[role], s.x, s.y)
	_draw_offense(g, b, p.formation, p.primary)


static func _draw_offense(g: Gfx, b: Box, f: OffFormation, primary: String) -> void:
	# Offensive line as squares, center in the middle.
	for ox in OL_X:
		g.rect(b.px(ox) - 2.5, b.py(-0.6) - 2.5, 5, 5, OFFENSE)
	for role in f.spots:
		var s: Vector2 = f.spots[role]
		var is_primary: bool = role == primary
		g.circle(b.px(s.x), b.py(s.y), 3.6 if is_primary else 3.0, PRIMARY if is_primary else OFFENSE)


static func _is_zone_run(run: String) -> bool:
	return run == "iz" or run == "oz" or run == "read"


static func _run_code(p: OffPlay) -> String:
	for code in p.routes.values():
		if code in ["dive", "iz", "oz", "power", "counter", "toss", "draw", "iso", "trap", "jet", "read", "qbdraw", "sneak"]:
			return code
	return ""


## Offensive line: zone steps, down blocks with pullers, or pass protection.
static func _draw_line_blocking(g: Gfx, b: Box, p: OffPlay) -> void:
	var sd := p.side
	var run := _run_code(p) if p.is_run() else ""
	for ox in OL_X:
		if run == "":
			# pass protection: a bar just behind each lineman
			g.rect(b.px(ox) - 3, b.py(-1.5), 6, 1.6, BLOCK)
			continue
		var pulls_power: bool = run == "power" and ox == -2 * sd
		var pulls_counter: bool = run == "counter" and (ox == -2 * sd or ox == -4 * sd)
		var pulls_trap: bool = run == "trap" and ox == -2 * sd
		if pulls_power or pulls_counter or pulls_trap:
			var tx := sd * 1.5 if pulls_trap else (sd * 5.5 if ox == -4 * sd else sd * 4.5)
			_polyline(g, b, [Vector2(ox, -0.6), Vector2(ox, -1.8), Vector2(tx, -1.2), Vector2(tx, 0.8)], true, 1.6, PULL)
			continue
		var tx2: float = ox + sd * 1.3 if _is_zone_run(run) else ox - sd * 0.6
		_block_line(g, b, ox, -0.6, tx2, 1.3)


static func _pts(xy: Array) -> Array:
	var out := []
	for i in range(0, xy.size(), 2):
		out.append(Vector2(xy[i], xy[i + 1]))
	return out


static func _draw_assignment(g: Gfx, b: Box, p: OffPlay, role: String, code: String, x: float, y: float) -> void:
	var s := -1 if x < 0 else 1        # receiver's outside direction
	var sd := p.side                    # play direction (runs, boots)
	var primary := role == p.primary
	var path := []
	var color := PRIMARY if primary else ROUTE
	match code:
		"go": path = _pts([x, y, x, 18])
		"fade": path = _pts([x, y, x + 1.5 * s, 18])
		"seam": path = _pts([x, y, x, 17])
		"slant": path = _pts([x, y, x, 2, x - 6 * s, 8])
		"quick_out": path = _pts([x, y, x, 4, x + 4 * s, 4])
		"out": path = _pts([x, y, x, 10, x + 6 * s, 10])
		"dig": path = _pts([x, y, x, 11, x - 11 * s, 11])
		"curl": path = _pts([x, y, x, 9, x - 1.5 * s, 7.5])
		"hitch": path = _pts([x, y, x, 6, x - 0.8 * s, 5])
		"comeback": path = _pts([x, y, x, 14, x + 2 * s, 12])
		"post": path = _pts([x, y, x, 10, x - 7 * s, 19])
		"corner": path = _pts([x, y, x, 9, x + 7 * s, 17])
		"flat": path = _pts([x, y, x + 2 * s, 1.5, x + 9 * s, 3])
		"wheel": path = _pts([x, y, x + 5 * s, 1, x + 8 * s, 4, x + 8 * s, 17])
		"drag": path = _pts([x, y, x, 1.5, x - 16 * s, 2.5])
		"shallow": path = _pts([x, y, x, 3, x - 14 * s, 4.5])
		"cross": path = _pts([x, y, x, 7, x - 18 * s, 13])
		"sit": path = _pts([x, y, x, 6, x - 0.6 * s, 5.4])
		"swing":
			var d := (-1 if x <= 0 else 1) if role == "RB" else s
			path = _pts([x, y, x + 3 * d, y - 0.3, x + 9 * d, 0.5])
		"texas":
			var d2 := -1 if x <= 0 else 1
			path = _pts([x, y, x + 3 * d2, 0.5, x + 1.5 * d2, 6])
		"screen":
			if role == "RB":
				var d3 := -1 if x <= 0 else 1
				path = _pts([x, y, x + 2 * d3, y + 1, x + 7 * d3, -1.5])
			else:
				# receiver works back inside behind the blockers
				path = _pts([x, y, x - s, y - 1.6, x - 4.5 * s, y - 1.3])
		"bubble": path = _pts([x, y, x + 1.2 * s, y - 1.6, x + 4.5 * s, y - 1.1])
		"block":
			_block_line(g, b, x, y, x, y + 1.3)
			return
		# ---- runs ----
		"dive": path = _pts([x, y, sd, -0.5, sd, 6])
		"iz": path = _pts([x, y, 3 * sd, 0, 3 * sd, 7])
		"oz": path = _pts([x, y, 6 * sd, -1.2, 10 * sd, 1, 11 * sd, 7])
		"power": path = _pts([x, y, sd, y + 1.5, 4.5 * sd, 0, 5 * sd, 7])
		"counter": path = _pts([x, y, x - 1.2 * sd, y + 0.4, 4.5 * sd, 0, 5 * sd, 7])
		"toss": path = _pts([x, y, 8 * sd, y + 1, 12 * sd, 0, 13 * sd, 6])
		"draw": path = _pts([x, y, x, y + 1.2, 0.5 * sd, 6])
		"iso": path = _pts([x, y, sd, 0, sd, 7])
		"trap": path = _pts([x, y, 1.5 * sd, 0, 1.5 * sd, 7])
		"jet": path = _pts([x, y, x - 4 * s, -2.6, 0, -2.8, -12 * s, -2.2, -15 * s, 6])
		"read": path = _pts([x, y, x - sd * 4, -3, -sd * 9, 4])
		"qbdraw": path = _pts([x, y, x, y + 1, 0.5 * sd, 5])
		"sneak": path = _pts([x, y, 0, 3])
		"fake":
			path = _pts([x, y, x + 2 * sd, y + 2.2])
			color = Color8(200, 200, 200, 178)
		"lead":
			_block_line(g, b, x, y, 1.5 * sd, 0.8)
			return
		"boot":
			path = _pts([x, y, 2 * sd, -4.6, 8 * sd, -3.8])
			color = Color8(150, 200, 255)
		_:
			return
	var is_run_path := p.is_run() and (role == p.primary or code == "jet" or code == "read")
	_polyline(g, b, path, true, 2.6 if is_run_path else (2.0 if primary else 1.7), RUN_PATH if is_run_path else color)


static func _polyline(g: Gfx, b: Box, path: Array, arrow: bool, width: float, c: Color) -> void:
	# Keep every route on the card: breaks toward the sideline stop at the sideline.
	var pts := []
	for p in path:
		pts.append(Vector2(clampf(p.x, X_MIN + 1.2, X_MAX - 1.2), clampf(p.y, b.y_min + 0.6, b.y_max - 0.8)))
	var n := pts.size()
	for i in n - 1:
		var x1 := b.px(pts[i].x)
		var y1 := b.py(pts[i].y)
		var x2 := b.px(pts[i + 1].x)
		var y2 := b.py(pts[i + 1].y)
		if arrow and i == n - 2:
			# stop the shaft where the arrowhead begins
			var ang := atan2(y2 - y1, x2 - x1)
			var l := minf(_arrow_len(width), Vector2(x2 - x1, y2 - y1).length())
			x2 -= cos(ang) * l * 0.6
			y2 -= sin(ang) * l * 0.6
		g.line(x1, y1, x2, y2, c, width)
		if i > 0:
			g.circle(x1, y1, width / 2.0, c)   # round the joint
	if arrow and n >= 2:
		var a: Vector2 = pts[n - 2]
		var e: Vector2 = pts[n - 1]
		_arrow_head(g, b.px(a.x), b.py(a.y), b.px(e.x), b.py(e.y), width, c)


static func _arrow_len(width: float) -> float:
	return 4.5 + width * 1.6


static func _arrow_head(g: Gfx, x1: float, y1: float, x2: float, y2: float, width: float, c: Color) -> void:
	var ang := atan2(y2 - y1, x2 - x1)
	var l := _arrow_len(width)
	var half := 2.2 + width
	var bx := x2 - cos(ang) * l
	var by := y2 - sin(ang) * l
	var nx := -sin(ang) * half
	var ny := cos(ang) * half
	g.poly([x2, y2, bx + nx, by + ny, bx - nx, by - ny], c)


## A blocking assignment: short line ending in a perpendicular bar.
static func _block_line(g: Gfx, b: Box, x1: float, y1: float, x2: float, y2: float) -> void:
	var ax := b.px(x1)
	var ay := b.py(y1)
	var cx := b.px(x2)
	var cy := b.py(y2)
	g.line(ax, ay, cx, cy, BLOCK, 1.4)
	var ang := atan2(cy - ay, cx - ax)
	var nx := -sin(ang) * 3.2
	var ny := cos(ang) * 3.2
	g.line(cx - nx, cy - ny, cx + nx, cy + ny, BLOCK, 1.4)


# ---------------------------------------------------------------- defense

## Where each defender of a package lines up: Vector3(x, y, kind)
## (kind 0 = DL, 1 = LB, 2 = CB, 3 = S, 4 = nickel/dime).
static func _alignment(pkg: DefPackage) -> Array:
	var spots := []
	for i in pkg.dl:
		spots.append(Vector3((i - (pkg.dl - 1) / 2.0) * (2.2 if pkg.dl >= 5 else 2.8), 1, 0))
	for i in pkg.lb:
		spots.append(Vector3((i - (pkg.lb - 1) / 2.0) * 5.0, 3 if pkg.id == "GOAL_LINE" else 5, 1))
	var db := pkg.db
	if db >= 1: spots.append(Vector3(-19.5, 6, 2))
	if db >= 2: spots.append(Vector3(19.5, 6, 2))
	if pkg.id == "GOAL_LINE":
		if db >= 3: spots.append(Vector3(0, 8, 3))
		return spots
	if db >= 3: spots.append(Vector3(-7, 13, 3))
	if db >= 4: spots.append(Vector3(7, 13, 3))
	if db >= 5: spots.append(Vector3(-11, 5, 4))
	if db >= 6: spots.append(Vector3(11, 5, 4))
	if db >= 7: spots.append(Vector3(0, 17, 3))
	return spots


static func _draw_reference_offense(g: Gfx, b: Box) -> void:
	for ox in OL_X:
		g.rect(b.px(ox) - 2, b.py(-0.6) - 2, 4, 4, REFERENCE)
	for r in REF_RECEIVERS:
		g.circle(b.px(r.x), b.py(r.y), 2.5, REFERENCE)
	var qb_y := maxf(-5, b.y_min + 0.8)   # keep the QB on the card
	g.circle(b.px(0), b.py(qb_y), 2.5, REFERENCE)


static func _defender(g: Gfx, b: Box, x: float, y: float) -> void:
	var cx := b.px(x)
	var cy := b.py(y)
	var r := 3.6
	g.line(cx - r, cy - r, cx + r, cy + r, DEFENSE, 1.8)
	g.line(cx - r, cy + r, cx + r, cy - r, DEFENSE, 1.8)


## Front only (the formation picker).
static func draw_def_front(g: Gfx, pkg: DefPackage, x: float, y: float, w: float, h: float) -> void:
	var b := Box.new(x, y, w, h, -3, 19)
	_background(g, b)
	_draw_reference_offense(g, b)
	for s in _alignment(pkg):
		_defender(g, b, s.x, s.y)


## A defensive call: the package's alignment, deep zones (blue), underneath zones (yellow)
## or man assignments (red lines), and who rushes (red arrows).
static func draw_def_play(g: Gfx, play: DefPlay, x: float, y: float, w: float, h: float) -> void:
	var b := Box.new(x, y, w, h, -6, 21)
	_background(g, b)
	_draw_reference_offense(g, b)
	var call := play.call
	var pkg := play.formation.pkg
	if pkg.id == "SPECIAL":
		_draw_special_unit(g, b, call)
		return
	var spots := _alignment(pkg)
	var rushers := mini(spots.size(), maxi(pkg.dl, call.rushers))
	var deep := mini(call.deep, 4)
	# Who rushes: all linemen, then linebackers from the middle out, then the nickel.
	var rush := []
	var cover := []
	for s in spots:
		if s.z == 0: rush.append(s)
	var extras := []
	for s in spots:
		if s.z == 1: extras.append(s)
	extras.sort_custom(func(a, c): return absf(a.x) < absf(c.x))
	for s in spots:
		if s.z == 4: extras.append(s)
	for s in extras:
		if rush.size() < rushers:
			rush.append(s)
	for s in spots:
		if not rush.has(s):
			cover.append(s)
	# Deep zones across the top.
	for i in deep:
		var zw := (X_MAX - X_MIN) / deep
		var zx := X_MIN + i * zw
		_zone(g, b, zx + 0.8, 20, zw - 1.6, 6.5, DEEP_ZONE, DEEP_EDGE)
	if call.man:
		# Each receiver gets the nearest non-rushing defender.
		var free := cover.duplicate()
		free.sort_custom(func(a, c): return a.y > c.y)
		for i in deep:
			if not free.is_empty():
				free.remove_at(0)   # deep safeties stay home
		var targets := [REF_RECEIVERS[0], REF_RECEIVERS[3], REF_RECEIVERS[1], REF_RECEIVERS[2], Vector2(2.5, -5)]
		for t in targets:
			var best = null
			var bd := INF
			for d in free:
				var dist := Vector2(d.x - t.x, d.y - t.y).length()
				if dist < bd:
					bd = dist
					best = d
			if best == null:
				break
			free.erase(best)
			g.line(b.px(best.x), b.py(best.y), b.px(t.x), b.py(t.y) - 3, MAN_LINE, 1.3)
	else:
		var under := maxi(0, cover.size() - deep)
		for i in under:
			var zw := (X_MAX - X_MIN - 4) / under
			var zx := X_MIN + 2 + i * zw
			_zone(g, b, zx + 0.6, 10.5, zw - 1.2, 5.5, UNDER_ZONE, UNDER_EDGE)
	# Rush arrows toward the quarterback.
	for r in rush:
		_polyline(g, b, [Vector2(r.x, r.y - 0.8), Vector2(r.x * 0.55, -2.5)], true, 1.5, DEFENSE)
	for s in spots:
		_defender(g, b, s.x, s.y)


static func _draw_special_unit(g: Gfx, b: Box, call: DefensiveCall) -> void:
	var rushers := 4 if call.id == "PUNT_RETURN" else 8
	for i in rushers:
		var fx := (i - (rushers - 1) / 2.0) * 2.6
		_polyline(g, b, [Vector2(fx, 1), Vector2(fx * 0.6, -3.5)], true, 1.5, DEFENSE)
		_defender(g, b, fx, 1.6)
	if call.id == "PUNT_RETURN":
		_defender(g, b, 0, 19)
		_defender(g, b, -18, 8)
		_defender(g, b, 18, 8)


static func _zone(g: Gfx, b: Box, x: float, top: float, w: float, h: float, fill: Color, edge: Color) -> void:
	var px := b.px(x)
	var py := b.py(top)
	var pw := b.px(x + w) - px
	var ph := b.py(top - h) - py
	g.oval(px, py, pw, ph, fill)
	g.oval_outline(px, py, pw, ph, edge, 1.0)
