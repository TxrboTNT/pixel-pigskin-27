class_name TeamSelectScreen
extends Screen
## Team select. Player 1 is the home team (left), player 2 / the CPU the away team (right).
## Each player browses with their own keys or controller and readies up.
## vs CPU on a controller: D-pad left/right = your team, LB/RB = opponent, D-pad up = difficulty.

var _ready := [false, false]
## Team ratings by team name (rebuilt on enter, since depth charts may have changed).
var _ratings := {}


func enter() -> void:
	main.play_music("theme.wav")
	_ready = [false, false]
	_ratings.clear()
	if Session.away_num == Session.home_num:
		Session.away_num = _wrap(Session.away_num + 1)
	Session.home_team = Teams.get_team(Session.home_num)
	Session.away_team = Teams.get_team(Session.away_num)


## Step a side's team, skipping the other side's (a team can't play itself: it's the same
## 53 players).
static func _step_team(n: int, d: int, other: int) -> int:
	n = _wrap(n + d)
	if n == other:
		n = _wrap(n + d)
	return n


func tick(_delta_ms: float) -> void:
	if _ready[0] and (_ready[1] or Session.vs_cpu):
		_ready = [false, false]
		Session.home_team = Teams.get_team(Session.home_num)
		Session.away_team = Teams.get_team(Session.away_num)
		Session.player_team = Session.home_team
		Session.cpu_team = Session.away_team
		# Exhibition games: the broadcast picked here, or a random one.
		var rnd: String = Tv.NETS[randi() % Tv.NETS.size()]
		Session.set_network(rnd, {"NBC": "SUN", "ESPN": "MON", "PRIME": "THU"}.get(rnd, "SUN"), "4:25PM" if rnd == "FOX" and randf() < 0.3 else "")
		Session.request_new_game()
		main.go("coin")


func render(g: Gfx) -> void:
	g.rect(0, 0, Layout.WIDTH, Layout.height + 400, BG)
	g.text_centered(Fonts.title, "SELECT TEAMS", Layout.WIDTH / 2.0, 30, Color.WHITE)
	var gm := "[G]  gameplay:  " + ("ACTION  (you play every snap)" if Session.action else "SIM  (call plays, watch them)")
	KeyHint.draw_centered(g, Fonts.menu, gm, Layout.WIDTH / 2.0, Layout.height - 100, Color8(230, 232, 240))
	_draw_side(g, Controls.P1, Teams.get_team(Session.home_num), "HOME", Layout.WIDTH * 0.25)
	_draw_side(g, Controls.P2, Teams.get_team(Session.away_num), "AWAY", Layout.WIDTH * 0.75)
	var foot := "1 PLAYER vs CPU: pick your team and your opponent, then ready up." if Session.vs_cpu \
			else "2 PLAYERS: " + ("player 1 on the keyboard, player 2 on the controller." if Controls._pads().size() == 1 \
			else "player 1 on controller 1, player 2 on controller 2.") + " The game starts when both are ready."
	g.text_centered(Fonts.runpass, foot, Layout.WIDTH / 2.0, Layout.height - 50, MUTED)


func _draw_side(g: Gfx, player: int, team: Team, label: String, center_x: float) -> void:
	var panel_w := Layout.WIDTH * 0.42
	var px := center_x - panel_w / 2.0
	var py := 100.0
	var ph := Layout.height - 252.0      # leaves room for the broadcast / gameplay lines
	var cpu := Session.vs_cpu and player == Controls.P2
	var is_ready: bool = _ready[Controls.P1] if cpu else _ready[player]
	var border := 4.0 if is_ready else 1.5
	g.rrect(px - border, py - border, panel_w + 2 * border, ph + 2 * border, 14, GOOD if is_ready else Color8(70, 76, 90))
	# Panel tinted with the team's color.
	var t := team.primary * 0.35
	g.rrect(px, py, panel_w, ph, 12, Color(0.11 + t.r * 0.5, 0.12 + t.g * 0.5, 0.15 + t.b * 0.5))
	var who := "CPU" if cpu else ("YOU" if Session.vs_cpu else "PLAYER %d" % (player + 1))
	g.text_centered(Fonts.menu, who + "  -  " + label, center_x, py + 20, Color.WHITE)
	# Fit the logo inside a fixed box so the team name always lands in the same spot.
	var logo := team.logo()
	var box_w := panel_w - 80
	var box_h := minf(300, ph - 260)
	var s := minf(box_w / logo.get_width(), box_h / logo.get_height())
	var lw := logo.get_width() * s
	var lh := logo.get_height() * s
	var box_y := py + 64
	g.image(logo, center_x - lw / 2.0, box_y + (box_h - lh) / 2.0, lw, lh)
	var city := Teams.city(team)
	if city != "":
		g.text_centered(Fonts.stat_header, city, center_x, box_y + box_h + 2, MUTED)
	g.text_centered(Fonts.title, team.name.to_upper(), center_x, box_y + box_h + 18, Color.WHITE)
	_draw_ratings(g, team, center_x, box_y + box_h + 72)
	var hint_y := py + ph - 116
	var p1_pad := Controls.has_pad(Controls.P1)
	if cpu:
		var keys: String = "[LB] [RB]" if p1_pad else "[%s] [%s]" % [Controls.PREV_LABEL[player], Controls.NEXT_LABEL[player]]
		var diff_key: String = "[DPAD-UD]" if p1_pad else "[" + Controls.TAB_LABEL[player] + "]"
		KeyHint.draw_centered(g, Fonts.menu, keys + "  change opponent", center_x, hint_y, ACCENT)
		KeyHint.draw_centered(g, Fonts.menu, diff_key + "  difficulty:  " + Session.difficulty_label(), center_x, hint_y + 36, ACCENT)
		var roster_key: String = "[(B)]" if p1_pad else "[" + Controls.OPTION_LABEL[player][1] + "]"
		KeyHint.draw_centered(g, Fonts.runpass, roster_key + "  roster & depth chart", center_x, hint_y + 76, MUTED)
	elif is_ready:
		g.text_centered(Fonts.menu, "READY", center_x, hint_y, GOOD)
		KeyHint.draw_centered(g, Fonts.runpass, Controls.pick_cap(player, 0) + " not ready", center_x, hint_y + 38, MUTED)
	else:
		var keys: String = ("[DPAD-LR]" if Session.vs_cpu else Controls.prev_cap(player) + " " + Controls.next_cap(player)) if Controls.has_pad(player) \
				else "[%s] [%s]" % [Controls.PREV_LABEL[player], Controls.NEXT_LABEL[player]]
		KeyHint.draw_centered(g, Fonts.menu, keys + "  change team", center_x, hint_y, ACCENT)
		var ready_key: String = "[(A)]" if Controls.has_pad(player) else "[ENTER]"
		KeyHint.draw_centered(g, Fonts.menu, ready_key + "  ready", center_x, hint_y + 36, ACCENT)
		KeyHint.draw_centered(g, Fonts.runpass, Controls.pick_cap(player, 1) + "  roster & depth chart", center_x, hint_y + 76, MUTED)


## "OVR 86   OFF 88   DEF 85" under the team name.
func _draw_ratings(g: Gfx, team: Team, center_x: float, y: float) -> void:
	if not _ratings.has(team.name):
		_ratings[team.name] = Roster.load_team(team.name).team_ratings()
	var tr: Dictionary = _ratings[team.name]
	var parts := [["OVR", tr.ovr], ["OFF", tr.off], ["DEF", tr.def]]
	var lf := Fonts.runpass
	var nf := Fonts.menu
	var total := 0.0
	for p in parts:
		total += lf.width(p[0]) + 8 + nf.width(str(p[1])) + 26
	var x := center_x - (total - 26) / 2.0
	for p in parts:
		g.text(lf, p[0], x, y + 7, MUTED)
		x += lf.width(p[0]) + 8
		g.text(nf, str(p[1]), x, y, RosterScreen.grade_color(p[1]))
		x += nf.width(str(p[1])) + 26


func _open_roster(team_num: int) -> void:
	Session.roster_team_num = team_num
	Session.roster_return = "teams"
	main.go("roster")


func on_command(cmd: Dictionary) -> void:
	var p: int = cmd.p
	if cmd.a == "QUIT":
		main.go("title")
		return
	if false:
		pass
		return
	if cmd.a == "ACTION":
		Session.action = not Session.action
		return
	if cmd.a == "CONTINUE":
		# Enter / Space / (A) readies up too (the keyboard is player 1's).
		var rp: int = Controls.P1 if Session.vs_cpu or int(cmd.p) < 0 else int(cmd.p)
		_ready[rp] = not _ready[rp]
		return
	if p < 0:
		return
	var pad: bool = cmd.src == "pad"
	# Roster & depth chart: (Y) / W / O for your own team; vs CPU, (B) / O for the opponent.
	if cmd.a == "PICK" and not _ready[p if not Session.vs_cpu else 0]:
		if cmd.i == 1:
			_open_roster(Session.home_num if p == Controls.P1 else Session.away_num)
			return
		if cmd.i == 2 and Session.vs_cpu and pad:
			_open_roster(Session.away_num)
			return
	if Session.vs_cpu:
		# Keyboard: P2's keys run the CPU side. Controller: everything comes from player 1's pad.
		var cpu_side: bool = p == Controls.P2 or (pad and cmd.a == "PREV" and _is_bumper(cmd)) \
				or (pad and cmd.a == "NEXT" and _is_bumper(cmd))
		if cmd.a == "TAB" and (p == Controls.P2 or pad):
			Session.difficulty = (Session.difficulty + 1) % CpuCoach.DIFFICULTIES.size()
			return
		if cmd.a == "PICK" and cmd.i == 0 and p == Controls.P1:
			_ready[0] = not _ready[0]
			return
		if _ready[0]:
			return
		var delta := 1 if cmd.a == "NEXT" else (-1 if cmd.a == "PREV" else 0)
		if delta != 0:
			if cpu_side:
				Session.away_num = _step_team(Session.away_num, delta, Session.home_num)
			else:
				Session.home_num = _step_team(Session.home_num, delta, Session.away_num)
		return
	if cmd.a == "PICK" and cmd.i == 0:
		_ready[p] = not _ready[p]
		return
	if _ready[p]:
		return
	var d := 1 if cmd.a == "NEXT" else (-1 if cmd.a == "PREV" else 0)
	if d != 0:
		if p == Controls.P1:
			Session.home_num = _step_team(Session.home_num, d, Session.away_num)
		else:
			Session.away_num = _step_team(Session.away_num, d, Session.home_num)


## Controller PREV/NEXT come from both the bumpers and the D-pad; vs CPU the bumpers pick
## the opponent and the D-pad picks your own team.
func _is_bumper(cmd: Dictionary) -> bool:
	return cmd.get("bumper", false)


static func _wrap(n: int) -> int:
	if n > Teams.COUNT:
		return 1
	if n < 1:
		return Teams.COUNT
	return n
