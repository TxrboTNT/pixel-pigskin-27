class_name MainMenu
extends Screen
## The main menu: PLAY NOW (1 player vs CPU), 2 PLAYERS (needs a controller), GAME MODES (Franchise:
## Be a GM) and FEATURES (Rosters), plus a team picker for a new franchise / the rosters.
##
##   up / down: W / S, arrows, D-pad      select: ENTER / SPACE, (A)      back: ESC, (B)
##   mouse: click a bar / a team

const MUSIC := "theme.wav"
const BAR_W := 560.0

var state := "main"
var sel := 0
var pick_for := ""
var pick_idx := 14
var featured := 14
var _t := 0.0
var _feature_t := 0.0
var _confirm := false
var _note := ""
var _hits: Array = []
var _stack: Array = []


func enter() -> void:
	main.play_music(MUSIC)
	Franchise.in_use = false
	Session.franchise_game = false
	Session.pro_bowl = false
	state = "main"
	sel = 0
	_stack.clear()
	_confirm = false
	_note = ""
	featured = randi_range(1, Teams.COUNT)


func tick(delta_ms: float) -> void:
	_t += delta_ms / 1000.0
	_feature_t += delta_ms
	if state != "pick" and _feature_t > 6000.0:
		_feature_t = 0.0
		featured = featured % Teams.COUNT + 1


## [label, description, action]
func _items() -> Array:
	match state:
		"main":
			return [["PLAY NOW", "Jump right into a game: pick your team and an opponent, then kick off.", "vs_cpu"],
					["2 PLAYERS", "Head to head: one of you on offense, the other on defense, every snap. Keyboard + controller, or two controllers."
							if Controls.two_player_ok() else "Connect a controller to play 2 players (keyboard + controller, or two controllers).", "two_player"],
					["GAME MODES", "Franchise: run a team for as many seasons as you want.", "modes"],
					["FEATURES", "Rosters and depth charts for every team.", "features"]]
		"modes":
			return [["FRANCHISE: BE A GM", "Take over a team: play or sim the season, make the playoffs, re-sign, sign free agents, draft and trade.", "franchise"]]
		"franchise":
			var out := []
			if Franchise.save_exists():
				var f := Franchise.current if Franchise.current != null else Franchise.load_save()
				if f != null:
					var t := Teams.get_team(f.user_team)
					out.append(["CONTINUE: %s %d" % [t.name.to_upper(), f.year], "%s  -  %s, %s" % [f.week_label(), f.record_str(f.user_team), Teams.full_name(t).capitalize()], "continue"])
			out.append(["NEW FRANCHISE", "Pick a team and start a new league (2026 season).", "new_franchise"])
			return out
		"features":
			return [["ROSTERS", "Every team's roster, ratings and depth chart.", "rosters"]]
	return []


func _title() -> String:
	match state:
		"play": return "PLAY NOW"
		"modes": return "GAME MODES"
		"franchise": return "FRANCHISE: BE A GM"
		"features": return "FEATURES"
		"pick": return "SELECT YOUR TEAM" if pick_for == "franchise" else "ROSTERS"
	return ""


# ---------------------------------------------------------------- input

func _push(new_state: String) -> void:
	_stack.append([state, sel])
	state = new_state
	sel = 0
	_confirm = false
	_note = ""


func _back() -> void:
	if _stack.is_empty():
		return
	var prev: Array = _stack.pop_back()
	state = prev[0]
	sel = prev[1]
	_confirm = false
	_note = ""


func _activate() -> void:
	if state == "pick":
		_pick_team()
		return
	var items := _items()
	if items.is_empty():
		return
	match items[sel][2]:
		"play": _push("play")
		"modes": _push("modes")
		"features": _push("features")
		"franchise": _push("franchise")
		"vs_cpu":
			Session.vs_cpu = true
			main.go("teams")
		"two_player":
			if Controls.two_player_ok():
				Session.vs_cpu = false
				main.go("teams")
		"continue":
			if Franchise.current == null:
				Franchise.load_save()
			Franchise.in_use = true
			main.go("franchise")
		"new_franchise":
			pick_for = "franchise"
			pick_idx = featured
			_push("pick")
		"rosters":
			pick_for = "roster"
			pick_idx = featured
			_push("pick")


func _pick_team() -> void:
	if pick_for == "roster":
		Session.roster_team_num = pick_idx
		Session.roster_return = "title"
		main.go("roster")
		return
	if Franchise.save_exists() and not _confirm:
		_confirm = true
		_note = "This replaces your saved franchise. Select again to confirm."
		return
	Franchise.create(pick_idx)
	Franchise.in_use = true
	main.go("franchise")


func _move(d: int) -> void:
	if state == "pick":
		pick_idx = clampi(pick_idx + d * 8, 1, Teams.COUNT) if absi(d) == 1 else pick_idx
		return
	var n := _items().size()
	if n > 0:
		sel = wrapi(sel + d, 0, n)


func _move_x(d: int) -> void:
	if state == "pick":
		# The grid is one column per division (4 teams down).
		var col := (pick_idx - 1) / 4
		var row := (pick_idx - 1) % 4
		col = wrapi(col + d, 0, 8)
		pick_idx = col * 4 + row + 1
		_confirm = false
		_note = ""


func _move_y(d: int) -> void:
	if state == "pick":
		var col := (pick_idx - 1) / 4
		var row := wrapi((pick_idx - 1) % 4 + d, 0, 4)
		pick_idx = col * 4 + row + 1
		_confirm = false
		_note = ""
	else:
		_move(d)


func on_command(cmd: Dictionary) -> void:
	# W / S, arrows and the D-pad move.
	match Controls.nav(cmd):
		"up":
			_move_y(-1)
			return
		"down":
			_move_y(1)
			return
		"left":
			_move_x(-1)
			return
		"right":
			_move_x(1)
			return
	match cmd.a:
		"CONTINUE":
			_activate()
		"QUIT":
			_back()
		"MODE":
			Session.vs_cpu = true
			main.go("teams")
		"PICK":
			match cmd.i:
				0: _activate()
				2: _back()
		"PREV": _move_x(-1) if state == "pick" else _move_y(-1)
		"NEXT": _move_x(1) if state == "pick" else _move_y(1)


func _input(event: InputEvent) -> void:
	if not visible or main == null or main.fade_amount() > 0.0:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p := get_local_mouse_position()
		for h in _hits:
			if (h[0] as Rect2).has_point(p):
				if state == "pick":
					if pick_idx == h[1]:
						_activate()
					else:
						pick_idx = h[1]
						_confirm = false
						_note = ""
				else:
					if sel == h[1]:
						_activate()
					else:
						sel = h[1]
				return
	elif event is InputEventMouseMotion and state != "pick":
		var p2 := get_local_mouse_position()
		for h in _hits:
			if (h[0] as Rect2).has_point(p2):
				sel = h[1]


# ---------------------------------------------------------------- drawing

func render(g: Gfx) -> void:
	_hits.clear()
	var w := float(Layout.WIDTH)
	var h := float(Layout.height)
	var team := Teams.get_team(pick_idx if state == "pick" else featured)
	MenuStyle.background(g, w, h, team, _t)
	MenuStyle.wordmark(g, 60, 40)
	if state == "pick":
		_draw_picker(g, w, h)
	else:
		_draw_menu(g, w, h, team)
	MenuStyle.now_playing(g, 60, h - 92, MUSIC)
	var hint := Controls.move_cap() + " Move      " + MenuStyle.select_cap() + " Select"
	if state != "main":
		hint += "      " + MenuStyle.back_cap() + " Back"
	MenuStyle.hints(g, hint, w - 60, h - 52)


func _draw_menu(g: Gfx, w: float, h: float, team: Team) -> void:
	var x := 60.0
	var y := 160.0
	var t := _title()
	if t != "":
		g.text(Fonts.bar_small, t, x + 6, y - 36, Color8(250, 189, 22))
	var items := _items()
	for i in items.size():
		var r := MenuStyle.bar(g, x - i * 0.0, y + i * (MenuStyle.BAR_H + 12), BAR_W, items[i][0], i == sel)
		_hits.append([r, i])
	# What the highlighted choice does.
	if sel < items.size():
		var dy := y + items.size() * (MenuStyle.BAR_H + 12) + 16
		var lines := Gfx.wrap(Fonts.list, items[sel][1], BAR_W)
		for l in lines:
			g.text(Fonts.list, l, x + 8, dy, Color8(210, 216, 230))
			dy += Fonts.list.height() + 4
	_draw_feature_card(g, w, h, team)


## The featured team on the right: logo on a slanted team-colored card.
func _draw_feature_card(g: Gfx, w: float, h: float, team: Team) -> void:
	var cx := w * 0.76
	var cy := h * 0.42
	var cw := 470.0
	var ch := 380.0
	var x0 := cx - cw / 2.0
	var y0 := cy - ch / 2.0
	var c := team.primary
	g.poly([x0 + 40, y0, x0 + cw, y0, x0 + cw - 40, y0 + ch, x0, y0 + ch], Color(c.r, c.g, c.b, 0.85))
	g.poly([x0 + cw - 70, y0, x0 + cw, y0, x0 + cw - 40, y0 + ch, x0 + cw - 110, y0 + ch], Color(team.secondary.r, team.secondary.g, team.secondary.b, 0.6))
	var logo := team.logo()
	if logo != null:
		var s := minf(300.0 / logo.get_width(), 240.0 / logo.get_height())
		var lw := logo.get_width() * s
		var lh := logo.get_height() * s
		var bob := sin(_t * 1.3) * 4.0
		g.image(logo, cx - lw / 2.0, cy - lh / 2.0 - 20 + bob, lw, lh)
	g.text_centered(Fonts.bar, Teams.full_name(team), cx, y0 + ch - 60, Color.WHITE)


func _draw_picker(g: Gfx, w: float, h: float) -> void:
	var t := _title()
	g.text(Fonts.bar_small, t, 66, 124, Color8(250, 189, 22))
	var cols := 8
	var cell_w := 150.0
	var cell_h := 104.0
	var gx := (w - cols * cell_w) / 2.0
	var gy := 190.0
	var divs := ["AC N", "AC E", "AC S", "AC W", "NC E", "NC N", "NC S", "NC W"]
	for col in cols:
		g.text_centered(Fonts.stat_header, divs[col], gx + col * cell_w + cell_w / 2.0, gy - 22, MenuStyle.MUTED)
		for row in 4:
			var idx := col * 4 + row + 1
			var team := Teams.get_team(idx)
			var x := gx + col * cell_w
			var y := gy + row * cell_h
			var selected := idx == pick_idx
			g.rrect(x + 4, y + 4, cell_w - 8, cell_h - 8, 8, MenuStyle.SEL if selected else Color(1, 1, 1, 0.07))
			var logo := team.logo()
			if logo != null:
				var s := minf((cell_w - 40) / logo.get_width(), (cell_h - 44) / logo.get_height())
				g.image(logo, x + cell_w / 2.0 - logo.get_width() * s / 2.0, y + 12, logo.get_width() * s, logo.get_height() * s)
			g.text_centered(Fonts.stat_header, team.name.to_upper(), x + cell_w / 2.0, y + cell_h - 28, Color.WHITE)
			_hits.append([Rect2(x, y, cell_w, cell_h), idx])
	# The highlighted team's ratings.
	var team2 := Teams.get_team(pick_idx)
	var tr := Roster.load_team(team2.name).team_ratings()
	var iy := gy + 4 * cell_h + 18
	g.text(Fonts.bar, Teams.full_name(team2), gx + 6, iy, Color.WHITE)
	var rx := gx + 6 + Fonts.bar.width(Teams.full_name(team2)) + 30
	for pair in [["OVR", tr.ovr], ["OFF", tr.off], ["DEF", tr.def]]:
		g.text(Fonts.runpass, pair[0], rx, iy + 14, MenuStyle.MUTED)
		rx += Fonts.runpass.width(pair[0]) + 6
		g.text(Fonts.bar_small, str(pair[1]), rx, iy + 6, RosterScreen.grade_color(pair[1]))
		rx += Fonts.bar_small.width(str(pair[1])) + 24
	if _note != "":
		g.text(Fonts.list_bold, _note, gx + 6, iy + 48, Color8(255, 200, 80))
	elif pick_for == "franchise":
		g.text(Fonts.list, "Be the general manager of the %s." % team2.name, gx + 6, iy + 48, Color8(210, 216, 230))
