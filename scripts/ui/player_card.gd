class_name PlayerCard
extends RefCounted
## The player card: a full-screen overlay on any player list (franchise lists, trades, league
## stats, the roster / depth chart screen). Tabs: OVERVIEW, RATINGS, STATS, INJURIES, HISTORY
## (franchise only for the last three).
##
##   tab: A / D, arrows left / right, LB / RB, D-pad left / right
##   player: W / S, arrows up / down, D-pad up / down (the next one in the list behind it)
##   close: R, ESC / (B), R3

const TABS := ["OVERVIEW", "RATINGS", "STATS", "INJURIES", "HISTORY"]
const BG := Color8(12, 19, 38)
const LINE := Color(1, 1, 1, 0.12)
const GOLD := Color8(250, 189, 22)
const BLUE := Color8(150, 190, 255)
const RED := Color8(240, 96, 84)
const GREEN := Color8(84, 222, 128)
const TEXT := Color8(220, 226, 238)
## Rating groups on the RATINGS tab, and which are featured for each position.
const RATING_GROUPS := [
	["PHYSICAL", ["SPD", "ACC", "AGI", "COD", "STR", "JMP", "STA", "AWR", "INJ", "TGH"]],
	["PASSING", ["THP", "SAC", "MAC", "DAC", "TOR", "TUP", "PAC", "BSK"]],
	["BALL CARRIER", ["CAR", "BCV", "BTK", "TRK", "JKM", "SPM", "SFA"]],
	["RECEIVING", ["CTH", "CIT", "SPC", "SRR", "MRR", "DRR", "RLS"]],
	["BLOCKING", ["RBK", "RBP", "RBF", "PBK", "PBP", "PBF", "IBL", "LBK"]],
	["DEFENSE", ["TAK", "HPW", "PUR", "PRC", "BSH", "PMV", "FMV", "MCV", "ZCV", "PRS"]],
	["KICKING", ["KPW", "KAC", "RET"]],
]

## [[player dict, team abbr], ...]: the list behind the card (up / down walks it).
var list: Array = []
var idx := 0
var tab := 0
var f: Franchise


## Opens a card. `entries`: player dicts or [dict, team abbr] pairs; `at`: the one to show.
static func open(entries: Array, at: int, start_tab: int = 0) -> PlayerCard:
	var c := PlayerCard.new()
	c.f = Franchise.current if Franchise.in_use else null
	for e in entries:
		if e is Array:
			c.list.append([e[0], str(e[1])])
		else:
			c.list.append([e, ""])
	c.idx = clampi(at, 0, maxi(0, c.list.size() - 1))
	c.tab = clampi(start_tab, 0, c.tabs().size() - 1)
	return c


## The franchise player dict behind a game Player (or a stand-in built from his ratings).
static func dict_for(pl: Player, team_name: String) -> Dictionary:
	if Franchise.in_use and Franchise.current != null:
		var f := Franchise.current
		var ti := f.team_index(team_name)
		if ti > 0:
			for d in f.players_of(ti):
				if d.n == pl.name and int(d.no) == pl.number and d.m == pl.mpos:
					return d
	return Franchise.player_to_dict(pl)


func tabs() -> Array:
	return TABS if f != null else TABS.slice(0, 2)


func player() -> Dictionary:
	return list[idx][0] if idx < list.size() else {}


func _team_abbr() -> String:
	var t: String = list[idx][1] if idx < list.size() else ""
	if t == "" and f != null:
		var ti := f.team_of(player())
		t = Teams.get_team(ti).abbr if ti > 0 else ("PROSPECT" if f.draft_class.has(player()) else "FA")
	return t


## Handles a command; returns false when the card closes.
func command(cmd: Dictionary) -> bool:
	var pad: bool = cmd.get("src", "") == "pad"
	if cmd.a == "QUIT" or cmd.a == "CARD" or (pad and cmd.a == "PICK" and int(cmd.get("i", 0)) == 2):
		return false
	var nv := Controls.nav(cmd)
	var n := tabs().size()
	if nv == "up" or nv == "down":
		if not list.is_empty():
			idx = wrapi(idx + (-1 if nv == "up" else 1), 0, list.size())
	elif nv == "left" or cmd.a == "PREV":
		tab = wrapi(tab - 1, 0, n)
	elif nv == "right" or cmd.a == "NEXT":
		tab = wrapi(tab + 1, 0, n)
	return true


func hint() -> String:
	var pad := Controls.any_pad()
	var s := ("[LB] [RB]" if pad else "[A] [D]") + " Tab   " + Controls.move_cap() + " Prev / next player   "
	return s + Controls.card_cap() + " Close"


# ================================================================ drawing

func draw(g: Gfx, w: float, h: float) -> Array:
	var hits := []
	g.rect(0, 0, w, h, Color(0, 0, 0, 0.6))
	var d := player()
	if d.is_empty():
		return hits
	var cw := minf(1240.0, w - 60)
	var x := (w - cw) / 2.0
	var y := 56.0
	var ch := h - y - 76
	g.rrect(x, y, cw, ch, 12, BG)
	# Header in the team's colors.
	var abbr := _team_abbr()
	var team: Team = null
	if f != null and f.team_of(d) > 0:
		team = Teams.get_team(f.team_of(d))
	elif abbr != "" and abbr != "FA" and abbr != "PROSPECT":
		team = Teams.by_abbr(abbr)
	var tc := team.primary if team != null else Color8(60, 70, 96)
	g.rrect4(x, y, cw, 118, 12, 12, 0, 0, Color(0.06 + tc.r * 0.35, 0.07 + tc.g * 0.35, 0.12 + tc.b * 0.35))
	g.rect(x, y + 116, cw, 3, Gfx.lift_dark(tc) if team != null else MenuStyle.ORANGE)
	var lx := x + 24
	if team != null and team.logo() != null:
		var lg := team.logo()
		var sc := 80.0 / maxf(lg.get_width(), lg.get_height())
		g.image(lg, lx + (80 - lg.get_width() * sc) / 2.0, y + 18 + (80 - lg.get_height() * sc) / 2.0, lg.get_width() * sc, lg.get_height() * sc)
		lx += 100
	g.text(Fonts.bar_small, "#%d" % int(d.get("no", 0)), lx, y + 16, Color(1, 1, 1, 0.75))
	g.text(Fonts.bar, str(d.n).to_upper(), lx + Fonts.bar_small.width("#%d" % int(d.get("no", 0))) + 12, y + 8, Color.WHITE)
	var bio := [str(d.m)]
	if str(d.get("ar", "")) != "":
		bio.append(str(d.ar))
	if int(d.get("ht", 0)) > 0:
		bio.append("%d'%d\"  %d lbs" % [int(d.ht) / 12, int(d.ht) % 12, int(d.get("wt", 0))])
	bio.append("Age %d" % int(d.age))
	bio.append("Rookie" if int(d.get("yp", 0)) == 0 else "%d yrs pro" % int(d.yp))
	bio.append(Teams.full_name(team).capitalize() if team != null else ("Draft prospect" if abbr == "PROSPECT" else "Free agent"))
	g.text(Fonts.list, "   |   ".join(bio), lx + 2, y + 62, TEXT)
	# Status pill.
	var hurt := Injuries.is_out(d)
	var st := ("INJURED: " + str(d.inj.t).to_upper() + "  -  " + Injuries.status(d).to_upper()) if hurt else "HEALTHY"
	var sw := Fonts.stat_header.width(st) + 24
	g.rrect(lx + 2, y + 88, sw, 22, 11, RED if hurt else Color8(40, 120, 72))
	g.text(Fonts.stat_header, st, lx + 14, y + 93, Color.WHITE)
	# OVR badge and development.
	var ovr := int(d.ovr)
	var bx := x + cw - 120
	g.rrect(bx, y + 18, 96, 82, 10, RosterScreen.grade_color(ovr))
	g.text_centered(Fonts.bar, str(ovr), bx + 48, y + 22, Color8(16, 18, 24))
	g.text_centered(Fonts.stat_header, "OVERALL", bx + 48, y + 80, Color8(16, 18, 24))
	var dev: String = Franchise.DEV_NAMES.get(d.get("dev", "N"), "Normal")
	g.text_right(Fonts.list_bold, dev.to_upper() + " DEV", bx - 16, y + 24, GOLD if d.get("dev", "N") != "N" else MenuStyle.MUTED)
	if f != null and list.size() > 1:
		g.text_right(Fonts.small, "Player %d of %d" % [idx + 1, list.size()], bx - 16, y + 52, MenuStyle.MUTED)
	# Tabs.
	var ty := y + 132
	var tx := x + 24
	var ts := tabs()
	for i in ts.size():
		var label: String = ts[i]
		var tw := Fonts.list_bold.width(label) + 34
		g.rrect(tx, ty, tw, 32, 6, MenuStyle.SEL if i == tab else Color(1, 1, 1, 0.07))
		g.text_centered(Fonts.list_bold, label, tx + tw / 2.0, ty + 6, Color.WHITE if i == tab else MenuStyle.MUTED)
		hits.append([Rect2(tx, ty, tw, 32), "ctab", i])
		tx += tw + 8
	var cy := ty + 52
	var area := Rect2(x + 24, cy, cw - 48, y + ch - cy - 20)
	match ts[tab]:
		"OVERVIEW": _overview(g, d, area)
		"RATINGS": _ratings(g, d, area)
		"STATS": _stats(g, d, area)
		"INJURIES": _injuries(g, d, area)
		"HISTORY": _history(g, d, area)
	return hits


func _kv(g: Gfx, x: float, y: float, k: String, v: String, vc: Color = TEXT) -> void:
	g.text(Fonts.stat_header, k, x, y + 3, MenuStyle.MUTED)
	g.text(Fonts.list, v, x + 150, y, vc)


func _section(g: Gfx, x: float, y: float, w: float, title: String) -> void:
	g.text(Fonts.list_bold, title, x, y, GOLD)
	g.rect(x, y + 24, w, 1, LINE)


func _overview(g: Gfx, d: Dictionary, a: Rect2) -> void:
	var colw := (a.size.x - 40) / 2.0
	var x := a.position.x
	var y := a.position.y
	_section(g, x, y, colw, "PLAYER INFO")
	var ry := y + 36
	var rows := []
	rows.append(["POSITION", str(d.m) if d.m == d.p else "%s (%s)" % [d.m, d.p]])
	if str(d.get("ar", "")) != "":
		rows.append(["ARCHETYPE", str(d.ar)])
	rows.append(["AGE", str(int(d.age))])
	rows.append(["EXPERIENCE", "Rookie" if int(d.get("yp", 0)) == 0 else "%d season%s" % [int(d.yp), "" if int(d.yp) == 1 else "s"]])
	rows.append(["DEVELOPMENT", Franchise.DEV_NAMES.get(d.get("dev", "N"), "Normal")])
	if f != null:
		var abbr := _team_abbr()
		if abbr == "PROSPECT":
			rows.append(["CONTRACT", "Draft prospect"])
		elif int(d.get("yrs", 0)) <= 0:
			rows.append(["CONTRACT", "Free agent" if abbr == "FA" else "Expiring"])
		else:
			rows.append(["CONTRACT", "$%.1fM per year, %d yr%s left" % [float(d.sal), int(d.yrs), "" if int(d.yrs) == 1 else "s"]])
		rows.append(["MARKET VALUE", "$%.1fM per year" % Franchise.market_salary(d)])
		rows.append(["HALL OF FAME", LeagueStats.hof_label(float(d.get("hof", 0.0)))])
	for r in rows:
		_kv(g, x, ry, r[0], r[1])
		ry += 28
	var hurt := Injuries.is_out(d)
	_kv(g, x, ry, "STATUS", (str(d.inj.t) + ": " + Injuries.status(d).to_lower()) if hurt else "Healthy", RED if hurt else GREEN)
	ry += 28
	if f != null:
		var ih: Array = d.get("ih", [])
		_kv(g, x, ry, "INJURIES", "None with this franchise" if ih.is_empty() else "%d (%d games missed)" % [ih.size(), _games_missed(d)])
	# Right column: key ratings, this season, career, honors.
	var rx := x + colw + 40
	_section(g, rx, y, colw, "KEY RATINGS")
	var keys: Array = RosterScreen.COLUMNS.get(d.p, RosterScreen.COLUMNS.ALL).slice(0, 8)
	for i in keys.size():
		var k: String = keys[i]
		var kx := rx + (i % 2) * (colw / 2.0)
		var ky := y + 36 + (i / 2) * 30
		_bar(g, kx, ky, colw / 2.0 - 20, k, int(d.a.get(k, 50)))
	var sy := y + 36 + ((keys.size() + 1) / 2) * 30 + 14
	if f == null:
		return
	_section(g, rx, sy, colw, "STATS")
	sy += 36
	var season: Dictionary = d.get("s", {}) if f.phase in ["REGULAR", "PLAYOFFS"] else {}
	var tot := Franchise.career_totals(d)
	LeagueStats.add(tot, season)
	_kv(g, rx, sy, "%d SEASON" % f.year if f.phase in ["REGULAR", "PLAYOFFS"] else "LAST SEASON",
			_line(d, season if f.phase in ["REGULAR", "PLAYOFFS"] else _last_season(d)))
	sy += 28
	_kv(g, rx, sy, "CAREER", _line(d, tot))
	sy += 28
	var hl := FranchiseScreen.honors_lines(d.get("aw", []))
	_kv(g, rx, sy, "HONORS", "None yet" if hl.is_empty() else str(hl[0]))
	for i in range(1, mini(hl.size(), 4)):
		sy += 24
		g.text(Fonts.list, str(hl[i]), rx + 150, sy, TEXT)


func _last_season(d: Dictionary) -> Dictionary:
	var car: Array = d.get("car", [])
	return car[-1].s if not car.is_empty() and int(car[-1].y) == f.year else {}


func _line(d: Dictionary, s: Dictionary) -> String:
	if int(s.get("gp", 0)) == 0:
		return "Didn't play"
	var l := LeagueStats.line(d, s)
	if d.p in ["OL", "P"]:
		l = "%d games" % int(s.gp)
	return "%s  (%d GP)" % [l, int(s.gp)] if not d.p in ["OL", "P"] else l


func _bar(g: Gfx, x: float, y: float, w: float, k: String, v: int) -> void:
	g.text(Fonts.stat_header, k, x, y + 3, MenuStyle.MUTED)
	g.text_right(Fonts.list_bold, str(v), x + 70, y, RosterScreen.grade_color(v))
	var bw := w - 84
	g.rrect(x + 80, y + 7, bw, 8, 4, Color(1, 1, 1, 0.08))
	g.rrect(x + 80, y + 7, bw * clampf(v / 99.0, 0.03, 1.0), 8, 4, RosterScreen.grade_color(v))


func _ratings(g: Gfx, d: Dictionary, a: Rect2) -> void:
	# Four columns; the position's own groups first.
	var order := RATING_GROUPS.duplicate()
	var feat: Array = RosterScreen.COLUMNS.get(d.p, [])
	order.sort_custom(func(p, q):
		var sp: int = p[1].filter(func(k): return k in feat).size()
		var sq: int = q[1].filter(func(k): return k in feat).size()
		return sp > sq)
	var colw := (a.size.x - 60) / 4.0
	var cols := [[], [], [], []]
	var heights := [0, 0, 0, 0]
	for grp in order:
		var best := 0
		for i in 4:
			if heights[i] < heights[best]:
				best = i
		cols[best].append(grp)
		heights[best] += grp[1].size() + 2
	var row_h := minf(24.0, (a.size.y - 20) / float(heights.max()))
	for ci in 4:
		var x := a.position.x + ci * (colw + 20)
		var y := a.position.y
		for grp in cols[ci]:
			g.text(Fonts.list_bold, grp[0], x, y, GOLD)
			y += row_h * 1.3
			for k in grp[1]:
				_bar(g, x, y, colw, k, int(d.a.get(k, 50)))
				y += row_h
			y += row_h * 0.7
	g.text(Fonts.small, "SPD speed, ACC acceleration, AGI agility, COD change of direction, AWR awareness, INJ injury resistance, TGH toughness.",
			a.position.x, a.end.y - 4, MenuStyle.MUTED)


func _stats(g: Gfx, d: Dictionary, a: Rect2) -> void:
	var cols := FranchiseScreen._career_cols(d.p)
	var x := a.position.x
	var y := a.position.y
	var heads := ["SEASON", "TEAM", "AGE", "OVR"]
	var hx := [0.0, 90.0, 170.0, 230.0]
	for i in heads.size():
		g.text(Fonts.stat_header, heads[i], x + hx[i], y, MenuStyle.MUTED)
	var c0 := x + 380.0
	var cstep := minf(100.0, (a.size.x - 400) / maxf(1.0, cols.size()))
	for i in cols.size():
		g.text_right(Fonts.stat_header, cols[i][0], c0 + i * cstep, y, MenuStyle.MUTED)
	g.rect(x, y + 20, a.size.x, 1, LINE)
	var lines := []
	for c in d.get("car", []):
		lines.append([str(int(c.y)), str(c.t), str(int(c.get("a", 0))) if c.has("a") else "-", str(int(c.get("o", 0))) if c.has("o") else "-", c.s, c.get("ps", {})])
	if f.phase in ["REGULAR", "PLAYOFFS"] and not d.get("s", {}).is_empty():
		lines.append([str(f.year) + "*", _team_abbr(), str(int(d.age)), str(int(d.ovr)), d.s, d.get("ps", {})])
	var ry := y + 30
	var max_lines := int((a.size.y - 130) / 26)
	if lines.size() > max_lines:
		g.text(Fonts.small, "(%d earlier seasons not shown; they count in the totals)" % (lines.size() - max_lines), x, ry, MenuStyle.MUTED)
		ry += 22
	for l in lines.slice(maxi(0, lines.size() - max_lines)):
		for i in 4:
			g.text(Fonts.list, l[i], x + hx[i], ry, Color.WHITE)
		for i in cols.size():
			g.text_right(Fonts.list, FranchiseScreen._stat_value(l[4], cols[i][1]), c0 + i * cstep, ry, Color.WHITE)
		ry += 26
	if lines.is_empty():
		g.text(Fonts.list, "No games played yet with this franchise.", x, ry, MenuStyle.MUTED)
		ry += 26
	var tot := Franchise.career_totals(d)
	var po := Franchise.career_totals(d, true)
	if f.phase in ["REGULAR", "PLAYOFFS"]:
		LeagueStats.add(tot, d.get("s", {}))
		LeagueStats.add(po, d.get("ps", {}))
	g.rect(x, ry, a.size.x, 1, LINE)
	ry += 8
	g.text(Fonts.list_bold, "CAREER", x, ry, GOLD)
	for i in cols.size():
		g.text_right(Fonts.list_bold, FranchiseScreen._stat_value(tot, cols[i][1]), c0 + i * cstep, ry, GOLD)
	if not po.is_empty():
		ry += 26
		g.text(Fonts.list_bold, "PLAYOFFS", x, ry, BLUE)
		for i in cols.size():
			g.text_right(Fonts.list, FranchiseScreen._stat_value(po, cols[i][1]), c0 + i * cstep, ry, BLUE)
	g.text(Fonts.small, "* this season so far.  Stats count from 2026, when this franchise began.", x, a.end.y - 4, MenuStyle.MUTED)


func _games_missed(d: Dictionary) -> int:
	var n := 0
	for e in d.get("ih", []):
		n += int(e.get("miss", 0))
	return n


func _injuries(g: Gfx, d: Dictionary, a: Rect2) -> void:
	var x := a.position.x
	var y := a.position.y
	var hurt := Injuries.is_out(d)
	# Current status and durability.
	g.rrect(x, y, a.size.x, 64, 8, Color(1, 1, 1, 0.05))
	g.text(Fonts.stat_header, "CURRENT STATUS", x + 16, y + 10, MenuStyle.MUTED)
	g.text(Fonts.list_bold, (str(d.inj.t) + "  -  " + Injuries.status(d)) if hurt else "Healthy, ready to play", x + 16, y + 30, RED if hurt else GREEN)
	var inj := int(d.a.get("INJ", 80))
	var tgh := int(d.a.get("TGH", 80))
	var label := "Durable" if inj >= 88 else ("Average durability" if inj >= 75 else "Injury prone")
	g.text_right(Fonts.list, "INJ %d   TGH %d   -   %s" % [inj, tgh, label], x + a.size.x - 16, y + 22, TEXT)
	var ih: Array = d.get("ih", [])
	var ty := y + 88
	_section(g, x, ty, a.size.x, "INJURY HISTORY  -  %d injur%s, %d games missed" % [ih.size(), "y" if ih.size() == 1 else "ies", _games_missed(d)])
	ty += 36
	var hx := [0.0, 90.0, 290.0, 370.0, 640.0, 820.0, 930.0]
	var heads := ["SEASON", "WHEN", "TEAM", "INJURY", "EXPECTED", "MISSED", "NOTE"]
	for i in heads.size():
		g.text(Fonts.stat_header, heads[i], x + hx[i], ty, MenuStyle.MUTED)
	ty += 26
	if ih.is_empty():
		g.text(Fonts.list, "No injuries since the franchise began.", x, ty, MenuStyle.MUTED)
		return
	var max_lines := int((a.end.y - ty - 10) / 26)
	var shown := ih.slice(maxi(0, ih.size() - max_lines))
	shown.reverse()
	for e in shown:
		var out := int(e.get("out", 0))
		var cur: bool = hurt and is_same(e, ih[-1])
		g.text(Fonts.list, str(int(e.y)), x + hx[0], ty, Color.WHITE)
		g.text(Fonts.list, str(e.w), x + hx[1], ty, Color.WHITE)
		g.text(Fonts.list, str(e.tm), x + hx[2], ty, BLUE)
		g.text(Fonts.list_bold, str(e.t), x + hx[3], ty, RED if (out < 0 or out >= 6) else Color.WHITE)
		g.text(Fonts.list, "Season-ending" if out < 0 else "%d week%s" % [out, "" if out == 1 else "s"], x + hx[4], ty, TEXT)
		g.text(Fonts.list, ("%d so far" % int(e.get("miss", 0))) if cur else str(int(e.get("miss", 0))), x + hx[5], ty, TEXT)
		g.text(Fonts.list, str(e.get("note", "Current" if cur else "")), x + hx[6], ty, GOLD if e.has("note") else RED)
		ty += 26


func _history(g: Gfx, d: Dictionary, a: Rect2) -> void:
	var x := a.position.x
	var y := a.position.y
	var lw := a.size.x * 0.55
	# Career path: moves, awards and major injuries, newest first.
	_section(g, x, y, lw, "CAREER TIMELINE")
	var ev := []
	var i := 0
	for t in d.get("tx", []):
		ev.append([int(t.y), i, str(t.get("w", "")), str(t.e), TEXT])
		i += 1
	for aw in d.get("aw", []):
		var s := str(aw)
		var code := s.substr(5)
		var name: String = LeagueStats.AWARD_NAMES.get(code, code)
		if code == "Champion":
			name = "Won the Pigskin Bowl"
		elif code in ["All-League", "All-Star"]:
			name = "Named to the " + code + (" team" if code == "All-League" else "")
		else:
			name = "Won " + name
		ev.append([int(s.substr(0, 4)), 1000 + i, "Season", name, GOLD])
		i += 1
	for e in d.get("ih", []):
		if int(e.get("out", 0)) < 0 or int(e.get("out", 0)) >= 6:
			ev.append([int(e.y), 500 + i, str(e.w), "%s (%s)" % [e.t, "out for the season" if int(e.out) < 0 else "out %d weeks" % int(e.out)], RED])
			i += 1
	ev.sort_custom(func(p, q): return p[0] > q[0] or (p[0] == q[0] and p[1] > q[1]))
	var ry := y + 36
	var max_lines := int((a.end.y - ry) / 25)
	for e in ev.slice(0, max_lines):
		g.text(Fonts.list_bold, str(e[0]), x, ry, Color.WHITE)
		g.text(Fonts.small, str(e[2]), x + 56, ry + 3, MenuStyle.MUTED)
		g.text(Fonts.list, RosterScreen._fit(Fonts.list, str(e[3]), lw - 190), x + 180, ry, e[4])
		ry += 25
	if ev.is_empty():
		g.text(Fonts.list, "Nothing yet.", x, ry, MenuStyle.MUTED)
	# Season by season: team, age, rating and the year's line.
	var rx := x + lw + 30
	var rw := a.size.x - lw - 30
	_section(g, rx, y, rw, "SEASON BY SEASON")
	ry = y + 36
	var car: Array = d.get("car", [])
	var lines := []
	for c in car:
		lines.append([int(c.y), str(c.t), int(c.get("o", 0)), c.s])
	if f.phase in ["REGULAR", "PLAYOFFS"] and not d.get("s", {}).is_empty():
		lines.append([f.year, _team_abbr(), int(d.ovr), d.s])
	lines.reverse()
	for l in lines.slice(0, int((a.end.y - ry) / 25)):
		g.text(Fonts.list_bold, str(l[0]), rx, ry, Color.WHITE)
		g.text(Fonts.list, l[1], rx + 56, ry, BLUE)
		if int(l[2]) > 0:
			g.text(Fonts.list_bold, str(l[2]), rx + 120, ry, RosterScreen.grade_color(int(l[2])))
		g.text(Fonts.small, RosterScreen._fit(Fonts.small, _line(d, l[3]), rw - 170), rx + 162, ry + 3, TEXT)
		ry += 25
	if lines.is_empty():
		g.text(Fonts.list, "No seasons played yet.", rx, ry, MenuStyle.MUTED)
