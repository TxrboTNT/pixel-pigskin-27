class_name RosterScreen
extends Screen
## Roster and depth chart for one team (Session.roster_team_num).
##
## ROSTER mode: every player (or one position), sortable by any column.
## DEPTH CHART mode: each position group in depth order; pick a player up and move him,
## order the group best-first (by OVR) or by any column. Changes save immediately
## (user://depth/<team>.json) and are used in every game.
##
##   keyboard: W S / arrows = player, arrows = column, A D = position, E = sort,
##             SPACE = pick up / drop, Q = auto order, TAB = roster <-> depth chart, ESC = back,
##             R = player card
##   pad:      D-pad = player / column, LB RB = position, (Y) sort, (A) pick up / drop,
##             (X) auto order, VIEW = roster <-> depth chart, (B) / START = back, R3 = player card
## In a franchise, injured players show in the roster (marked OUT) but sit off the depth chart
## until they're healthy.
##   mouse:    click tabs / column headers / players, drag players in the depth chart, wheel scrolls

const ROW_H := 27.0
const TABLE_X := 40.0
const TABLE_TOP := 150.0
const HEADER_H := 30.0

const ROSTER_GROUPS := ["ALL", "QB", "RB", "FB", "WR", "TE", "OL", "DE", "DT", "LB", "CB", "FS", "SS", "K", "P"]
const GROUP_NAMES := {"ALL": "All Players", "QB": "Quarterbacks", "RB": "Running Backs", "FB": "Fullbacks",
		"WR": "Wide Receivers", "TE": "Tight Ends", "OL": "Offensive Line", "DE": "Edge Rushers",
		"DT": "Defensive Tackles", "LB": "Linebackers", "CB": "Cornerbacks", "FS": "Free Safeties",
		"SS": "Strong Safeties", "K": "Kickers", "P": "Punters", "KR": "Kick Returners", "PR": "Punt Returners"}
## Rating columns shown for each group (after NAME, POS, #, AGE, OVR).
const COLUMNS := {
	"ALL": ["SPD", "ACC", "AGI", "STR", "AWR", "STA", "INJ", "TGH"],
	"QB": ["THP", "SAC", "MAC", "DAC", "TOR", "TUP", "PAC", "BSK", "AWR", "SPD"],
	"RB": ["SPD", "ACC", "AGI", "CAR", "BCV", "BTK", "TRK", "JKM", "SPM", "CTH", "PBK"],
	"FB": ["SPD", "STR", "LBK", "RBK", "IBL", "PBK", "CAR", "TRK", "CTH"],
	"WR": ["SPD", "ACC", "AGI", "CTH", "CIT", "SPC", "SRR", "MRR", "DRR", "RLS", "RET"],
	"TE": ["SPD", "STR", "CTH", "CIT", "SRR", "MRR", "DRR", "RBK", "PBK", "BTK"],
	"OL": ["STR", "AWR", "PBK", "PBP", "PBF", "RBK", "RBP", "RBF", "IBL", "AGI"],
	"DE": ["SPD", "ACC", "STR", "PMV", "FMV", "BSH", "TAK", "PUR", "PRC", "HPW"],
	"DT": ["SPD", "ACC", "STR", "PMV", "FMV", "BSH", "TAK", "PUR", "PRC", "HPW"],
	"LB": ["SPD", "ACC", "TAK", "HPW", "PUR", "PRC", "BSH", "PMV", "MCV", "ZCV"],
	"CB": ["SPD", "ACC", "AGI", "MCV", "ZCV", "PRS", "CTH", "PRC", "TAK", "RET"],
	"FS": ["SPD", "ACC", "MCV", "ZCV", "PRS", "CTH", "PRC", "TAK", "HPW", "PUR"],
	"SS": ["SPD", "ACC", "MCV", "ZCV", "PRS", "CTH", "PRC", "TAK", "HPW", "PUR"],
	"K": ["KPW", "KAC", "AWR"],
	"P": ["KPW", "KAC", "AWR"],
	"KR": ["RET", "SPD", "ACC", "AGI", "BCV", "JKM", "CAR", "CTH"],
	"PR": ["RET", "SPD", "ACC", "AGI", "BCV", "JKM", "CAR", "CTH"],
}
const BASE_COLUMNS := ["NAME", "POS", "#", "AGE", "OVR"]
const NAME_W := 250.0
const POS_W := 66.0
const NUM_W := 48.0
const AGE_W := 54.0
const OVR_W := 70.0
const ATTR_W := 64.0
const SLOT_W := 76.0

const PANEL := Color8(28, 33, 44)
const ROW_ALT := Color8(24, 28, 38)
const SELECT := Color8(52, 66, 96)
const LINE := Color8(60, 66, 82)

var roster: Roster
var team: Team
var depth_mode := false
var _group_i := {false: 0, true: 0}
var _sort_col := "OVR"
var _sort_desc := true
var _col := 4            # focused column (index into _columns())
var _sel := 0
var _top := 0
var _holding := false
var _dragging := false
var _rows: Array = []
var _ratings := {}
var _toast := ""
var _toast_ms := 0.0
var _card: PlayerCard = null
var _card_hits: Array = []
# Clickable areas from the last render: [Rect2, kind, value].
var _hits: Array = []


func enter() -> void:
	team = Teams.get_team(Session.roster_team_num)
	roster = Roster.load_team(team.name)
	depth_mode = Session.roster_depth_mode
	_card = null
	_holding = false
	_dragging = false
	_sel = 0
	_top = 0
	_refresh()


func leave() -> void:
	_holding = false
	_dragging = false


func _groups() -> Array:
	return Roster.GROUPS if depth_mode else ROSTER_GROUPS


func _group() -> String:
	var gs := _groups()
	return gs[clampi(_group_i[depth_mode], 0, gs.size() - 1)]


func _columns() -> Array:
	return BASE_COLUMNS + COLUMNS[_group()]


static func _value(pl: Player, col: String):
	match col:
		"NAME": return pl.name
		"POS": return pl.mpos
		"#": return pl.number
		"AGE": return pl.age
	return pl.r(col)


## Rebuilds the visible rows (sorted copy in roster mode, the real depth list otherwise).
func _refresh() -> void:
	var g := _group()
	if depth_mode:
		_rows = roster.group(g)
	else:
		_rows = roster.all_players.duplicate() if g == "ALL" else roster.group(g).duplicate()
		for pl in roster.injured:
			if g == "ALL" or pl.position == g:
				_rows.append(pl)
		_sort_rows(_rows, _sort_col, _sort_desc)
	_sel = clampi(_sel, 0, maxi(0, _rows.size() - 1))
	_col = clampi(_col, 0, _columns().size() - 1)
	_ratings = roster.team_ratings()
	_scroll_to_sel()


static func _sort_rows(rows: Array, col: String, desc: bool) -> void:
	rows.sort_custom(func(a: Player, b: Player) -> bool:
		var va = _value(a, col)
		var vb = _value(b, col)
		if va == vb:
			return a.ovr > b.ovr if a.ovr != b.ovr else a.name < b.name
		return va > vb if desc else va < vb)


func _visible_rows() -> int:
	return maxi(3, int((Layout.height - 96 - (TABLE_TOP + HEADER_H)) / ROW_H))


func _scroll_to_sel() -> void:
	var n := _visible_rows()
	if _sel < _top:
		_top = _sel
	elif _sel >= _top + n:
		_top = _sel - n + 1
	_top = clampi(_top, 0, maxi(0, _rows.size() - n))


func _toast_msg(s: String) -> void:
	_toast = s
	_toast_ms = 2600.0


func tick(delta_ms: float) -> void:
	if _toast_ms > 0:
		_toast_ms -= delta_ms


# ---------------------------------------------------------------- actions

func _set_group(i: int) -> void:
	var gs := _groups()
	_group_i[depth_mode] = wrapi(i, 0, gs.size())
	_holding = false
	_sel = 0
	_top = 0
	_refresh()


func _toggle_mode() -> void:
	# Keep the same position (and player) when switching views.
	var g := _group()
	var pl: Player = _rows[_sel] if _sel < _rows.size() else null
	depth_mode = not depth_mode
	Session.roster_depth_mode = depth_mode
	_holding = false
	var gs := _groups()
	if g in gs:
		_group_i[depth_mode] = gs.find(g)
	elif depth_mode and pl != null:
		_group_i[depth_mode] = gs.find(pl.position)
	_refresh()
	if pl != null and _rows.has(pl):
		_sel = _rows.find(pl)
		_scroll_to_sel()


func _move_sel(d: int) -> void:
	if _rows.is_empty():
		return
	var to := clampi(_sel + d, 0, _rows.size() - 1)
	if _holding and depth_mode and to != _sel:
		roster.move(_group(), _sel, to)
		roster.save_depth()
		_ratings = roster.team_ratings()
	_sel = to
	_scroll_to_sel()


func _sort_by(col_i: int) -> void:
	var col: String = _columns()[col_i]
	_col = col_i
	if depth_mode:
		# Order the depth chart by this column (best first; names A-Z).
		_sort_rows(roster.group(_group()), col, col != "NAME" and col != "POS")
		roster.refresh_starters()
		roster.save_depth()
		_toast_msg("%s depth chart ordered by %s" % [_group(), Player.RATING_NAMES.get(col, col)])
		_sel = 0
		_refresh()
		return
	if col == _sort_col:
		_sort_desc = not _sort_desc
	else:
		_sort_col = col
		_sort_desc = col != "NAME" and col != "POS"
	_refresh()


func _auto_order() -> void:
	if not depth_mode:
		return
	roster.auto_order(_group())
	roster.refresh_starters()
	roster.save_depth()
	_holding = false
	_toast_msg("%s depth chart reset to best first" % _group())
	_refresh()


func _grab() -> void:
	if _rows.is_empty():
		return
	if not depth_mode:
		# From the roster: jump to this player in the depth chart.
		var pl: Player = _rows[_sel]
		if pl.inj_weeks > 0:
			_toast_msg("%s is injured: he's off the depth chart until he's healthy." % pl.name)
			return
		_toggle_mode()
		_group_i[true] = Roster.GROUPS.find(pl.position)
		_refresh()
		_sel = _rows.find(pl)
		_scroll_to_sel()
		return
	_holding = not _holding


func _back() -> void:
	if _holding:
		_holding = false
		return
	main.go(Session.roster_return)


func _open_card() -> void:
	if _rows.is_empty():
		return
	_holding = false
	var list := _rows.map(func(pl: Player): return [PlayerCard.dict_for(pl, team.name), team.abbr])
	_card = PlayerCard.open(list, _sel)


func on_command(cmd: Dictionary) -> void:
	if _card != null:
		if not _card.command(cmd):
			_card = null
		return
	if cmd.a == "CARD":
		_open_card()
		return
	var dir: String = cmd.get("dir", "")
	var pad: bool = cmd.src == "pad"
	# W / S (and the arrows / D-pad) move; on the keyboard E sorts and ESC goes back.
	var nv := Controls.nav(cmd)
	if nv == "up" or nv == "down":
		_move_sel(-1 if nv == "up" else 1)
		return
	if cmd.a == "PICK" and not pad:
		match cmd.i:
			0: _auto_order()
			2: _sort_by(_col)
		return
	match cmd.a:
		"QUIT":
			_back()
		"BOX":
			_toggle_mode()
		"CONTINUE":
			_grab()
		"SCROLL", "TAB":
			match dir:
				"up": _move_sel(-1)
				"down": _move_sel(1)
				"left": _col = wrapi(_col - 1, 0, _columns().size())
				"right": _col = wrapi(_col + 1, 0, _columns().size())
		"PREV", "NEXT":
			var d := -1 if cmd.a == "PREV" else 1
			if pad and not cmd.get("bumper", false):
				_col = wrapi(_col + d, 0, _columns().size())
			else:
				_set_group(_group_i[depth_mode] + d)
		"PICK":
			match cmd.i:
				0: _auto_order()
				1: _sort_by(_col)
				2: _back()


# ---------------------------------------------------------------- mouse

func _input(event: InputEvent) -> void:
	if not visible or main == null or main.fade_amount() > 0.0:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var pos := get_local_mouse_position()
		if _card != null:
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				for h in _card_hits:
					if (h[0] as Rect2).has_point(pos):
						_card.tab = h[2]
						return
				_card = null
			return
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var n := _visible_rows()
			_top = clampi(_top + (-3 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 3), 0, maxi(0, _rows.size() - n))
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if not mb.pressed:
			if _dragging:
				_dragging = false
				_holding = false
			return
		for h in _hits:
			if (h[0] as Rect2).has_point(pos):
				_click(h[1], h[2])
				return
	elif event is InputEventMouseMotion and _dragging:
		var row := _row_at(get_local_mouse_position().y)
		if row >= 0 and row != _sel:
			_move_sel(row - _sel)


func _row_at(y: float) -> int:
	var first := TABLE_TOP + HEADER_H
	if y < first:
		return maxi(0, _top - 1) if _top > 0 else 0
	var i := _top + int((y - first) / ROW_H)
	return clampi(i, 0, _rows.size() - 1)


func _click(kind: String, value) -> void:
	match kind:
		"mode":
			if value != depth_mode:
				_toggle_mode()
		"group":
			_set_group(value)
		"col":
			if depth_mode:
				_col = value
			else:
				_sort_by(value)
		"row":
			_sel = value
			if depth_mode:
				_holding = true
				_dragging = true
		"auto":
			_auto_order()
		"sortdepth":
			_sort_by(_col)
		"back":
			_back()


# ---------------------------------------------------------------- drawing

static func grade_color(v: int) -> Color:
	if v >= 90: return Color8(84, 222, 128)
	if v >= 80: return Color8(176, 226, 110)
	if v >= 70: return Color8(236, 236, 236)
	if v >= 60: return Color8(250, 190, 84)
	return Color8(240, 112, 96)


func render(g: Gfx) -> void:
	_hits.clear()
	var w := float(Layout.WIDTH)
	var h := float(Layout.height)
	g.rect(0, 0, w, h + 400, BG)
	_draw_header(g, w)
	_draw_chips(g, w)
	_draw_table(g, w, h)
	if _card == null:
		_draw_footer(g, w, h)
	else:
		_card_hits = _card.draw(g, w, h)
		KeyHint.draw_centered(g, Fonts.runpass, _card.hint(), w / 2.0, h - 42, Color8(200, 204, 214))


func _draw_header(g: Gfx, w: float) -> void:
	var t := team.primary
	g.rect(0, 0, w, 86, Color(0.08 + t.r * 0.3, 0.09 + t.g * 0.3, 0.12 + t.b * 0.3))
	g.rect(0, 84, w, 3, Gfx.lift_dark(team.primary))
	var logo := team.logo()
	if logo != null:
		var s := minf(64.0 / logo.get_width(), 64.0 / logo.get_height())
		g.image(logo, TABLE_X + (64 - logo.get_width() * s) / 2.0, 11 + (64 - logo.get_height() * s) / 2.0,
				logo.get_width() * s, logo.get_height() * s)
	g.text(Fonts.title, Teams.full_name(team), TABLE_X + 80, 12, Color.WHITE)
	var x := TABLE_X + 82
	for pair in [["OVR", _ratings.ovr], ["OFF", _ratings.off], ["DEF", _ratings.def], ["ST", _ratings.st]]:
		g.text(Fonts.runpass, pair[0], x, 62, MUTED)
		x += Fonts.runpass.width(pair[0]) + 6
		g.text(Fonts.playname, str(pair[1]), x, 59, grade_color(pair[1]))
		x += Fonts.playname.width(str(pair[1])) + 22
	# Mode tabs and Back on the right.
	var tx := w - TABLE_X
	tx = _button(g, "BACK", tx, 26, false, "back", null) - 26
	tx = _button(g, "DEPTH CHART", tx, 26, depth_mode, "mode", true) - 8
	_button(g, "ROSTER", tx, 26, not depth_mode, "mode", false)


## Draws a pill button ending at right edge `rx`; returns its left edge.
func _button(g: Gfx, label: String, rx: float, y: float, active: bool, kind: String, value) -> float:
	var f := Fonts.runpass
	var bw := f.width(label) + 30
	var x := rx - bw
	g.rrect(x, y, bw, 34, 17, ACCENT if active else Color8(44, 50, 64))
	g.text_centered(f, label, x + bw / 2.0, y + 10, Color8(20, 20, 24) if active else Color.WHITE)
	_hits.append([Rect2(x, y, bw, 34), kind, value])
	return x


func _draw_chips(g: Gfx, w: float) -> void:
	var gs := _groups()
	var f := Fonts.runpass
	var y := 100.0
	var x := TABLE_X
	for i in gs.size():
		var label: String = gs[i]
		var cw := maxf(44.0, f.width(label) + 22)
		var active: bool = i == _group_i[depth_mode]
		g.rrect(x, y, cw, 30, 7, ACCENT if active else PANEL)
		g.text_centered(f, label, x + cw / 2.0, y + 8, Color8(20, 20, 24) if active else Color8(210, 214, 224))
		_hits.append([Rect2(x, y, cw, 30), "group", i])
		x += cw + 6
	# Group name + count on the right of the chips.
	var title: String = GROUP_NAMES.get(_group(), _group())
	var info := "%s  -  %d players" % [title, _rows.size()]
	if depth_mode:
		var bx := w - TABLE_X
		bx = _button(g, "BEST FIRST", bx, y - 2, false, "auto", null) - 8
		_button(g, "ORDER BY " + str(_columns()[_col]), bx, y - 2, false, "sortdepth", null)
	else:
		g.text_right(Fonts.pbp, info, w - TABLE_X, y + 6, MUTED)


func _col_layout() -> Array:
	# [column, x, width] for every column.
	var out := []
	var x := TABLE_X + (SLOT_W if depth_mode else 46.0)
	for c in _columns():
		var cw := ATTR_W
		match c:
			"NAME": cw = NAME_W
			"POS": cw = POS_W
			"#": cw = NUM_W
			"AGE": cw = AGE_W
			"OVR": cw = OVR_W
		out.append([c, x, cw])
		x += cw
	return out


func _draw_table(g: Gfx, w: float, h: float) -> void:
	var cols := _col_layout()
	var right: float = cols[-1][1] + cols[-1][2]
	var table_w := right - TABLE_X + 12
	var y := TABLE_TOP
	var n := _visible_rows()
	g.rrect(TABLE_X - 8, y - 4, table_w, HEADER_H + n * ROW_H + 10, 8, PANEL)
	# Header.
	var hf := Fonts.stat_header
	g.text(hf, "SLOT" if depth_mode else "#", TABLE_X + 4, y + 8, MUTED)
	for i in cols.size():
		var c: String = cols[i][0]
		var cx: float = cols[i][1]
		var cw: float = cols[i][2]
		var focused := i == _col
		if focused:
			g.rrect(cx - 4, y + 1, cw - 4, HEADER_H - 4, 5, Color8(60, 70, 96))
		var sorted := not depth_mode and c == _sort_col
		var label := c
		var col_color := ACCENT if (sorted or focused) else MUTED
		if c in ["NAME", "POS"]:
			g.text(hf, label, cx + 2, y + 8, col_color)
		else:
			g.text_centered(hf, label, cx + cw / 2.0 - 4, y + 8, col_color)
		if sorted:
			var ax := cx + cw - 14 if c in ["NAME", "POS"] else cx + cw / 2.0 + hf.width(label) / 2.0
			if _sort_desc:
				g.poly([ax, y + 11, ax + 8, y + 11, ax + 4, y + 17], ACCENT)
			else:
				g.poly([ax, y + 17, ax + 8, y + 17, ax + 4, y + 11], ACCENT)
		_hits.append([Rect2(cx - 4, y, cw, HEADER_H), "col", i])
	g.rect(TABLE_X - 8, y + HEADER_H - 1, table_w, 1, LINE)
	# Rows.
	var starters: int = Roster.STARTERS.get(_group(), 0) if depth_mode else 0
	var ry := y + HEADER_H
	var nf := Fonts.pbp
	for vi in n:
		var i := _top + vi
		if i >= _rows.size():
			break
		var pl: Player = _rows[i]
		var selected := i == _sel
		if selected:
			g.rrect(TABLE_X - 6, ry + 1, table_w - 4, ROW_H - 2, 5, SELECT if not _holding else Color8(96, 78, 30))
			if _holding:
				g.rrect(TABLE_X - 6, ry + 1, 4, ROW_H - 2, 2, ACCENT)
		elif vi % 2 == 1:
			g.rect(TABLE_X - 6, ry, table_w - 4, ROW_H, ROW_ALT)
		if depth_mode and i == starters and starters > 0:
			g.rect(TABLE_X - 6, ry, table_w - 4, 2, Color8(90, 98, 120))
		var ty := ry + 5
		# Slot / rank.
		if depth_mode:
			var starter := i < starters
			g.text(Fonts.runpass, Roster.slot_label(_group(), i), TABLE_X + 4, ty + 1, ACCENT if starter else MUTED)
		else:
			g.text(Fonts.runpass, str(i + 1), TABLE_X + 4, ty + 1, MUTED)
		for c in cols:
			var col: String = c[0]
			var cx: float = c[1]
			var cw: float = c[2]
			match col:
				"NAME":
					if pl.inj_weeks > 0:
						var tag := "OUT" if pl.inj_weeks < Injuries.SEASON else "IR"
						var tw := Fonts.stat_header.width(tag) + 10
						g.text(nf, _fit(nf, pl.name, cw - 16 - tw), cx + 2, ty - 1, Color8(200, 204, 214))
						g.rrect(cx + cw - 10 - tw, ty, tw, 16, 4, Color8(200, 60, 50))
						g.text(Fonts.stat_header, tag, cx + cw - 5 - tw, ty + 2, Color.WHITE)
					else:
						g.text(nf, _fit(nf, pl.name, cw - 10), cx + 2, ty - 1, Color.WHITE)
				"POS":
					g.text(Fonts.runpass, pl.mpos, cx + 2, ty + 1, Color8(150, 190, 255))
				"#", "AGE":
					g.text_centered(nf, str(_value(pl, col)), cx + cw / 2.0 - 4, ty - 1, Color8(200, 204, 214))
				"OVR":
					var bw := 40.0
					g.rrect(cx + (cw - 4 - bw) / 2.0, ry + 3, bw, ROW_H - 6, 5, grade_color(pl.ovr))
					g.text_centered(Fonts.playname, str(pl.ovr), cx + cw / 2.0 - 2, ty - 2, Color8(18, 20, 26))
				_:
					var v: int = pl.r(col)
					g.text_centered(nf, str(v), cx + cw / 2.0 - 4, ty - 1, grade_color(v))
		_hits.append([Rect2(TABLE_X - 6, ry, table_w - 4, ROW_H), "row", i])
		ry += ROW_H
	# Scroll bar.
	if _rows.size() > n:
		var track_h := n * ROW_H
		var bar_h := maxf(30.0, track_h * n / _rows.size())
		var bar_y := y + HEADER_H + (track_h - bar_h) * _top / maxf(1.0, _rows.size() - n)
		g.rrect(TABLE_X + table_w - 14, bar_y, 5, bar_h, 2, Color8(90, 96, 114))


static func _fit(f: UiFont, s: String, max_w: float) -> String:
	if f.width(s) <= max_w:
		return s
	while s.length() > 1 and f.width(s + "...") > max_w:
		s = s.substr(0, s.length() - 1)
	return s + "..."


func _draw_footer(g: Gfx, w: float, h: float) -> void:
	var y := h - 84
	# Selected player line.
	if _sel < _rows.size():
		var pl: Player = _rows[_sel]
		var parts := [pl.mpos]
		if pl.archetype != "":
			parts.append(pl.archetype)
		parts.append(pl.height_str() + "  " + str(pl.weight) + " lbs")
		parts.append("age %d" % pl.age)
		parts.append("rookie" if pl.years_pro == 0 else "%d yrs pro" % pl.years_pro)
		if pl.inj_weeks > 0:
			parts.append("INJURED: %s, %s" % [pl.injury.to_lower(), "out for the season" if pl.inj_weeks >= Injuries.SEASON else "out %d more week%s" % [pl.inj_weeks, "" if pl.inj_weeks == 1 else "s"]])
		g.text(Fonts.playname, "#%d  %s" % [pl.number, pl.name], TABLE_X, y, Color.WHITE)
		g.text(Fonts.pbp, "   " + "   |   ".join(parts), TABLE_X + Fonts.playname.width("#%d  %s" % [pl.number, pl.name]), y + 1, MUTED)
		var col: String = _columns()[_col]
		if Player.RATING_NAMES.has(col):
			g.text_right(Fonts.pbp, "%s: %d" % [Player.RATING_NAMES[col], pl.r(col)], w - TABLE_X, y + 1, ACCENT)
	if _toast_ms > 0:
		g.text_right(Fonts.playname, _toast, w - TABLE_X, y - 30, GOOD)
	# Key hints.
	var pad := Controls.any_pad()
	var hint := ""
	if pad:
		hint = "[DPAD-UD] player   [DPAD-LR] column   [LB] [RB] position   "
		if depth_mode:
			hint += "[(A)] %s   [(X)] best first   [(Y)] order by column   " % ("drop" if _holding else "pick up")
		else:
			hint += "[(Y)] sort   [(A)] go to depth chart   "
		hint += "[R3] player card   [VIEW] %s   [(B)] back" % ("roster" if depth_mode else "depth chart")
	else:
		hint = "[↑] [↓] player   [←] [→] column   [A] [D] position   "
		if depth_mode:
			hint += "[W] [S] move   [SPACE] %s   [Q] best first   [E] order by column   " % ("drop" if _holding else "pick up")
		else:
			hint += "[W] [S] move   [E] sort   [SPACE] go to depth chart   "
		hint += "[R] player card   [TAB] %s   [ESC] back" % ("roster" if depth_mode else "depth chart")
	KeyHint.draw_centered(g, Fonts.runpass, hint, w / 2.0, h - 42, Color8(200, 204, 214))
	var mouse := "Mouse: drag players to change the depth chart." if depth_mode else "Mouse: click a column to sort, click a player to select."
	g.text_centered(Fonts.small, mouse + "  Changes are saved and used in every game.", w / 2.0, h - 18, MUTED)
