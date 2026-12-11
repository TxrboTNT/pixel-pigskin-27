class_name GameScreen
extends Screen
## The game: field, scorebug, both players' play-calling panels, play-by-play and leaders.

const BACKGROUND := Color8(64, 64, 64)
const PANEL_BG := Color8(0, 0, 0, 150)
const CARD_BG := Color8(12, 14, 20)
const RUN_RED := Color8(200, 40, 40)
const PASS_BLUE := Color8(30, 90, 200)
const TURF := Color8(77, 128, 100)
## Every other 5-yard band is mowed slightly darker, like a real field.
const TURF_STRIPE := Color8(70, 119, 92)
const LINE_TO_GAIN := Color8(250, 214, 30)
const LINE_TO_GAIN_4TH := Color8(235, 60, 50)
const SCRIMMAGE := Color8(40, 110, 255)
const QUIT_MS := 3000.0

var game: Game
var booth: Commentary
## Action mode: the vertical, zoomed-in camera (the offense always going up the screen).
var field := LiveField.new()
## The kick meter (action mode, the user kicking): {stage 1 power / 2 accuracy, t, power, aim}.
var meter := {}
var show_stats := false
var stat_y := 0.0
var _quit_ms := 0.0
var _hint_cache := {}
var _leaders: Array = []
## Supersim: the target menu, speed (0 normal, 1 fast, 2 instant) and "jump to next play".
var _sim_menu := false
var _sim_sel := 0
var sim_speed := 0
var _jump := false
const SIM_SPEEDS := [["NORMAL", 12.0], ["FAST", 40.0], ["INSTANT", 400.0]]
const SIM_COLORS := {"run": Color8(205, 45, 45), "pass": Color8(40, 105, 220), "kick": Color8(40, 170, 70),
		"return": Color8(150, 150, 150), "neg": Color8(240, 200, 40)}


func _init() -> void:
	super()
	game = Game.new()
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED     # the field's grass tiles
	game.overtime_toss_requested.connect(func() -> void: main.go("coin"))


func enter() -> void:
	main.stop_music()
	if not game.play_sound.is_connected(main.play_sound):
		game.play_sound.connect(main.play_sound)
	show_stats = false
	_sim_menu = false
	game.enter()
	if booth == null or game.snap_count == 0:
		if booth != null:
			booth.stop()
		booth = Commentary.new(game)


func leave() -> void:
	if booth != null:
		booth.stop()


func tick(delta_ms: float) -> void:
	_quit_ms = maxf(0, _quit_ms - delta_ms)
	if _sim_menu:
		return      # paused while choosing
	if booth != null:
		booth.update(delta_ms)
	if game.supersim != "":
		_sim_tick(delta_ms)
		return
	if game.live_sim != null:
		if game.two_humans():
			game.live_sim.set_inputs(_live_input(true, game.off_player()), _live_input(true, game.def_player()))
		else:
			game.live_sim.inp = _live_input()
		_tick_meter(delta_ms)
	elif game.presnap != null and game.two_humans():
		# 2 players before the snap: the defender walks his man around, the offense sends motion.
		if game.presnap_pick >= 0:
			game.move_presnap_pick(_live_input(false, game.def_player()).move * 5.5 * delta_ms / 1000.0)
		if game.offense_pick >= 0:
			game.move_offense_pick(_live_input(false, game.off_player()).move.x, delta_ms / 1000.0)
	elif game.presnap != null and game.presnap_pick >= 0:
		var mv: Vector2 = _live_input(false).move
		game.move_presnap_pick(mv * 5.5 * delta_ms / 1000.0)      # walk him around before the snap
	elif game.presnap != null and game.offense_pick >= 0 and game.player_ball:
		game.move_offense_pick(_live_input(false).move.x, delta_ms / 1000.0)      # send him in motion
	game.update(delta_ms)
	if Session.action and game.play_view != null:
		var pv := game.play_view
		var playing: bool = game.live_sim != null or (game.animating() and pv.phase == PlayView.Phase.PLAY) \
				or pv.phase == PlayView.Phase.AFTER
		field.update(pv, game.live_sim, playing, delta_ms, _return_cam())


## Runs the game faster while supersimming (in steps of at most 100 ms of game time).
func _sim_tick(delta_ms: float) -> void:
	var budget: float = delta_ms * SIM_SPEEDS[sim_speed][1]
	var target := -1
	if _jump:
		_jump = false
		target = int(game.last_play.get("snap", 0)) + 1
		budget = 0.0
		for i in 3000:
			_sim_step(100.0)
			if game.supersim == "" or (int(game.last_play.get("snap", 0)) >= target and not game.animating()):
				break
		return
	var steps := 0
	while budget > 0.0 and game.supersim != "" and steps < 400:
		var stp := minf(budget, 100.0)
		_sim_step(stp)
		budget -= stp
		steps += 1


func _sim_step(ms: float) -> void:
	if game.clock.quarter_transition:
		game.clock.skip_transition()
	game.update(ms)


static func _s(px: float) -> float:
	return px * Layout.FIELD_SCALE


## True when the offense is on the right side of the screen (driving left).
func _right() -> bool:
	return (Session.player_right and game.player_ball) or (Session.player_left and game.cpu_ball)


# ================================================================ input

func on_command(cmd: Dictionary) -> void:
	var g := game
	var clock := g.clock
	if cmd.a == "ACTION":
		Session.action = not Session.action
		g.add_alert("GAMEPLAY: " + ("ACTION (you play the snaps)" if Session.action else "SIM (call plays, watch them)"), Color8(250, 189, 22))
		return
	if g.live_sim != null:
		_live_command(cmd)
		return
	if _sim_menu:
		_sim_menu_command(cmd)
		return
	if g.supersim != "" and clock.game_over:
		g.supersim = ""
	if g.supersim != "":
		# While simming: (B) / ESC cancel, (Y) / W next play, (X) / Q speed, box score.
		if cmd.a == "QUIT" or (cmd.a == "PICK" and cmd.i == 2):
			g.stop_supersim()
		elif cmd.a == "PICK" and cmd.i == 1:
			_jump = true
		elif cmd.a == "PICK" and cmd.i == 0:
			sim_speed = (sim_speed + 1) % SIM_SPEEDS.size()
		elif cmd.a == "BOX":
			show_stats = not show_stats
			stat_y = 0
		return
	if cmd.a == "COMMENTARY":
		Session.commentary = (Session.commentary + 1) % Commentary.MODES.size()
		if Session.commentary in [2, 3] and booth != null:
			booth.stop()
		g.add_alert("COMMENTARY: " + Commentary.MODES[Session.commentary], Color8(250, 189, 22))
		return
	if cmd.a == "SIM" and Session.action and cmd.get("src", "") == "pad":
		return          # RT is sprint in action mode (supersim: F)
	if cmd.a == "SIM" and not clock.game_over and not show_stats:
		_sim_menu = true
		_sim_sel = 0
		return
	if Session.franchise_game and clock.game_over and (cmd.a == "CONTINUE" or cmd.a == "QUIT"):
		_back_to_franchise(true)
		return
	if cmd.a == "QUIT":
		if _quit_ms > 0:
			_quit_ms = 0
			if Session.franchise_game:
				_back_to_franchise(false)
				return
			Session.request_new_game()
			main.go("teams")
		else:
			_quit_ms = QUIT_MS
		return
	if cmd.a == "BOX":
		show_stats = not show_stats
		stat_y = 0
		return
	if show_stats:
		var dir: String = cmd.get("dir", "")
		if cmd.a == "SCROLL" or cmd.a == "TAB":
			if dir == "down":
				stat_y -= 100
			elif dir == "up":
				stat_y = minf(0, stat_y + 100)
		return
	if cmd.a == "DEV" and Session.debug:
		_developer_key(cmd.i)
		return
	if clock.game_over:
		return
	# A flag to decide: (A) / Y accepts, (X) / N declines (the chooser only).
	if not g.pending_penalty.is_empty() and not (g.animating() and g.anim_ms > 900.0):
		var chooser: int = g.pending_penalty.get("chooser", Controls.P1)
		var from_chooser: bool = int(cmd.get("p", -1)) in [-1, chooser]
		if from_chooser and cmd.a == "CONTINUE":
			g.decide_penalty(true)
			return
		if from_chooser and cmd.a == "PICK" and int(cmd.i) == 0 and cmd.get("src", "") == "pad":
			g.decide_penalty(false)
			return
		if int(cmd.get("p", -1)) == chooser and cmd.a in ["PICK", "TAB", "NEXT", "PREV"]:
			return          # no play calling until the flag is settled
	# SPACE / (A) at the line: snap it (the human offense snaps when it's ready).
	if cmd.a == "CONTINUE" and g.presnap != null and not g.presnap.done and not g.presnap.offense_cpu() \
			and not g.presnap.audible_open and g.pending_penalty.is_empty():
		var snapper: int = int(cmd.p) if int(cmd.p) >= 0 else Controls.P1
		if not g.two_humans() or snapper == g.off_player():
			g.presnap.snap()
		return
	if cmd.a == "CONTINUE":
		if g.animating():
			g.end_animation()      # skip to the result
		elif clock.quarter_transition:
			clock.skip_transition()
		return
	if clock.quarter_transition:
		return
	var player: int = cmd.p
	if player < 0 or g.is_cpu_controlled(player):
		return   # the CPU coach drives player 2's side in a 1-player game
	if g.lineup or g.presnap != null:
		# D-pad left / right before the snap: switch players (the motion man on offense, your
		# defender on defense), like console football games.
		var on_off: bool = player == g.off_player()
		if g.presnap != null and Session.action and cmd.get("src", "") == "pad" and cmd.a in ["PREV", "NEXT"]:
			var step := -1 if cmd.a == "PREV" else 1
			if on_off and g.offense_pick >= 0:
				g.cycle_offense_pick(step * int(_xs()))
			elif not on_off and g.presnap_pick >= 0:
				g.cycle_presnap_pick(step * int(_xs()))
			return
		if cmd.a == "TIMEOUT":
			g.call_timeout(player)      # back to the huddle
		elif g.presnap != null and Session.action and g.presnap_pick >= 0 and not on_off:
			# Action mode, on defense: the stick moves your man, (B) switches, (X) / (Y) shift the line / LBs.
			var padc: bool = cmd.get("src", "") == "pad"
			if padc and cmd.a == "PICK" and int(cmd.i) == 2:
				g.cycle_presnap_pick()
			elif padc and cmd.a == "PICK":
				g.presnap.command(player, cmd)
		elif g.presnap != null and (cmd.a == "PICK" or cmd.a == "TAB"):
			g.presnap.command(player, cmd)
		elif g.presnap != null and Session.action and cmd.a == "CONTINUE":
			g.presnap.command(player, {p = player, a = "PICK", i = 2, src = cmd.get("src", "key")})     # (A) / SPACE: snap
		return
	var sel := g.selector(player)
	match cmd.a:
		"TIMEOUT": g.call_timeout(player)
		"PICK": sel.pick(cmd.i)
		"NEXT": sel.next_page()
		"PREV": sel.prev_page()
		"TAB": sel.tab_or_unlock()


## Flags: the accept / decline choice (console style), or the call that was just enforced.
func _draw_penalty(g: Gfx) -> void:
	var w := float(Layout.WIDTH)
	var pend := game.pending_penalty
	if not pend.is_empty():
		if game.animating() and game.anim_ms > 900.0:
			return            # let the play finish first
		var f: Dictionary = pend.foul
		var b: Dictionary = pend.before
		var bw := 900.0
		var bh := 250.0
		var x := (w - bw) / 2.0
		var y := 230.0
		var pad := Controls.has_pad(pend.get("chooser", Controls.P1))
		g.rrect(x - 4, y - 4, bw + 8, bh + 8, 14, Color8(255, 214, 40))
		g.rrect(x, y, bw, bh, 12, Color8(14, 16, 22, 245))
		# A little yellow flag in the corner.
		g.rect(x + 26, y + 18, 3, 34, Color8(220, 220, 220))
		g.poly([x + 29, y + 18, x + 58, y + 24, x + 29, y + 32], Color8(255, 214, 40))
		Scorebug._t(g, "heavy", 30, "FLAG ON THE PLAY", w / 2.0, y + 34, Color8(255, 214, 40))
		Scorebug._t(g, "bold", 19, Penalties.call_text(f, game, b), w / 2.0, y + 74, Color.WHITE)
		var rows := [["(A)" if pad else "[Y]", "ACCEPT", Penalties.terms(f, b), Penalties.describe(pend.accept, b, game), Color8(110, 220, 120)],
				["(X)" if pad else "[N]", "DECLINE", "The play stands", Penalties.describe(pend.after, b, game), Color8(240, 120, 110)]]
		for k in 2:
			var ry := y + 108 + k * 64
			var row: Array = rows[k]
			g.rrect(x + 18, ry, bw - 36, 54, 8, Color(1, 1, 1, 0.06))
			KeyHint.cap(g, Fonts.playname, row[0], x + 30, ry + 13)
			Scorebug._t(g, "heavy", 20, row[1], x + 96, ry + 27, row[4], 0)
			Scorebug._t(g, "bold", 14, row[2], x + 250, ry + 17, Color8(200, 202, 212), 0)
			Scorebug._t(g, "bold", 17, row[3], x + 250, ry + 38, Color.WHITE, 0)
		return
	var n := game.penalty_notice
	if n.is_empty() or (game.animating() and game.anim_ms > 900.0):
		return
	var nw := 760.0
	var nx := (w - nw) / 2.0
	var ny := 230.0
	var a := clampf(float(n.ms) / 500.0, 0.0, 1.0)
	var col: Color = n.get("color", Color8(255, 214, 40))
	g.rrect(nx - 3, ny - 3, nw + 6, 126, 12, Color(col.r, col.g, col.b, a))
	g.rrect(nx, ny, nw, 120, 10, Color(0.05, 0.06, 0.09, 0.94 * a))
	Scorebug._t(g, "heavy", 24, n.title, w / 2.0, ny + 24, Color(col.r, col.g, col.b, a))
	var lines: Array = n.lines
	for i in lines.size():
		Scorebug._t(g, "bold", 16 if i == 0 else 15, lines[i], w / 2.0, ny + 54 + i * 22, Color(1, 1, 1, a))


## Ends a franchise game: records a finished game (and sims the rest of the week), or
## leaves an unfinished one unplayed, then back to the franchise hub.
func _back_to_franchise(finished: bool) -> void:
	Session.franchise_game = false
	Session.request_new_game()
	var f := Franchise.current
	if f != null and Session.pro_bowl:
		Session.pro_bowl = false
		if finished:
			var mine: String = Session.player_team.abbr
			var afc_pts := game.away_score()
			var nfc_pts := game.home_score()
			f.record_pro_bowl(afc_pts, nfc_pts, [[mine, game.player_roster], [Session.cpu_team.abbr, game.cpu_roster]])
			FranchiseScreen.pending_msg = "All-Star Game final: AC %d, NC %d" % [afc_pts, nfc_pts]
		main.go("franchise")
		return
	if f != null:
		if finished:
			var user_home := f.user_team == Session.home_num
			var mine := game.home_score() if user_home else game.away_score()
			var theirs := game.away_score() if user_home else game.home_score()
			var opp := Session.away_team if user_home else Session.home_team
			var opp_idx := Session.away_num if user_home else Session.home_num
			f.record_user_game(game.home_score(), game.away_score(),
					[[f.user_team, game.player_roster], [opp_idx, game.cpu_roster]])
			f.sim_week(true)
			FranchiseScreen.pending_msg = "%s %d-%d %s %s" % ["Won" if mine > theirs else ("Lost" if mine < theirs else "Tied"),
					mine, theirs, "vs" if user_home else "at", opp.name]
	main.go("franchise")


## Developer/test keys; only active with the F3 debug overlay on.
func _developer_key(key: int) -> void:
	match key:
		KEY_F6: game.yardline = 99
		KEY_F8: game.clock.set_one_second_left()
		KEY_F9:
			game.fumble_changer = 100 if game.fumble_changer == 0 else 0
			game.add_alert("Fumbles: ALWAYS" if game.fumble_changer > 0 else "Fumbles: normal", Color.ORANGE)
		KEY_F10:
			game.clock.change_play_clock(20 * GameClock.UNITS_PER_SECOND)
			if game.clock.running:
				game.clock.change_game_seconds(20 * GameClock.UNITS_PER_SECOND)


# ================================================================ render

func render(g: Gfx) -> void:
	# While the play animation runs, the scoreboard still shows the pre-snap situation.
	game.show_presnap_scoreboard(true)
	_render(g)
	game.show_presnap_scoreboard(false)


func _live_view() -> bool:
	return game.lineup or game.presnap != null or game.animating()


func _render(g: Gfx) -> void:
	g.rect(0, 0, Layout.WIDTH, Layout.height + 400, BACKGROUND)
	if Session.action and not show_stats and game.play_view != null and game.supersim == "":
		_render_action(g)
		return
	if show_stats:
		_draw_box_score(g)
	else:
		_draw_field(g)
		var simming := game.supersim != ""
		var pv := game.play_view
		if simming:
			_draw_drive_chart(g)
		elif pv != null and pv.quarter == game.clock.quarter and not game.clock.quarter_transition and not game.clock.game_over:
			pv.render(g, _live_view())
		if (game.player_ball or game.cpu_ball) and not game.clock.game_over and not _live_view():
			_draw_arrow(g)
		if game.presnap != null and not simming:
			_draw_presnap_overlay(g)
		_draw_scorebug(g)
		if booth != null and not simming:
			booth.draw_captions(g, Layout.field_center_x(), Layout.scorebug_y - 92, 1000)
		if simming:
			_draw_sim_board(g)
			_draw_sim_banner(g)
		else:
			_draw_player_panel(g, Controls.P1)
			_draw_player_panel(g, Controls.P2)
			_draw_play_by_play(g)
			_draw_leaders(g)
		_draw_alerts(g)
		_draw_banners(g)
		if _sim_menu:
			_draw_sim_menu(g)
	if _quit_ms > 0:
		_draw_quit_prompt(g)
	if Session.debug:
		_draw_debug(g)


# ---------------------------------------------------------------- field

func _draw_field(g: Gfx) -> void:
	var x0 := float(Layout.FIELD_X)
	var y0 := float(Layout.FIELD_Y)
	var w := float(Layout.FIELD_PLAY_WIDTH)
	var h := float(Layout.field_height)
	var sp := float(Layout.YARD)
	# Turf with mowing stripes.
	g.rect(x0 - sp * 10, y0, w + sp * 20, h, TURF)
	for yd in range(0, 100, 10):
		g.rect(x0 + yd * sp, y0, 5 * sp, h, TURF_STRIPE)
	# Endzones: each painted in the colors of the team defending it.
	var inset := _s(10)
	var left_team := game.player_team if Session.player_left else game.cpu_team
	var right_team := game.cpu_team if Session.player_left else game.player_team
	_draw_endzone(g, left_team, x0 - 10 * sp + inset, y0 + inset, 10 * sp - inset, h - 2 * inset, -90)
	_draw_endzone(g, right_team, x0 + 100 * sp, y0 + inset, 10 * sp - inset, h - 2 * inset, 90)
	# White border.
	var b := _s(10)
	var left := x0 - sp * 10
	var right := x0 + w + sp * 10
	g.rect(left - b, y0 - b, right - left + 2 * b, 2 * b, Color.WHITE)
	g.rect(left - b, y0 + h - b, right - left + 2 * b, 2 * b, Color.WHITE)
	g.rect(left - b, y0 - b, 2 * b, h + 2 * b, Color.WHITE)
	g.rect(right - b, y0 - b, 2 * b, h + 2 * b, Color.WHITE)
	# Yard lines, hash marks and numbers.
	var num_top := y0 + _s(150)
	var num_bottom := y0 + h - _s(150)
	var line_w := maxf(2.0, _s(3))
	for i in 101:
		var x := x0 + i * sp
		if i % 10 == 0 and i > 0 and i < 100:
			var num := str(100 - i if i > 50 else i)
			_draw_yard_number(g, num, x, num_top, true)
			_draw_yard_number(g, num, x, num_bottom, false)
			# Small triangles point toward the nearer goal line.
			if i != 50:
				var dir := 1.0 if i > 50 else -1.0
				_draw_pointer(g, x, num_top, dir)
				_draw_pointer(g, x, num_bottom, dir)
		if i % 5 == 0:
			g.rect(x, y0, line_w, h, Color.WHITE)
		else:
			g.rect(x, y0, line_w, _s(20), Color.WHITE)
			g.rect(x, y0 + h - _s(20), line_w, _s(15), Color.WHITE)
			g.rect(x, y0 + h / 2.0 - _s(60), line_w, _s(15), Color.WHITE)
			g.rect(x, y0 + h / 2.0 + _s(45), line_w, _s(15), Color.WHITE)
	# Home team logo at midfield, 10 yards wide.
	var logo := Session.home_team.logo()
	var logo_w := 10.0 * sp
	var logo_h := logo_w * logo.get_height() / logo.get_width()
	g.image(logo, x0 + 50 * sp - logo_w / 2.0, y0 + h / 2.0 - logo_h / 2.0, logo_w, logo_h)
	# Line of scrimmage (blue) and line to gain (yellow, red on 4th down).
	if (not game.player_ball and not game.cpu_ball) or game.clock.game_over:
		return
	var los := 100 - game.yardline if _right() else game.yardline
	var to_gain := los - game.distance if _right() else los + game.distance
	var los_x := x0 + los * sp
	var lw2 := maxf(3.0, _s(4))
	g.rect(los_x - lw2 / 2.0, y0, lw2, h, Gfx.with_alpha(SCRIMMAGE, 0.9))
	var show_gain := not game.trigger_kickoff and not game.pat and to_gain > 0 and to_gain < 100 and game.play_filter == "ALL"
	var gain_x := x0 + to_gain * sp
	if show_gain:
		g.rect(gain_x - lw2 / 2.0, y0, lw2, h, Gfx.with_alpha(LINE_TO_GAIN_4TH if game.down == 4 else LINE_TO_GAIN, 0.9))
		# Chain crew on the far sideline: down box at the line, sticks at the line to gain.
		g.image(Assets.pixel_art("leftchain"), los_x - 8, y0 - 14, 16, 28)
		g.image(Assets.pixel_art("rightchain"), gain_x - 8, y0 - 14, 16, 28)
	# The ball, spotted on the line of scrimmage (the play view draws its own).
	if game.play_view != null:
		return
	var bw := 17 * 1.4
	var bh := 9 * 1.4
	g.image(Assets.pixel_art("football"), los_x - bw / 2.0, y0 + h / 2.0 + _s(30), bw, bh)


func _draw_endzone(g: Gfx, team: Team, x: float, y: float, w: float, h: float, angle: float) -> void:
	g.rect(x, y, w, h, team.primary)
	# Thin inner stripe in the alternate color.
	var inset := _s(9)
	var stripe := Gfx.with_alpha(team.secondary, 0.55)
	g.rect(x + inset, y + inset, w - 2 * inset, 2, stripe)
	g.rect(x + inset, y + h - inset - 2, w - 2 * inset, 2, stripe)
	var name := team.name.to_upper()
	var f := Fonts.endzone
	var cx := x + w / 2.0
	var cy := y + h / 2.0
	var spacing := _s(6)
	var tw := Gfx.spaced_width(f, name, spacing)
	g.push()
	g.rotate_about(cx, cy, angle)
	# A soft shadow, then the name in the team's second color (if it reads well).
	g.text_spaced(f, name, cx - tw / 2.0 + 2, cy - f.height() / 2.0 + 2, spacing, Color(0, 0, 0, 0.25))
	g.text_spaced(f, name, cx - tw / 2.0, cy - f.height() / 2.0, spacing, Gfx.readable_on(team.primary, team.secondary))
	g.pop()


## A yard number centered on (cx, cy); top-of-field numbers are upside down, like a real field.
func _draw_yard_number(g: Gfx, num: String, cx: float, cy: float, upside_down: bool) -> void:
	var f := Fonts.heading
	var spacing := _s(7)
	var tw := Gfx.spaced_width(f, num, spacing)
	if upside_down:
		g.push()
		g.rotate_about(cx, cy, 180)
	g.text_spaced(f, num, cx - tw / 2.0, cy - f.height() / 2.0, spacing, Color.WHITE)
	if upside_down:
		g.pop()


func _draw_pointer(g: Gfx, x: float, cy: float, dir: float) -> void:
	var near := _s(34) * dir
	var tip := _s(53) * dir
	var half := _s(4)
	g.poly([x + near, cy - half, x + near, cy + half, x + tip, cy], Color.WHITE)


# ---------------------------------------------------------------- down & distance arrow

func _draw_arrow(g: Gfx) -> void:
	var sp := float(Layout.YARD)
	var dir := 1 if _right() else -1
	var los_pos: float
	if _right():
		los_pos = Layout.FIELD_X + 100 * sp - game.yardline * sp + roundf(_s(5))
	else:
		los_pos = Layout.FIELD_X + game.yardline * sp
	var ay := Layout.FIELD_Y + Layout.field_height / 2.0
	var ah := _s(15)
	var team := game.offense_team()
	# Down & distance arrow: outline in the secondary color, translucent fill.
	var pts := [los_pos, ay, los_pos + dir * sp, ay - ah, los_pos + dir * 7 * sp, ay - ah,
			los_pos + dir * 6 * sp, ay, los_pos + dir * 7 * sp, ay + ah, los_pos + dir * sp, ay + ah]
	g.poly(pts, Color8(0, 0, 0, 110 if dir < 0 else 160))
	g.poly_outline(pts, team.secondary, 2.5)
	var f := Fonts.safety if game.safety_kickoff else Fonts.runpass
	var text := game.down_dist.to_upper()
	var tw := f.width(text)
	var tx := los_pos - 6 * sp if dir < 0 else los_pos + 0.6 * sp
	# Keep the text inside the arrow body (it's ~5 yards wide).
	if tw > 5 * sp:
		tx = los_pos - sp - tw if dir < 0 else los_pos + sp
	g.text(f, text, tx, ay - f.height() / 2.0, Color.WHITE)
	# Team-colored tail with the logo.
	g.poly([los_pos + dir * 6.3 * sp, ay, los_pos + dir * 7.3 * sp, ay - ah, los_pos + dir * 10.3 * sp, ay - ah,
			los_pos + dir * 10.3 * sp, ay + ah, los_pos + dir * 7.3 * sp, ay + ah], team.primary)
	var logo := team.logo()
	var lh := _s(29)
	var lw := lh * logo.get_width() / logo.get_height()
	var max_w := _s(50)
	if lw > max_w:
		lh *= max_w / lw
		lw = max_w
	var lcx := los_pos + dir * (7.3 * sp + _s(17))
	g.image(logo, lcx - lw / 2.0, ay - lh / 2.0, lw, lh)


# ---------------------------------------------------------------- scorebug

func _draw_scorebug(g: Gfx) -> void:
	Scorebug.draw(g, Session.network, _bug_state(), Layout.field_center_x(), float(Layout.scorebug_y), float(Layout.SCOREBUG_H))


## A franchise team's record for the scorebug ("11-6"), "" otherwise.
func _record(num: int) -> String:
	var f := Franchise.current
	if not Session.franchise_game or Session.pro_bowl or f == null or num <= 0:
		return ""
	return f.record_str(num)


## What the scorebug shows (see scorebug.gd).
func _bug_state() -> Dictionary:
	var at := Session.away_team
	var ht := Session.home_team
	var clock := game.clock
	var poss := 0
	if game.player_ball or game.cpu_ball:
		poss = 1 if game.offense_team() == at else 2
	var status := ""
	if clock.game_over:
		status = "FINAL" if clock.quarter <= 4 else "FINAL/OT"
	elif clock.quarter_transition and not clock.two_min_transition:
		status = "HALFTIME" if clock.quarter == 2 else "END " + clock.quarter_str().to_upper()
	var secs := clock.game_seconds / float(GameClock.UNITS_PER_SECOND)
	var time_s := clock.time_string()
	if game.live_sim != null and game.live_sim.kind == "SCRIMMAGE":
		# The clock runs from the snap during a live play (the result charges the same time).
		var left := maxf(0.0, secs - game.live_sim.t)
		time_s = "%d:%02d" % [int(left) / 60, int(left) % 60]
		secs = left
	return {at = at, ht = ht, sa = game.away_score(), sh = game.home_score(), q = clock.quarter_str() if status == "" else "",
			time = time_s, dd = game.down_dist, pc = int(clock.play_clock / float(GameClock.UNITS_PER_SECOND)),
			poss = poss, status = status, day = Session.tv_day, rec_a = _record(Session.away_num), rec_h = _record(Session.home_num),
			to_a = game.player_timeouts if at == game.player_team else game.cpu_timeouts,
			to_h = game.player_timeouts if ht == game.player_team else game.cpu_timeouts,
			urgent = clock.quarter in [2, 4, 5] and secs < 120.0}


# ---------------------------------------------------------------- player panels

func _draw_player_panel(g: Gfx, player: int) -> void:
	var sel := game.selector(player)
	var team := game.team_of(player)
	var x := Layout.panel_x(player)
	var y := float(Layout.panel_y)
	var w := float(Layout.PANEL_W)
	var hf := Fonts.stat_header
	# Header: team chip, player label, role, tabs
	var chip_w := 40.0
	g.rect(x, y, chip_w, 18, team.primary)
	g.text(hf, team.abbr, x + (chip_w - hf.width(team.abbr)) / 2.0, y + (18 - hf.height()) / 2.0, Color.WHITE)
	var cpu := game.is_cpu_controlled(player)
	var who := "CPU (" + Session.difficulty_label() + ")" if cpu else ("YOU" if Session.vs_cpu else "PLAYER %d" % (player + 1))
	g.text(hf, who, x + chip_w + 8, y + 2, Color.WHITE)
	var rx := x + chip_w + 16 + hf.width(who)
	var role := sel.role
	var role_label := sel.role_label()
	if role_label != "":
		var rc := MUTED
		match role:
			PlaySelector.Role.OFFENSE, PlaySelector.Role.KICKING, PlaySelector.Role.PAT: rc = GOOD
			PlaySelector.Role.DEFENSE, PlaySelector.Role.RECEIVING: rc = BAD
		g.text(hf, role_label, rx, y + 2, rc)
	# The defense sees which personnel the offense sent out (but not the formation or play).
	var shown := game.shown_offense_unit()
	if role == PlaySelector.Role.DEFENSE and shown != "" and not cpu:
		var pers := "OFFENSE: " + shown
		var px2 := rx + hf.width(role_label) + 14
		g.rect(px2, y, hf.width(pers) + 12, 18, Color8(250, 189, 22, 46))
		g.text(hf, pers, px2 + 6, y + 2, ACCENT)
	var tabs := sel.tabs()
	if cpu:
		pass   # the CPU's browsing isn't shown (its call stays hidden like a human's)
	elif sel.in_formation() and not sel.is_locked():
		KeyHint.draw_right(g, hf, sel.formation_name().to_upper() + "      " + Controls.tab_cap(player) + " back", x + w, y + 2, ACCENT)
	elif not sel.is_passive() and tabs.size() > 1 and not sel.is_locked():
		var tx := x + w
		for i in range(tabs.size() - 1, -1, -1):
			tx -= hf.width(tabs[i])
			g.text(hf, tabs[i], tx, y + 2, ACCENT if i == sel.tab else MUTED)
			tx -= 14
		KeyHint.draw_right(g, hf, Controls.tab_cap(player), tx + 4, y + 2, MUTED)
	if game.presnap != null and not game.clock.game_over:
		_draw_presnap_panel(g, player, x, w)
		return
	if game.lineup and not game.clock.game_over:
		var off_side: bool = player == (Controls.P1 if game.player_ball else Controls.P2)
		var title := "NO HUDDLE" if game.no_huddle else ("BREAKING THE HUDDLE" if off_side else "LINING UP")
		var sub := "Hurrying to the line - the ball will be snapped quickly." if game.no_huddle \
				else ("Getting set. Motions and audibles once everyone is on the line." if off_side else "Matching the offense's formation.")
		_message_box(g, x, Layout.cards_y(), w, Layout.CARD_H, title, sub, ACCENT)
		return
	# Cards area
	var cy := Layout.cards_y()
	var area_h := float(Layout.CARD_H)
	var clock := game.clock
	if clock.game_over:
		_message_box(g, x, cy, w, area_h, "FINAL", (Controls.continue_cap() + " back to franchise" if Session.franchise_game else Controls.quit_cap() + " twice for a new game") + "      " + Controls.box_cap() + " box score", Color.WHITE)
	elif clock.quarter_transition:
		var t := "TWO-MINUTE WARNING" if clock.two_min_transition else "END OF " + clock.quarter_str().to_upper()
		_message_box(g, x, cy, w, area_h, t, "Press " + Controls.continue_cap() + " to continue", ACCENT)
	elif role == PlaySelector.Role.WAITING:
		_message_box(g, x, cy, w, area_h, "WAITING", "Nothing to call on this play.", MUTED)
	elif role == PlaySelector.Role.NONE:
		_message_box(g, x, cy, w, area_h, "", "", MUTED)
	elif cpu:
		_message_box(g, x, cy, w, area_h, "CALL IS IN" if sel.is_locked() else "CPU COACH", _cpu_status(sel), GOOD if sel.is_locked() else ACCENT)
	elif sel.is_locked():
		_message_box(g, x, cy, w, area_h, "CALL LOCKED IN", "Hidden until the snap.     " + Controls.tab_cap(player) + " change it", GOOD)
	else:
		var opts := sel.visible_options()
		for i in 3:
			if opts[i] != null:
				var label: String = Controls.PAD_PICK_LABEL[i] if Controls.has_pad(player) else Controls.OPTION_LABEL[player][i]
				_draw_card(g, opts[i], Layout.card_x(player, i), cy, label)
	# Status row
	var sy := cy + area_h + 6
	if cpu:
		pass
	elif not sel.is_passive() and not sel.is_locked() and not clock.quarter_transition and not clock.game_over:
		var hint := Controls.picks_cap(player) + " pick       " + Controls.prev_cap(player) + Controls.next_cap(player) \
				+ " page %d/%d" % [sel.page + 1, sel.page_count()]
		KeyHint.draw(g, hf, hint, x, sy, MUTED)
	elif sel.is_locked():
		g.text(hf, "Ready. Waiting for the other player...", x, sy, GOOD)
	var timeouts := game.player_timeouts if player == Controls.P1 else game.cpu_timeouts
	var to := "timeouts (%d)" % timeouts if cpu else Controls.timeout_cap(player) + " timeout (%d)" % timeouts
	if player == Controls.P1 and not clock.game_over:
		to = ("" if Controls.any_pad() else "[C] booth      ") + Controls.sim_cap() + " supersim      " + to
	KeyHint.draw_right(g, hf, to, x + w, sy, MUTED)


# ---------------------------------------------------------------- pre-snap

## Snap clock and the latest shifts / motions, across the top of the field.
func _draw_presnap_overlay(g: Gfx) -> void:
	var ps: Presnap = game.presnap
	var cx := Layout.WIDTH / 2.0
	var y := float(Layout.FIELD_Y) + 8
	var f := Fonts.playname
	var human_snap: bool = not ps.offense_cpu()
	var pc_s: float = game.clock.play_clock / float(GameClock.UNITS_PER_SECOND)
	var label := ("PLAY CLOCK   %d" % ceili(pc_s)) if human_snap else "PRE-SNAP   %.1f" % maxf(0.0, ps.ms_left / 1000.0)
	var bw := 260.0
	g.rrect(cx - bw / 2.0, y, bw, 30, 8, Color(0, 0, 0, 0.6))
	var frac: float = clampf(pc_s / 20.0, 0, 1) if human_snap else clampf(ps.ms_left / Presnap.DURATION_MS, 0, 1)
	g.rect(cx - bw / 2.0 + 6, y + 25, (bw - 12) * frac, 3, Color8(240, 80, 70) if human_snap and pc_s < 5.0 else ACCENT)
	g.text_centered(f, label, cx, y + 4, Color.WHITE)
	var ly := y + 38
	for l in ps.log:
		var a := clampf(l.left / 600.0, 0.0, 1.0)
		var tw := Fonts.runpass.width(l.text) + 20
		g.rrect(cx - tw / 2.0, ly, tw, 24, 6, Color(0, 0, 0, 0.6 * a))
		g.text_centered(Fonts.runpass, l.text, cx, ly + 5, Gfx.with_alpha(l.color, a))
		ly += 28


## A player's panel during the pre-snap phase: three adjustment cards (or the audibles).
func _draw_presnap_panel(g: Gfx, player: int, x: float, w: float) -> void:
	var ps: Presnap = game.presnap
	var offense: bool = player == (Controls.P1 if game.player_ball else Controls.P2)
	var cy := Layout.cards_y()
	var cpu := game.is_cpu_controlled(player)
	var hf := Fonts.stat_header
	if cpu:
		var what := ""
		if offense:
			what = Adjust.label(ps.motion) + ("     AUDIBLE called" if ps.audibled else "")
		else:
			what = "Line: %s     LBs: %s     DBs: %s" % [Adjust.label(ps.dl), Adjust.label(ps.lb), Adjust.label(ps.db)]
		_message_box(g, x, cy, w, Layout.CARD_H, "CPU COACH - PRE-SNAP", what, ACCENT)
		return
	if offense and ps.audible_open:
		for i in 3:
			if i < ps.audibles.size():
				_draw_card(g, Option.of_off_play(ps.audibles[i]), Layout.card_x(player, i), cy, _pick_label(player, i))
		KeyHint.draw(g, hf, "AUDIBLE: pick a play      " + Controls.tab_cap(player) + " cancel", x, cy + Layout.CARD_H + 6, ACCENT)
		return
	var cards: Array
	if offense:
		cards = [["MOTION", Adjust.label(ps.motion), Adjust.help(ps.motion), ps.motion != "NONE"],
				["AUDIBLE", "Called" if ps.audibled else "Change the play", "Same formation: a run, a quick pass or a shot" if not ps.audibled else "The defense only sees that you changed it", ps.audibled],
				["SNAP", "Hike it", "Snap before the defense finishes adjusting", false]]
	else:
		var dl_txt: String = Adjust.label(ps.dl) + ("  +  " + Adjust.label(ps.stunt) if ps.stunt != "NONE" else "")
		var dl_help: String = Adjust.help(ps.stunt) if ps.stunt != "NONE" else Adjust.help(ps.dl)
		cards = [["D-LINE", dl_txt, dl_help, ps.dl != "NORMAL" or ps.stunt != "NONE"],
				["LINEBACKERS", Adjust.label(ps.lb), Adjust.help(ps.lb), ps.lb != "NORMAL"],
				["SECONDARY", Adjust.label(ps.db), Adjust.help(ps.db), ps.db != "NORMAL"]]
	for i in 3:
		var c: Array = cards[i]
		var cx := Layout.card_x(player, i)
		var cw := float(Layout.CARD_W)
		var ch := float(Layout.CARD_H)
		g.rrect(cx, cy, cw, ch, 8, CARD_BG)
		if c[3]:
			g.rrect(cx, cy, cw, 4, 2, ACCENT)
		KeyHint.cap(g, Fonts.playname, _pick_label_cap(player, i), cx + 10, cy + 12)
		g.text(hf, c[0], cx + 46, cy + 16, MUTED)
		g.text(Fonts.menu, c[1], cx + 12, cy + 52, ACCENT if c[3] else Color.WHITE)
		var lines := Gfx.wrap(Fonts.small, c[2], cw - 24)
		var ly := cy + 90
		for l in lines.slice(0, 3):
			g.text(Fonts.small, l, cx + 12, ly, Color8(200, 204, 214))
			ly += Fonts.small.height() + 2
		if i == 0 or not offense:
			g.text_right(Fonts.small, "press again to change", cx + cw - 10, cy + ch - 18, MUTED)
	var sy := cy + Layout.CARD_H + 6
	if offense:
		var read := ps.motion_read()
		if read != "":
			g.text(hf, "MOTION READ:  " + read, x, sy, GOOD)
		else:
			g.text(hf, "Motion shows you man or zone before the snap.", x, sy, MUTED)
	else:
		var f: OffFormation = ps.off_play().formation
		g.text(hf, "OFFENSE LINED UP:  %s  (%s personnel)" % [f.name.to_upper(), f.personnel.code()], x, sy, ACCENT)
		if player == Controls.P1:
			KeyHint.draw_right(g, hf, ("[RB]" if Controls.has_pad(player) else "[V]") + " line stunt", x + w, sy, MUTED)


func _pick_label(player: int, i: int) -> String:
	return Controls.PAD_PICK_LABEL[i] if Controls.has_pad(player) else Controls.OPTION_LABEL[player][i]


func _pick_label_cap(player: int, i: int) -> String:
	return Controls.PAD_PICK_LABEL[i] if Controls.has_pad(player) else Controls.OPTION_LABEL[player][i]


## What the CPU coach is doing, as shown on its panel.
func _cpu_status(sel: PlaySelector) -> String:
	match sel.role:
		PlaySelector.Role.OFFENSE:
			if sel.is_locked(): return "Waiting for your defensive call..."
			if sel.in_formation(): return "Sending out " + sel.shown_unit().to_lower() + "..."
			return "Looking at the call sheet..."
		PlaySelector.Role.DEFENSE:
			if sel.is_locked(): return "Waiting for your play call..."
			var unit := game.shown_offense_unit()
			return "Waiting to see your personnel..." if unit == "" else "Reading your " + unit.to_lower() + "..."
		PlaySelector.Role.KICKING, PlaySelector.Role.RECEIVING, PlaySelector.Role.PAT:
			return "Ready." if sel.is_locked() else "Deciding..."
	return ""


func _message_box(g: Gfx, x: float, y: float, w: float, h: float, title: String, sub: String, c: Color) -> void:
	g.rrect(x, y, w, h, 8, CARD_BG)
	if title != "":
		g.text_centered(Fonts.title, title, x + w / 2.0, y + h / 2.0 - Fonts.title.height() + 4, c)
	if sub != "":
		KeyHint.draw_centered(g, Fonts.runpass, sub, x + w / 2.0, y + h / 2.0 + 14, MUTED)


func _draw_card(g: Gfx, o: Option, x: float, y: float, key: String) -> void:
	var w := float(Layout.CARD_W)
	var img_h := float(Layout.CARD_IMG_H)
	var label_h := float(Layout.CARD_LABEL_H)
	var sf := Fonts.small
	match o.kind:
		Option.Kind.OFF_FORMATION:
			var art_h := img_h - 18
			PlayArt.draw_formation(g, o.off_formation, x, y, w, art_h)
			g.rect(x, y + art_h, w, img_h - art_h, Color8(16, 18, 24))
			g.text(sf, "%s   -   %d plays" % [o.off_formation.personnel.describe(), o.off_formation.plays.size()], x + 6, y + art_h + 3, MUTED)
		Option.Kind.OFF_PLAY:
			var art_h := img_h - 30
			PlayArt.draw_play(g, o.off_play, x, y, w, art_h)
			g.rect(x, y + art_h, w, img_h - art_h, Color8(16, 18, 24))
			var ty := y + art_h + 3
			g.text(sf, o.off_play.formation.name + "  -  " + o.off_play.formation.personnel.code() + " pers", x + 6, ty, MUTED)
			_draw_matchup_hint(g, o.off_play.concept, x + 6, ty + sf.height() + 1, w - 12)
		Option.Kind.DEF_FORMATION:
			var art_h := img_h - 18
			PlayArt.draw_def_front(g, o.def_formation.pkg, x, y, w, art_h)
			g.rect(x, y + art_h, w, img_h - art_h, Color8(16, 18, 24))
			var pk := o.def_formation.pkg
			g.text(sf, "%d DL, %d LB, %d DB   -   %d calls" % [pk.dl, pk.lb, pk.db, o.def_formation.plays.size()], x + 6, y + art_h + 3, MUTED)
		Option.Kind.DEF_PLAY:
			PlayArt.draw_def_play(g, o.def_play, x, y, w, img_h)
			# What it's good/bad against, over the bottom of the diagram.
			var lines := Gfx.wrap(sf, o.hint, w - 10)
			var n := mini(2, lines.size())
			var lh := sf.height()
			g.rect(x, y + img_h - n * lh - 6, w, n * lh + 6, Color8(0, 0, 0, 190))
			for i in n:
				g.text(sf, lines[i], x + 5, y + img_h - (n - i) * lh - 3, Color8(225, 225, 225))
		_:
			# Text card: the name is on the label bar, so the body explains the option.
			g.rect(x, y, w, img_h, CARD_BG)
			var f := Fonts.runpass
			var body := o.hint
			var lines := Gfx.wrap(f, body, w - 24)
			var n := mini(4, lines.size())
			var lh := f.height() + 3
			var ty := y + (img_h - n * lh) / 2.0 + 6
			for i in n:
				g.text_centered(f, lines[i], x + w / 2.0, ty + i * lh, Color8(215, 215, 215))
	# Label bar: type chip + name
	var by := y + img_h
	var hf := Fonts.stat_header
	g.rect(x, by, w, label_h, Color.BLACK)
	var chip_w := hf.width(o.tag) + 10
	g.rect(x + 5, by + 6, chip_w, label_h - 12, _chip_color(o.tag))
	g.text(hf, o.tag, x + 10, by + (label_h - hf.height()) / 2.0, Color.WHITE)
	# Long names step down a font size before being shortened (with an ellipsis).
	var max_w := w - chip_w - 18
	var nf := Fonts.playname if Fonts.playname.width(o.name) <= max_w else Fonts.runpass
	var name := o.name
	if nf.width(name) > max_w:
		while nf.width(name + "...") > max_w and name.length() > 3:
			name = name.substr(0, name.length() - 1).strip_edges()
		name += "..."
	g.text(nf, name, x + chip_w + 12, by + (label_h - nf.height()) / 2.0, Color.WHITE)
	if o.coach != "":
		_draw_coach_note(g, o, x, y, w, img_h + label_h)
	KeyHint.cap(g, Fonts.runpass, key, x + 5, y + 7)


const COACH_GOLD := Color8(255, 208, 72)


## A suggested call: gold frame and a COACH tag (no explanation; the pick speaks for itself).
func _draw_coach_note(g: Gfx, o: Option, x: float, y: float, w: float, h: float) -> void:
	var t := 2.0
	g.rect(x, y, w, t, COACH_GOLD)
	g.rect(x, y + h - t, w, t, COACH_GOLD)
	g.rect(x, y, t, h, COACH_GOLD)
	g.rect(x + w - t, y, t, h, COACH_GOLD)
	var hf := Fonts.stat_header
	var tag := "COACH"
	var tw := hf.width(tag) + 12
	g.rect(x + w - tw - 6, y + 8, tw, 16, COACH_GOLD)
	g.text(hf, tag, x + w - tw, y + 8 + (16 - hf.height()) / 2.0, Color8(20, 20, 24))


## Which coverages this concept beats (green) and which shut it down (red).
func _draw_matchup_hint(g: Gfx, concept: String, x: float, y: float, max_w: float) -> void:
	if not _hint_cache.has(concept):
		var beats := []
		var loses := []
		for d in DefensiveCall.all():
			if d.is_special_teams():
				continue
			var e := Matchup.edge_of(concept, d)
			if e <= -2: beats.append(d)
			if e >= 2: loses.append(d)
		beats.sort_custom(func(a, b): return Matchup.edge_of(concept, a) < Matchup.edge_of(concept, b))
		loses.sort_custom(func(a, b): return Matchup.edge_of(concept, a) > Matchup.edge_of(concept, b))
		_hint_cache[concept] = ["" if beats.is_empty() else "+ " + _names(beats, 2), "" if loses.is_empty() else "- " + _names(loses, 1)]
	var hint: Array = _hint_cache[concept]
	var sf := Fonts.small
	var cx := x
	if hint[0] != "":
		g.text(sf, hint[0], cx, y, GOOD)
		cx += sf.width(hint[0]) + 10
	if hint[1] != "" and cx + sf.width(hint[1]) <= x + max_w:
		g.text(sf, hint[1], cx, y, BAD)
	if hint[0] == "" and hint[1] == "":
		g.text(sf, "Balanced vs all looks", cx, y, MUTED)


static func _names(calls: Array, mx: int) -> String:
	var parts := PackedStringArray()
	for i in mini(mx, calls.size()):
		parts.append(calls[i].short_name())
	return ", ".join(parts)


static func _chip_color(tag: String) -> Color:
	if (tag.length() == 2 and tag.is_valid_int()) or (tag.length() == 5 and tag[1] == "-" and tag[3] == "-"):
		return Color8(70, 90, 120)       # personnel / defensive front
	match tag:
		"RUN", "BLITZ": return RUN_RED
		"PASS": return PASS_BLUE
		"PA": return Color8(120, 70, 170)
		"SCREEN": return Color8(20, 130, 140)
		"ZONE": return Color8(40, 120, 90)
		"MAN": return Color8(140, 60, 160)
		"FAKE": return Color8(200, 110, 20)
	return Color8(90, 90, 90)


# ---------------------------------------------------------------- play-by-play and leaders

func _draw_play_by_play(g: Gfx) -> void:
	var x := float(Layout.CONTENT_X)
	var y := float(Layout.info_y)
	var w := float(Layout.PBP_W)
	var h := float(Layout.INFO_H)
	var hf := Fonts.stat_header
	g.rrect(x, y, w, h, 8, PANEL_BG)
	g.text(hf, "PLAY-BY-PLAY", x + 12, y + 8, ACCENT)
	g.text_right(hf, game.field_pos, x + w - 12, y + 8, MUTED)
	var ty := y + 28
	if game.last_call_summary != "":
		var f := Fonts.runpass
		g.text(f, game.last_call_summary, x + 12, ty, Color8(150, 190, 255))
		ty += f.height() + 3
		var mu := game.last_matchup
		if (mu.note != "" or mu.talent_note != "") and not _live_view():
			var nx := x + 12
			if mu.note != "":
				g.text(f, mu.note, nx, ty, GOOD if mu.edge < 0 else BAD)
				nx += f.width(mu.note) + 28
			if mu.talent_note != "":
				g.text(f, mu.talent_note, nx, ty, GOOD if mu.talent > 0 else BAD)
			ty += f.height() + 3
	var pf := Fonts.pbp
	var line_h := pf.height() + 2
	var max_lines := int((y + h - 6 - ty) / line_h)
	var msg := game.message
	if game.lineup:
		msg = ("No huddle! " if game.no_huddle else "") + "The units are lining up..."
	elif game.presnap != null:
		msg = "Pre-snap: the offense can motion, audible or snap; the defense can shift its line, linebackers and secondary."
	elif game.animating():
		msg = "Ball is snapped...        " + Controls.continue_cap().replace("[", "").replace("]", "") + " to skip"
	var lines := Gfx.wrap(pf, msg, w - 24)
	# If it's too long, show the end (the latest part of the play).
	for i in range(maxi(0, lines.size() - max_lines), lines.size()):
		g.text(pf, lines[i], x + 12, ty, Color.WHITE)
		ty += line_h


func _draw_leaders(g: Gfx) -> void:
	var x := float(Layout.LEADERS_X)
	var y := float(Layout.info_y)
	var w := float(Layout.LEADERS_W)
	var hf := Fonts.stat_header
	g.rrect(x, y, w, Layout.INFO_H, 8, PANEL_BG)
	g.text(hf, "GAME LEADERS", x + 12, y + 8, ACCENT)
	KeyHint.draw_right(g, hf, Controls.box_cap() + " box score", x + w - 12, y + 8, MUTED)
	var p := game.player_roster
	var c := game.cpu_roster
	# While a play is being shown, keep the leaders from before the snap (no spoilers).
	if not game.animating() or _leaders.is_empty():
		_leaders = [_pass_line(p), _pass_line(c), _rush_line(p.rush_leader()), _rush_line(c.rush_leader()),
				_rec_line(p.receiving_leader()), _rec_line(c.receiving_leader()), _tackle_line(p.tackle_leader()), _tackle_line(c.tackle_leader())]
	var l := _leaders
	var col_w := (w - 24) / 2.0
	var top := y + 28
	var yy := _leader_group(g, "PASSING", x + 12, top, col_w, l[0], l[1])
	_leader_group(g, "RUSHING", x + 12, yy, col_w, l[2], l[3])
	yy = _leader_group(g, "RECEIVING", x + 12 + col_w + 8, top, col_w, l[4], l[5])
	_leader_group(g, "TACKLES", x + 12 + col_w + 8, yy, col_w, l[6], l[7])


func _leader_group(g: Gfx, title: String, x: float, y: float, w: float, p1: String, p2: String) -> float:
	var sf := Fonts.small
	g.text(sf, title, x, y, MUTED)
	y += sf.height() + 2
	y = _leader_row(g, game.player_team, p1, x, y, w)
	y = _leader_row(g, game.cpu_team, p2, x, y, w)
	return y + 6


func _leader_row(g: Gfx, team: Team, line: String, x: float, y: float, w: float) -> float:
	var sf := Fonts.small
	var chip_w := 32.0
	g.rect(x, y, chip_w, 15, team.primary)
	g.text(sf, team.abbr, x + (chip_w - sf.width(team.abbr)) / 2.0, y + (15 - sf.height()) / 2.0, Color.WHITE)
	var text := "-" if line == "" else line
	while sf.width(text) > w - chip_w - 8 and text.length() > 4:
		text = text.substr(0, text.length() - 1)
	g.text(sf, text, x + chip_w + 6, y + (15 - sf.height()) / 2.0, MUTED if line == "" else Color.WHITE)
	return y + 17


static func _short_name(n: String) -> String:
	var sp := n.find(" ")
	return n[0] + ". " + n.substr(sp + 1) if sp > 0 else n


static func _pass_line(r: Roster) -> String:
	var qb := r.qb(1)
	if qb == null or (qb.attempts == 0 and qb.sacks_taken == 0):
		return ""
	return "%s  %d/%d, %d yds, %d TD, %d INT" % [_short_name(qb.name), qb.completions, qb.attempts, qb.pass_yds, qb.pass_tds, qb.ints_thrown]


static func _rush_line(p: Player) -> String:
	if p == null: return ""
	return "%s  %d car, %d yds, %d TD" % [_short_name(p.name), p.rush_att, p.rush_yds, p.rush_tds]


static func _rec_line(p: Player) -> String:
	if p == null: return ""
	return "%s  %d rec, %d yds, %d TD" % [_short_name(p.name), p.catches, p.rec_yds, p.rec_tds]


static func _tackle_line(p: Player) -> String:
	if p == null: return ""
	return "%s  %d tkl, %s sck" % [_short_name(p.name), p.total_tackles(), _fmt_sacks(p.sacks)]


static func _fmt_sacks(s: float) -> String:
	return str(int(s)) if s == floor(s) else str(s)


# ---------------------------------------------------------------- alerts

func _draw_alerts(g: Gfx) -> void:
	var f := Fonts.message
	var gap := 6.0
	var total := 0.0
	for a in game.alerts:
		total += f.height() + 12 + gap
	var offset := -total / 2.0 + gap / 2.0
	var cx := Layout.field_center_x()
	var cy := Layout.field_center_y()
	for a in game.alerts:
		var mh := f.height() + 12
		var y := cy + offset + mh / 2.0
		var alpha: float = clampf(a.left / Game.ALERT_MS, 0, 1)
		# Alerts pop in: a quick fade/grow over the first 150 ms.
		var age: float = Game.ALERT_MS - a.left
		var pop := minf(1.0, age / 150.0)
		alpha *= pop
		var sc := 0.82 + 0.18 * pop
		g.push()
		g.translate(cx, y)
		g.scale(sc, sc)
		var tw := f.width(a.text)
		g.rrect(-tw / 2.0 - 18, -f.height() / 2.0 - 6, tw + 36, f.height() + 12, 8, Color(0, 0, 0, 0.85 * alpha))
		var c: Color = a.color
		g.text(f, a.text, -tw / 2.0, -f.height() / 2.0, Color(c.r, c.g, c.b, alpha))
		g.pop()
		offset += mh + gap


# ---------------------------------------------------------------- banners and overlays

## Quarter-end / halftime / two-minute banners and the final score card, over the field.
func _draw_banners(g: Gfx) -> void:
	_draw_penalty(g)
	var c := game.clock
	if c.game_over:
		_draw_final_card(g)
		return
	if not c.quarter_transition:
		return
	var title: String
	if c.two_min_transition:
		title = "TWO-MINUTE WARNING"
	else:
		match c.quarter:
			1: title = "END OF 1ST QUARTER"
			2: title = "HALFTIME"
			3: title = "END OF 3RD QUARTER"
			4: title = "END OF REGULATION" if game.player_score == game.cpu_score else "END OF 4TH QUARTER"
			_: title = "END OF OVERTIME"
	var h := 172.0
	var y := Layout.field_center_y() - h / 2.0
	_banner(g, y, h)
	var cx := Layout.WIDTH / 2.0
	g.text_centered(Fonts.banner, title, cx, y + 18, Color.WHITE)
	g.text_centered(Fonts.menu, _score_line(), cx, y + 18 + Fonts.banner.height() + 4, ACCENT)
	KeyHint.draw_centered(g, Fonts.stat_header, "Press " + Controls.continue_cap() + " to continue", cx, y + h - 26, MUTED)


func _draw_final_card(g: Gfx) -> void:
	var h := 272.0
	var y := Layout.field_center_y() - h / 2.0
	_banner(g, y, h)
	var cx := Layout.WIDTH / 2.0
	g.text_centered(Fonts.banner, "FINAL / OT" if game.clock.quarter >= 5 else "FINAL", cx, y + 14, Color.WHITE)
	var row_y := y + 30 + Fonts.banner.height()
	var logo_h := 70.0
	_logo_fit(g, Session.away_team, cx - 330, row_y, 150, logo_h)
	_logo_fit(g, Session.home_team, cx + 180, row_y, 150, logo_h)
	g.text_centered(Fonts.banner, str(game.away_score()), cx - 110, row_y + 2, Color.WHITE)
	g.text_centered(Fonts.banner, str(game.home_score()), cx + 110, row_y + 2, Color.WHITE)
	g.text_centered(Fonts.menu, "-", cx, row_y + 20, MUTED)
	var p1 := game.player_score
	var p2 := game.cpu_score
	var result := "TIE GAME"
	var rc := ACCENT
	if p1 != p2:
		var winner := game.player_team if p1 > p2 else game.cpu_team
		var who := ("YOU" if p1 > p2 else "CPU") if Session.vs_cpu else "PLAYER %d" % (1 if p1 > p2 else 2)
		result = winner.name.to_upper() + " WIN  (" + who + ")"
		rc = Gfx.lift_dark(winner.primary)
	g.text_centered(Fonts.menu, result, cx, row_y + logo_h + 12, rc)
	var again := (Controls.continue_cap() + " back to franchise") if Session.franchise_game else (Controls.quit_cap() + " twice: new game")
	KeyHint.draw_centered(g, Fonts.stat_header, again + "        " + Controls.box_cap() + " box score", cx, y + h - 24, MUTED)


func _logo_fit(g: Gfx, team: Team, x: float, y: float, w: float, h: float) -> void:
	var logo := team.logo()
	var s := minf(w / logo.get_width(), h / logo.get_height())
	var lw := logo.get_width() * s
	var lh := logo.get_height() * s
	g.image(logo, x + (w - lw) / 2.0, y + (h - lh) / 2.0, lw, lh)


func _banner(g: Gfx, y: float, h: float) -> void:
	var x := Layout.CONTENT_X - 12.0
	var w := Layout.CONTENT_W + 24.0
	g.rect(x, y, w, h, Color(0, 0, 0, 0.93))
	g.rect(x, y, w, 3, ACCENT)
	g.rect(x, y + h - 3, w, 3, ACCENT)


func _score_line() -> String:
	return "%s  %d      %s  %d" % [Session.away_team.abbr, game.away_score(), Session.home_team.abbr, game.home_score()]


func _draw_quit_prompt(g: Gfx) -> void:
	var text := "Press " + Controls.quit_cap() + " again to quit " + ("(game stays unplayed)" if Session.franchise_game else "to team select")
	var f := Fonts.menu
	var w := KeyHint.width(f, text) + 60
	var h := f.height() + 30
	var x := (Layout.WIDTH - w) / 2.0
	var y := Layout.field_center_y() - h / 2.0
	g.rrect(x, y, w, h, 10, Color8(0, 0, 0, 220))
	KeyHint.draw_centered(g, f, text, Layout.WIDTH / 2.0, y + 15, Color.WHITE)


func _draw_debug(g: Gfx) -> void:
	var p1 := game.selector(Controls.P1)
	var p2 := game.selector(Controls.P2)
	var c := game.clock
	var lines := [
		"FPS %d   fumble%% %d   pads %s" % [Engine.get_frames_per_second(), game.fumble_changer, str(Input.get_connected_joypads())],
		"clock running %s   play clock %d" % [c.running, int(c.play_clock / 60.0)],
		"player L/R %s/%s   return P/C %s/%s" % [Session.player_left, Session.player_right, Session.player_return, Session.cpu_return],
		"ball P1/P2 %s/%s   kickoff %s   PAT %s   filter %s" % [game.player_ball, game.cpu_ball, game.trigger_kickoff, game.pat, game.play_filter],
		"P1 %s%s   P2 %s%s   D %s   edge %d   yl %d" % [p1.role_label(), " locked" if p1.is_locked() else "", p2.role_label(),
			" locked" if p2.is_locked() else "", game.defense_call.display_name if game.defense_call else "-", game.last_matchup.edge, game.yardline],
		"dev keys: F6 ball@99  F8 0:01  F9 fumbles  F10 -20s  F11 fullscreen",
	]
	var f := Fonts.runpass
	var lh := f.height() + 2
	g.rect(8, 8, 660, lh * lines.size() + 12, Color8(0, 0, 0, 210))
	for i in lines.size():
		g.text(f, lines[i], 14, 14 + i * lh, Color.GREEN)


# ---------------------------------------------------------------- box score

func _draw_box_score(g: Gfx) -> void:
	g.rect(0, 0, Layout.WIDTH, Layout.height + 400, Color.BLACK)
	var col1 := 250.0
	var col2 := 980.0
	var p := game.player_roster
	var c := game.cpu_roster
	var y := 110.0 + stat_y
	var sections := [
		["PASSING", ["C/ATT", "YDS", "TD", "INT", "SACKS"], [0, 72, 134, 186, 245], "_rows_passing"],
		["RECEIVING", ["REC", "YDS", "TD", "LONG", "TGTS"], [0, 62, 114, 176, 240], "_rows_receiving"],
		["RUSHING", ["CAR", "YDS", "TD", "LONG", "YPC"], [0, 62, 114, 176, 240], "_rows_rushing"],
		["DEFENSE", ["TOT", "SOLO", "SACKS", "TFL"], [0, 62, 114, 186], "_rows_defense"],
		["INTERCEPTIONS", ["INT", "YDS", "TD"], [0, 62, 114], "_rows_ints"],
		["KICKING", ["FG", "PCT", "LONG", "XP", "PTS"], [0, 72, 134, 186, 245], "_rows_kicking"],
		["PUNTING", ["NO", "YDS", "AVG", "TB", "IN 20", "LONG"], [0, 72, 134, 186, 245, 310], "_rows_punting"],
		["KICK RETURNS", ["NO", "YDS", "AVG", "LONG", "TD"], [0, 62, 114, 176, 240], "_rows_kr"],
		["PUNT RETURNS", ["NO", "YDS", "AVG", "LONG", "TD"], [0, 62, 114, 176, 240], "_rows_pr"],
	]
	for sec in sections:
		var left: Array = call(sec[3], p)
		var right: Array = call(sec[3], c)
		_draw_stat_block(g, sec[0], sec[1], sec[2], left, col1, y)
		_draw_stat_block(g, sec[0], sec[1], sec[2], right, col2, y)
		# Next section: below the taller of the two columns (at least one row tall).
		y += maxi(1, maxi(left.size(), right.size())) * 20 + 56
	# Fixed header on top of the scrolling content.
	g.rect(0, 0, Layout.WIDTH, 56, Color.BLACK)
	g.rect(0, 56, Layout.WIDTH, 1, Color(1, 1, 1, 40 / 255.0))
	var pn := Fonts.playname
	var l1 := "YOU" if Session.vs_cpu else "P1"
	var l2 := "CPU" if Session.vs_cpu else "P2"
	g.text(pn, "%s (%s)  %d" % [game.player_team.name.to_upper(), l1, game.player_score], col1 - 200, 16, Color.WHITE)
	g.text(pn, "%s (%s)  %d" % [game.cpu_team.name.to_upper(), l2, game.cpu_score], col2 - 200, 16, Color.WHITE)
	var scroll := "[DPAD-UD] scroll" if Controls.any_pad() else "[UP][DOWN] scroll"
	KeyHint.draw_right(g, Fonts.stat_header, Controls.box_cap() + " close      " + scroll, Layout.WIDTH - 24, 22, MUTED)


## rows: [[name, v1, v2, ...], ...]
func _draw_stat_block(g: Gfx, title: String, headers: Array, cols: Array, rows: Array, x: float, y: float) -> void:
	var f := Fonts.runpass
	g.text(Fonts.stat_header, title, x - 200, y - 22, ACCENT)
	for i in headers.size():
		g.text(f, headers[i], x + cols[i], y - 20, Color.WHITE)
	for r in rows.size():
		var row: Array = rows[r]
		var ry := y + r * 20
		g.text(f, row[0], x - 200, ry, Color.WHITE)
		for i in range(1, row.size()):
			g.text(f, str(row[i]), x + cols[i - 1], ry, Color.WHITE)


static func _one_decimal(num: int, den: int) -> String:
	if den == 0:
		return "0.0"
	return "%.1f" % (round(float(num) / den * 10.0) / 10.0)


func _rows_passing(r: Roster) -> Array:
	var q := r.qb(1)
	return [[q.name, "%d/%d" % [q.completions, q.attempts], q.pass_yds, q.pass_tds, q.ints_thrown, "%d-%d" % [q.sacks_taken, q.sack_yds_lost]]]


func _rows_receiving(r: Roster) -> Array:
	var out := []
	for p in r.receivers():
		out.append([p.name, p.catches, p.rec_yds, p.rec_tds, p.longest_catch, p.targets])
	return out


func _rows_rushing(r: Roster) -> Array:
	var out := []
	for p in r.rushers():
		out.append([p.name, p.rush_att, p.rush_yds, p.rush_tds, p.longest_rush, "%.1f" % p.yards_per_carry()])
	return out


func _rows_defense(r: Roster) -> Array:
	var out := []
	for p in r.tacklers():
		out.append([p.name, p.total_tackles(), p.solo_tackles, _fmt_sacks(p.sacks), p.tfls])
	return out


func _rows_ints(r: Roster) -> Array:
	var out := []
	for p in r.pickers():
		out.append([p.name, p.ints, p.int_return_yds, p.pick_six])
	return out


func _rows_kicking(r: Roster) -> Array:
	var k := r.k
	return [[k.name, "%d/%d" % [k.fg_made, k.fg_att], _one_decimal(k.fg_made * 100, k.fg_att), k.long_fg, "%d/%d" % [k.xp_made, k.xp_att], k.kicker_pts()]]


func _rows_punting(r: Roster) -> Array:
	var p := r.p
	return [[p.name, p.punts, p.punt_yds, _one_decimal(p.punt_yds, p.punts), p.punt_tb, p.punt_in20, p.longest_punt]]


func _rows_kr(r: Roster) -> Array:
	var out := []
	for p in r.kick_returners():
		out.append([p.name, p.kr_att, p.kr_yds, _one_decimal(p.kr_yds, p.kr_att), p.kr_long, p.kr_td])
	return out


func _rows_pr(r: Roster) -> Array:
	var out := []
	for p in r.punt_returners():
		out.append([p.name, p.pr_att, p.pr_yds, _one_decimal(p.pr_yds, p.pr_att), p.pr_long, p.pr_td])
	return out


# ================================================================ supersim

func _sim_items() -> Array:
	var out := [["TO THE NEXT KEY MOMENT", "key"], ["TO THE END OF THE QUARTER", "quarter"]]
	if game.clock.quarter <= 2:
		out.append(["TO HALFTIME", "half"])
	out.append(["TO THE END OF THE GAME", "game"])
	return out


func _sim_menu_command(cmd: Dictionary) -> void:
	var items := _sim_items()
	var dir: String = cmd.get("dir", "")
	if cmd.a == "QUIT" or cmd.a == "SIM" or (cmd.a == "PICK" and cmd.i == 2):
		_sim_menu = false
	elif Controls.nav(cmd) == "up":
		_sim_sel = wrapi(_sim_sel - 1, 0, items.size())
	elif Controls.nav(cmd) == "down":
		_sim_sel = wrapi(_sim_sel + 1, 0, items.size())
	elif cmd.a == "CONTINUE" or (cmd.a == "PICK" and cmd.i == 0):
		_sim_menu = false
		game.start_supersim(items[_sim_sel][1])


func _sim_label() -> String:
	match game.supersim:
		"key": return "SIMMING UNTIL THE NEXT KEY MOMENT..."
		"quarter": return "SIMMING TO THE END OF THE QUARTER..."
		"half": return "SIMMING TO HALFTIME..."
		"game": return "SIMMING TO THE END OF THE GAME..."
	return ""


## x on the field of a yard line (0 = own goal line) for an offense (player 1's or not).
func _field_x(yl: float, off_p1: bool) -> float:
	var right := (Session.player_right and off_p1) or (Session.player_left and not off_p1)
	var sp := float(Layout.YARD)
	return Layout.FIELD_X + ((100.0 - yl) * sp if right else yl * sp)


## The drive so far: one colored bar per play, stacked down the field.
func _draw_drive_chart(g: Gfx) -> void:
	var log: Array = game.drive_log
	if log.is_empty():
		return
	var y0 := float(Layout.FIELD_Y) + Layout.field_height * 0.12
	var avail := Layout.field_height * 0.76
	var bh := minf(Layout.field_height * 0.09, avail / log.size())
	for i in log.size():
		var e: Dictionary = log[i]
		var xa := _field_x(float(e.start), e.off_p1)
		var xb := _field_x(float(e.end), e.off_p1)
		var x := minf(xa, xb)
		var w := maxf(6.0, absf(xb - xa))
		var y := y0 + i * bh
		var c: Color = SIM_COLORS.get(e.cat, Color.WHITE)
		g.rect(x + 2, y + 3, w, bh * 0.72, Color(0, 0, 0, 0.35))
		g.rect(x, y, w, bh * 0.72, c)
		g.rect(x, y, w, 2, c.lightened(0.35))


## The result board: what just happened, who did it, in the team's colors.
func _draw_sim_board(g: Gfx) -> void:
	var lp: Dictionary = game.last_play
	var x := float(Layout.CONTENT_X)
	var y := float(Layout.panel_y)
	var w := float(Layout.CONTENT_W)
	var h := float(Layout.PANEL_H)
	var team: Team = lp.get("team", game.offense_team())
	var bg := team.primary.darkened(0.55)
	g.rect(x, y, w, h, bg)
	g.rect(x, y, w, 4, team.secondary)
	var logo := team.logo()
	if logo != null:
		var sc := minf((h - 16) / logo.get_height(), w * 0.3 / logo.get_width())
		g.image(logo, x + w - logo.get_width() * sc - 30, y + h / 2.0 - logo.get_height() * sc / 2.0, logo.get_width() * sc, logo.get_height() * sc, Color(1, 1, 1, 0.85))
	if lp.is_empty():
		g.text(Fonts.banner, "SUPERSIM", x + 30, y + 24, Color.WHITE)
		g.text(Fonts.menu, "The coaches are calling every play...", x + 32, y + 30 + Fonts.banner.height(), MUTED)
		return
	# Headline: the number part in white, the rest in the accent color.
	var head: String = lp.head
	var parts := head.split(" ", false, 2)
	var hx := x + 30
	var hy := y + 20
	var first := ""
	if parts.size() >= 3 and parts[0].is_valid_int() and parts[1] == "YARD":
		first = parts[0] + " YARD "
		head = parts[2]
	if first != "":
		g.text(Fonts.banner, first, hx, hy, Color.WHITE)
		hx += Fonts.banner.width(first)
	var hc: Color = {"neg": Color8(250, 210, 60), "kick": Color8(110, 220, 130), "run": Color8(255, 130, 120)}.get(lp.cat, Color8(110, 170, 255))
	g.text(Fonts.banner, head, hx, hy, hc)
	var lines := Gfx.wrap(Fonts.menu, str(lp.text), w * 0.6)
	var ty := hy + Fonts.banner.height() + 8
	var room := h - (ty - y) - (64.0 if lp.get("player") != null else 8.0)
	var max_lines := maxi(1, int(room / (Fonts.menu.height() + 2)))
	if lines.size() > max_lines:
		lines = lines.slice(0, max_lines)
		lines[max_lines - 1] = lines[max_lines - 1].left(maxi(0, lines[max_lines - 1].length() - 3)) + "..."
	for l in lines:
		g.text(Fonts.menu, l, x + 32, ty, Color8(225, 230, 240))
		ty += Fonts.menu.height() + 2
	# The player: jersey badge and name plate.
	var pl: Player = lp.get("player")
	if pl != null:
		var ph := 58.0
		var py := y + h - ph
		g.rect(x, py, w * 0.62, ph, Color(0, 0, 0, 0.35))
		var bx := x + 30
		g.circle(bx + 22, py + ph / 2.0, 24, team.secondary)
		g.circle(bx + 22, py + ph / 2.0, 21, team.primary)
		var num := str(pl.number)
		g.text(Fonts.menu, num, bx + 22 - Fonts.menu.width(num) / 2.0, py + ph / 2.0 - Fonts.menu.height() / 2.0, Color.WHITE)
		var pos := pl.mpos if pl.mpos != "" else pl.position
		g.text(Fonts.stat_header, pos + "  -  " + team.abbr, bx + 60, py + 6, MUTED)
		g.text(Fonts.bar_small, pl.name.to_upper(), bx + 60, py + ph - Fonts.bar_small.height() - 6, Color.WHITE)


## The banner along the bottom: what it's simming to, the controls and the color key.
func _draw_sim_banner(g: Gfx) -> void:
	var x := float(Layout.CONTENT_X)
	var y := float(Layout.info_y)
	var w := float(Layout.CONTENT_W)
	var h := float(Layout.INFO_H)
	g.rect(x, y, w, h, Color(0, 0, 0, 0.78))
	g.rect(x, y, w, 3, ACCENT)
	g.text(Fonts.banner, _sim_label(), x + 24, y + 16, Color.WHITE)
	var pad := Controls.any_pad()
	var hint: String = ("[(B)]" if pad else "[ESC]") + " CANCEL SIM      " + ("[(Y)]" if pad else "[W]") + " JUMP TO NEXT PLAY      " \
			+ ("[(X)]" if pad else "[Q]") + " SPEED: " + SIM_SPEEDS[sim_speed][0] + "      " + Controls.box_cap() + " BOX SCORE"
	KeyHint.draw(g, Fonts.runpass, hint, x + 26, y + h - 40, Color.WHITE)
	var lx := x + w - 24
	var keys := [["NEGATIVE", "neg"], ["RETURN", "return"], ["KICK/FG", "kick"], ["PASS", "pass"], ["RUN", "run"]]
	var ly := y + h - 40
	for k in keys:
		var tw := Fonts.runpass.width(k[0])
		lx -= tw
		g.text(Fonts.runpass, k[0], lx, ly, Color.WHITE)
		lx -= 24
		g.rect(lx, ly + 1, 16, 16, SIM_COLORS[k[1]])
		lx -= 22


func _draw_sim_menu(g: Gfx) -> void:
	var items := _sim_items()
	var w := 560.0
	var top := 30.0 + Fonts.banner.height()
	var h := top + 20.0 + items.size() * 52.0
	var x := Layout.field_center_x() - w / 2.0
	var y := Layout.field_center_y() - h / 2.0
	g.rect(0, 0, Layout.WIDTH, Layout.height + 400, Color(0, 0, 0, 0.45))
	g.rrect(x, y, w, h, 10, Color8(12, 16, 30, 245))
	g.rect(x, y, w, 4, ACCENT)
	g.text(Fonts.banner, "SUPERSIM", x + 24, y + 14, Color.WHITE)
	for i in items.size():
		var by := y + top + i * 52.0
		var sel := i == _sim_sel
		g.rrect(x + 20, by, w - 40, 44, 6, Color8(26, 100, 204) if sel else Color(1, 1, 1, 0.07))
		g.text(Fonts.menu, items[i][0], x + 40, by + 22 - Fonts.menu.height() / 2.0, Color.WHITE)
	KeyHint.draw_centered(g, Fonts.stat_header, Controls.move_cap() + " Move      " + Controls.continue_cap() + " Sim      " + Controls.quit_cap() + " Back", x + w / 2.0, y + h + 10, Color.WHITE)


# ---------------------------------------------------------------- action mode (live plays)

## The stick / keys, turned into a direction on the field (x across, y toward the offense's goal).
## Screen right in field terms (+1, or -1 with the camera turned around).
func _xs() -> float:
	return -1.0 if field.flip else 1.0


## Which player an input event belongs to: the keyboard is player 1's; a controller's comes
## from Controls (every controller is player 1's in a 1-player game). -1: neither.
func _event_player(event: InputEvent) -> int:
	if event is InputEventKey:
		return Controls.P1
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return Controls.player_of_device(event.device)
	return -1


## Kick and punt returns: turn the camera around so the user's returner runs up the screen.
## Decided before the kick and kept through the whistle (possession changes when it's scored).
func _return_cam() -> bool:
	var pv := game.play_view
	if pv == null or not pv.kind in ["KICKOFF", "PUNT"]:
		return false
	if pv.phase == PlayView.Phase.AFTER or game.live_sim != null:
		return field.flip
	if game.two_humans():
		return false     # both teams are live: keep the kicking team's view
	return not game.player_ball and not game.is_cpu_controlled(Controls.P1)


## The stick / keys of one player (`player` -1: every device, the 1-player game). With 2
## players the keyboard is player 1's and each controller belongs to one player.
func _live_input(dpad := true, player := -1) -> Dictionary:
	var sx := 0.0
	var sy := 0.0
	var sprint := false
	if player < 0 or player == Controls.P1:
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): sx += 1.0
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): sx -= 1.0
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): sy += 1.0
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): sy -= 1.0
		sprint = Input.is_physical_key_pressed(KEY_SHIFT)
	var devs: Array = Input.get_connected_joypads()
	if player >= 0:
		devs = [Controls.pad_for(player)] if Controls.pad_for(player) >= 0 else []
	for dev in devs:
		var ax := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
		var ay := Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
		if Vector2(ax, ay).length() > 0.25:
			sx += ax
			sy += ay
		if dpad:
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT): sx += 1.0
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT): sx -= 1.0
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN): sy += 1.0
			if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP): sy -= 1.0
		if Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT) > 0.5:
			sprint = true
	var mv := Vector2(sx, -sy)       # the vertical camera: right = across, up = upfield
	if field.flip:
		mv = -mv                     # the camera is turned around (returns)
	if mv.length() > 1.0:
		mv = mv.normalized()
	return {move = mv, sprint = sprint}


func _live_command(_cmd: Dictionary) -> void:
	pass       # live snaps read the keys / buttons directly (see _input)

func _render_action(g: Gfx) -> void:
	var w := float(Layout.WIDTH)
	var h := float(Layout.height)
	var pv := game.play_view
	var sim: PlaySim = game.live_sim if game.live_sim != null else game.last_sim
	field.render(g, w, h, pv, sim, game)
	_draw_play_art(g)
	_draw_live_markers(g)
	_draw_meter(g, w, h)
	var calling: bool = game.live_sim == null and not game.animating() and not game.lineup and game.presnap == null \
			and not game.clock.game_over and not game.clock.quarter_transition
	# Scorebug across the top, like a broadcast.
	Scorebug.draw(g, Session.network, _bug_state(), w / 2.0, 24.0, float(Layout.SCOREBUG_H))
	var ay := 128.0
	for a in game.alerts:
		var txt := str(a.text).to_upper()
		var tw := Scorebug._font("italic", 34).width(txt)
		g.rrect(w / 2.0 - tw / 2.0 - 20, ay - 27, tw + 40, 54, 12, Color(0.04, 0.05, 0.08, 0.72))
		Scorebug._t(g, "italic", 34, txt, w / 2.0, ay, a.color, 1, 3)
		ay += 60
	if calling:
		# Calling the next play: the play panels over the bottom of the field.
		_vgrad_band(g, 0, Layout.panel_y - 40, w, h - Layout.panel_y + 40)
		_draw_player_panel(g, Controls.P1)
		_draw_player_panel(g, Controls.P2)
		_draw_play_by_play(g)
		_draw_leaders(g)
	else:
		if booth != null:
			booth.draw_captions(g, w / 2.0, h - 150, 1000)
		if game.presnap != null:
			var pcs: float = game.clock.play_clock / float(GameClock.UNITS_PER_SECOND)
			var ps_t := "PLAY CLOCK  %d" % ceili(pcs)
			g.rrect(w / 2.0 - 92, 104, 184, 28, 8, Color(0.04, 0.05, 0.08, 0.72))
			Scorebug._t(g, "heavy", 16, ps_t, w / 2.0, 118, Color8(255, 110, 90) if pcs < 5.0 else Color(1, 1, 1, 0.9), 1, 2)
		if game.two_humans():
			# One controls line per player, each tagged with his color (none between plays).
			var rows := [["off", game.off_player(), "OFFENSE"], ["def", game.def_player(), "DEFENSE"]]
			var texts := [_live_hint("off"), _live_hint("def")]
			if texts[0] != "" or texts[1] != "":
				g.rect(0, h - 80, w, 80, Color(0, 0, 0, 0.55))
				for i in 2:
					if texts[i] == "":
						continue
					var r: Array = rows[i]
					var col: Color = P2_RING if r[1] == Controls.P2 else Color8(255, 214, 40)
					var y := h - 66 + i * 32
					var tag := "P%d %s" % [int(r[1]) + 1, r[2]]
					Scorebug._t(g, "heavy", 13, tag, 90, y + 10, col, 1, 1.5)
					KeyHint.draw_centered(g, Fonts.runpass, texts[i], w / 2.0 + 60, y, Color8(232, 234, 240))
		else:
			g.rect(0, h - 48, w, 48, Color(0, 0, 0, 0.5))
			KeyHint.draw_centered(g, Fonts.runpass, _live_hint(), w / 2.0, h - 34, Color8(232, 234, 240))
	_draw_banners(g)
	if _sim_menu:
		_draw_sim_menu(g)
	if _quit_ms > 0:
		_draw_quit_prompt(g)
	if Session.debug:
		_draw_debug(g)


static func _vgrad_band(g: Gfx, x: float, y: float, w: float, h: float) -> void:
	for i in 12:
		g.rect(x, y + h * i / 12.0, w, h / 12.0 + 1, Color(0.04, 0.05, 0.08, 0.35 + 0.05 * i))


## Play art before the snap (your play, on offense): every receiver's route in yellow, the ball
## carrier's path in red, blocking assignments as short lines, like a classic pre-snap view.
func _draw_play_art(g: Gfx) -> void:
	var pv := game.play_view
	if pv != null and game.presnap != null and not game.player_ball and not game.is_cpu_controlled(Controls.P1):
		_draw_stunt_art(g, pv)
		return
	if pv == null or game.presnap == null or not game.player_ball or game.is_cpu_controlled(Controls.P1):
		return
	var play: OffPlay = game.current_off_play
	if play == null:
		return
	var fade := clampf((Time.get_ticks_msec() % 100000) / 1.0, 0.0, 1.0)
	for a in pv.actors:
		if not a.off:
			continue
		var code: String = play.routes.get(a.role, "")
		if code == "":
			continue
		var pts: Array = PlayView.route_path(code, a.role, a.pos.x, a.pos.y, play.side)
		if pts.size() < 2:
			continue
		var run: bool = code in PlaySim.RUN_CODES
		var col := Color8(240, 70, 60, 230) if run else Color8(255, 214, 40, 230)
		var prev := field.to_screen(LiveField.field_of(pv, pts[0]))
		for i in range(1, pts.size()):
			var nxt := field.to_screen(LiveField.field_of(pv, pts[i]))
			g.line(prev.x, prev.y, nxt.x, nxt.y, Color(0, 0, 0, 0.45), 5.0)
			g.line(prev.x, prev.y, nxt.x, nxt.y, col * Color(1, 1, 1, fade), 2.6)
			prev = nxt
		# Arrowhead at the end of the route.
		var last := field.to_screen(LiveField.field_of(pv, pts[pts.size() - 1]))
		var before := field.to_screen(LiveField.field_of(pv, pts[pts.size() - 2]))
		var d := (last - before).normalized()
		var n := d.orthogonal()
		g.poly([last.x + d.x * 8, last.y + d.y * 8, last.x + n.x * 6, last.y + n.y * 6, last.x - n.x * 6, last.y - n.y * 6], col)


## Defense before the snap: the called line stunt's paths (crash in red, loop in orange).
func _draw_stunt_art(g: Gfx, pv: PlayView) -> void:
	var st: String = game.presnap.stunt
	if st == "NONE":
		return
	var dl := []
	for i in pv.actors.size():
		if not pv.actors[i].off and pv.actors[i].role == "DL":
			dl.append(i)
	var spots := dl.map(func(i): return pv.actors[i].pos)
	for e in PlaySim.stunt_plan(spots, st):
		var from: Vector2 = spots[e[0]]
		var to: Vector2 = e[2]
		var pts: Array = [from]
		var col := Color8(240, 70, 60, 235)
		if e[1] == "loop":
			pts.append(from + Vector2(0, -0.7))
			col = Color8(255, 150, 40, 235)
		pts.append(to)
		pts.append(to + Vector2(0, -1.6))
		var prev := field.to_screen(LiveField.field_of(pv, pts[0]))
		for k in range(1, pts.size()):
			var nxt := field.to_screen(LiveField.field_of(pv, pts[k]))
			g.line(prev.x, prev.y, nxt.x, nxt.y, Color(0, 0, 0, 0.45), 5.0)
			g.line(prev.x, prev.y, nxt.x, nxt.y, col, 2.6)
			prev = nxt
		var last := field.to_screen(LiveField.field_of(pv, pts[-1]))
		var before := field.to_screen(LiveField.field_of(pv, pts[-2]))
		var d := (last - before).normalized()
		var nn := d.orthogonal()
		g.poly([last.x + d.x * 8, last.y + d.y * 8, last.x + nn.x * 6, last.y + nn.y * 6, last.x - nn.x * 6, last.y - nn.y * 6], col)


## The kick meter: power swings up and down until (A) locks it, then the accuracy needle swings.
func _tick_meter(delta_ms: float) -> void:
	var sim := game.live_sim
	if not sim.wait_meter or not sim.kick_input.is_empty():
		meter = {}
		return
	if meter.is_empty():
		meter = {stage = 1, t = 0.0, power = 0.0, aim = 0.0}
	meter.t += delta_ms / 1000.0
	var mv: Vector2 = (_live_input(true, game.off_player()) if game.two_humans() else _live_input()).move
	meter.aim = clampf(meter.aim + mv.x * delta_ms / 700.0, -1.0, 1.0)


func _meter_power() -> float:
	return 0.5 - 0.5 * cos(float(meter.get("t", 0.0)) * 2.4)


func _meter_needle() -> float:
	return sin(float(meter.get("t", 0.0)) * 4.2)


func _draw_meter(g: Gfx, w: float, h: float) -> void:
	var sim := game.live_sim
	if meter.is_empty() or game.play_view == null or sim == null:
		return
	var pv := game.play_view
	var pw: float = _meter_power() if meter.stage == 1 else float(meter.power)
	var pre: Dictionary = sim.kick_preview(pw, meter.aim)
	var good: bool = pre.good
	var mark := Color8(90, 220, 120) if good else Color8(240, 90, 60)
	# Where it's headed: the flight line from the ball to the spot it comes down.
	var start: Vector2 = sim._kick_target() if pv.kind in ["FG", "XP"] else pv.ball_pos
	var from := field.to_screen(LiveField.field_of(pv, start))
	var to := field.to_screen(LiveField.field_of(pv, pre.to))
	var steps := 14
	var prev := from
	for i in range(1, steps + 1):
		var nxt := from.lerp(to, i / float(steps))
		if i % 2 == 1:
			g.line(prev.x, prev.y, nxt.x, nxt.y, Color(0, 0, 0, 0.5), 6)
			g.line(prev.x, prev.y, nxt.x, nxt.y, Color(1, 0.85, 0.2, 0.95), 3)
		prev = nxt
	var lf := LiveField.field_of(pv, pre.to)
	var u := field.ppy * field.scale_at(lf.y)
	g.oval_outline(to.x - 1.4 * u, to.y - 0.45 * u, 2.8 * u, 0.9 * u, mark, 3.0)
	g.oval_outline(to.x - 0.6 * u, to.y - 0.2 * u, 1.2 * u, 0.4 * u, Color(1, 1, 1, 0.7), 2.0)
	# The meter panel.
	var mw := 380.0
	var x := w - mw - 44.0
	var y := h - 150.0
	g.rrect(x - 14, y - 50, mw + 28, 110, 10, Color(0, 0, 0, 0.72))
	Scorebug._t(g, "heavy", 14, "KICK METER", x + mw / 2.0, y - 36, Color.WHITE)
	Scorebug._t(g, "bold", 13, str(pre.label), x + mw / 2.0, y - 17, mark)
	g.rrect(x, y, mw, 22, 6, Color8(40, 44, 54))
	var band: Array = sim.kick_sweet_spot()
	if band.size() == 2:
		g.rect(x + mw * float(band[0]), y, mw * (float(band[1]) - float(band[0])), 22, Color8(60, 120, 70))
	g.rrect(x, y + 6, mw * pw, 10, 4, mark)
	g.rect(x + mw * pw - 2, y - 3, 4, 28, Color.WHITE)
	if meter.stage == 2:
		var n := _meter_needle()
		g.rrect(x, y + 30, mw, 14, 5, Color8(40, 44, 54))
		g.rect(x + mw * 0.4, y + 30, mw * 0.2, 14, Color8(60, 120, 70))
		g.rect(x + mw / 2.0 - 1, y + 28, 2, 18, Color8(90, 220, 120))
		g.rect(x + mw / 2.0 + n * mw / 2.0 - 3, y + 27, 6, 20, Color.WHITE)


## The user's player (a ring under his feet, stamina, name) and the receivers' throw icons.
func _draw_live_markers(g: Gfx) -> void:
	var sim := game.live_sim
	var pv := game.play_view
	if pv == null:
		return
	# [actor index, stamina (-1: none), player] for each controlled man.
	var marks := []
	var two := game.two_humans()
	if sim != null:
		for h in sim.humans():
			var slot: int = h[2]
			marks.append([(h[0] as SimAgent).idx, float(h[1]), (game.off_player() if slot == 0 else game.def_player()) if two else Controls.P1])
	elif game.presnap != null and two:
		if game.offense_pick >= 0:
			marks.append([game.offense_pick, -1.0, game.off_player()])
		if game.presnap_pick >= 0:
			marks.append([game.presnap_pick, -1.0, game.def_player()])
	elif game.presnap != null and game.presnap_pick >= 0:
		marks.append([game.presnap_pick, -1.0, Controls.P1])
	elif game.presnap != null and game.offense_pick >= 0 and game.player_ball:
		marks.append([game.offense_pick, -1.0, Controls.P1])
	for mk in marks:
		var who: int = mk[0]
		if who < 0 or who >= pv.actors.size():
			continue
		var ring: Color = P2_RING if two and mk[2] == Controls.P2 else Color8(255, 214, 40)
		var f := LiveField.field_of(pv, pv.actors[who].pos) + field.draw_offset(who)
		var p := field.to_screen(f)
		var u := field.ppy * field.scale_at(f.y)
		g.oval_outline(p.x - 0.9 * u, p.y - 0.28 * u, 1.8 * u, 0.56 * u, ring, 3.0)
		g.oval_outline(p.x - 0.8 * u, p.y - 0.24 * u, 1.6 * u, 0.48 * u, Color(1, 1, 1, 0.5), 1.5)
		var hd := field.head_of(f)
		var stam: float = mk[1]
		if stam >= 0.0:
			var bw := 1.3 * u
			g.rrect(p.x - bw / 2.0, p.y + 0.35 * u, bw, 0.16 * u, 0.08 * u, Color(0, 0, 0, 0.6))
			g.rrect(p.x - bw / 2.0, p.y + 0.35 * u, bw * stam, 0.16 * u, 0.08 * u, Color(0.3, 0.9, 0.4).lerp(Color(0.95, 0.3, 0.2), 1.0 - stam))
		var pl: Player = pv.actors[who].player
		if pl != null:
			var tag := ("P%d  " % (int(mk[2]) + 1)) if two else ""
			Scorebug._t(g, "bold", 11, tag + "#%d %s" % [pl.number, pl.name.split(" ")[-1]], p.x, hd.y - 0.35 * u, ring if two else Color.WHITE, 1, 1.5)
	if sim != null and two:
		sim.act_as(0)          # the throw icons are the offense's
	if sim != null and sim.can_throw():
		var pad := Controls.has_pad(game.off_player()) if two else Controls.any_pad()
		var keys := {"X": "1", "Y": "2", "B": "3", "A": "4", "RB": "5"}
		var cols := {"A": Color8(96, 184, 68), "B": Color8(222, 64, 58), "X": Color8(52, 120, 226), "Y": Color8(236, 184, 30), "RB": Color8(70, 74, 86)}
		for e in sim.receiver_icons():
			var r: SimAgent = e[0]
			var icon: String = e[1]
			if r.idx >= pv.actors.size():
				continue
			var f2 := LiveField.field_of(pv, pv.actors[r.idx].pos)
			var u2 := field.ppy * field.scale_at(f2.y)
			var p2 := field.head_of(f2) - Vector2(0, 0.55 * u2)
			var rad := clampf(0.42 * u2, 7.0, 14.0)
			var c: Color = cols[icon]
			var lbl: String = icon if pad else str(keys[icon])
			if icon == "RB" and pad:
				g.rrect(p2.x - rad * 1.3, p2.y - rad * 0.8, rad * 2.6, rad * 1.6, rad * 0.5, Color(0, 0, 0, 0.6))
				g.rrect(p2.x - rad * 1.2, p2.y - rad * 0.7, rad * 2.4, rad * 1.4, rad * 0.45, c)
			else:
				g.circle(p2.x, p2.y + 2, rad + 2, Color(0, 0, 0, 0.5))
				g.circle(p2.x, p2.y, rad, c if pad else Color8(245, 245, 248))
			Scorebug._t(g, "heavy", rad * 0.95, lbl, p2.x, p2.y, Color.WHITE if pad else Color8(20, 20, 24))


const P2_RING := Color8(70, 200, 255)


## The controls line. side: "" = the 1-player game; "off" / "def" = that player's line in a
## 2-player game.
func _live_hint(side: String = "") -> String:
	var sim := game.live_sim
	var pad := Controls.any_pad()
	if side != "":
		var pl := game.off_player() if side == "off" else game.def_player()
		pad = Controls.has_pad(pl)
		if sim != null:
			sim.act_as(0 if side == "off" else 1)
		if game.presnap != null and side == "off":
			return "[(A)] snap   [D-PAD] pick a player   [L-STICK] motion   [(X)] auto motion   [(Y)] audible" if pad \
					else "[SPACE] snap   [Z] pick a player   [A][D] motion   [Q] auto motion   [W] audible"
		if game.presnap != null and side == "def":
			return "[L-STICK] move   [D-PAD] / [(B)] switch   [(X)] line shift   [(Y)] LB shift   [RB] stunt" if pad \
					else "[W][A][S][D] move   [Z] switch player   [V] line stunt"
		if sim != null and not meter.is_empty() and side == "def":
			return "Waiting on the kick..."
	if game.presnap != null and game.player_ball and side == "":
		return "[(A)] snap   [D-PAD] pick a player   [L-STICK] send him in motion   [(X)] auto motion   [(Y)] audible" if pad \
				else "[SPACE] snap   [Z] pick a player   [A][D] send him in motion   [Q] auto motion   [W] audible"
	if game.presnap != null and game.presnap_pick >= 0 and side == "":
		var stl: String = "   stunt: " + (Adjust.label(game.presnap.stunt) if game.presnap.stunt != "NONE" else "none")
		return ("[L-STICK] move your defender   [D-PAD] / [(B)] switch player   [(X)] line shift   [(Y)] linebacker shift   [RB] stunt" if pad \
				else "[W][A][S][D] move your defender   [Z] switch player   [V] line stunt") + stl
	if sim == null:
		return ""
	if not meter.is_empty():
		return ("[L-STICK]" if pad else "[A] [D]") + " aim   " + ("[(A)]" if pad else "[SPACE]") + (" set the power" if meter.stage == 1 else " set the accuracy")
	var mv := "[L-STICK] move   [RT] sprint   " if pad else "[W][A][S][D] move   [SHIFT] sprint   "
	if sim.human == null:
		if sim.ball_state == "air":
			return "Ball's in the air..."
		return "Handoff..." if sim.human_off and sim.kind == "SCRIMMAGE" and sim.is_run else ""
	if sim.can_throw():
		return mv + ("[(X)][(Y)][(B)][(A)][RB] throw   [LB] + icon: lob   [R3] throw away" if pad \
				else "[1]-[5] throw   [SHIFT] + key: lob   [T] throw away")
	if sim.human != null and sim.human == sim.holder:
		return mv + ("[R-STICK] juke   [(B)] spin   [(A)] stiff arm   [(Y)] hurdle   [(X)] dive" if pad \
				else "[Q][E] juke   [J] spin   [K] stiff arm   [L] hurdle   [SPACE] dive")
	if sim.can_rush_move():
		return mv + ("[R-STICK] up bull rush / side swim / down long arm   [(A)] spin   [LB] cross chop   [RB] rip" if pad \
				else "[1] bull rush  [2] swim  [3] spin  [4] rip  [5] cross chop  [6] long arm")
	return mv + ("[(B)] switch   [(X)] dive   [(Y)] swat   [R-STICK UP] hit stick" if pad \
			else "[Q] switch   [SPACE] dive   [L] swat   [H] hit stick")


## Action mode controls during a live snap (raw keys / buttons, console-style).
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if not game.pending_penalty.is_empty() and not (game.animating() and game.anim_ms > 900.0) \
			and event is InputEventKey and event.pressed and not event.echo:
		var kc: int = (event as InputEventKey).physical_keycode
		if kc == KEY_Y or kc == KEY_N:
			game.decide_penalty(kc == KEY_Y)
			get_viewport().set_input_as_handled()
			return
	var who := _event_player(event)
	if game.live_sim == null:
		# The keyboard is player 1's: Z picks his man on whichever side he's on.
		var kb_def: bool = game.def_player() == Controls.P1
		if game.presnap != null and game.presnap_pick >= 0 and kb_def and event is InputEventKey and event.pressed and not event.echo \
				and (event as InputEventKey).physical_keycode == KEY_Z:
			game.cycle_presnap_pick()
		elif game.presnap != null and game.offense_pick >= 0 and not kb_def and event is InputEventKey and event.pressed \
				and not event.echo and (event as InputEventKey).physical_keycode == KEY_Z:
			game.cycle_offense_pick(1)
		# Line stunt (defense, before the snap): V / (RB), from the defending player.
		if game.presnap != null and who == game.def_player() and not game.is_cpu_controlled(who):
			var stunt_key: bool = event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_V
			var stunt_pad: bool = event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_RIGHT_SHOULDER
			if stunt_key or stunt_pad:
				game.presnap.cycle_stunt()
				get_viewport().set_input_as_handled()
		return
	var sim := game.live_sim
	if game.two_humans():
		# 2 players: the event drives the slot of whoever pressed it (offense 0, defense 1).
		if who < 0:
			return
		if not meter.is_empty() and who != game.off_player():
			return          # only the kicker works the meter
		sim.act_as(0 if who == game.off_player() else 1)
	# The kick meter takes (A) / SPACE.
	if not meter.is_empty():
		var press: bool = (event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_SPACE) \
				or (event is InputEventJoypadButton and event.pressed and (event as InputEventJoypadButton).button_index == JOY_BUTTON_A)
		if press:
			if meter.stage == 1:
				meter.power = _meter_power()
				meter.stage = 2
				meter.t = 0.0
			else:
				sim.kick_input = {power = meter.power, aim = meter.aim, acc = 1.0 - absf(_meter_needle())}
				meter = {}
		return
	var carrying: bool = sim.human != null and sim.human == sim.holder
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).physical_keycode
		var lob := Input.is_physical_key_pressed(KEY_SHIFT)
		if sim.can_rush_move() and k >= KEY_1 and k <= KEY_6:
			sim.human_rush_move(["bull", "swim", "spin", "rip", "cross_chop", "long_arm"][k - KEY_1])
			return
		match k:
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5: sim.human_pass(k - KEY_1, 1.0, lob)
			KEY_T: sim.throw_away()
			KEY_Q:
				if carrying: sim.human_juke(-_xs())
				else: sim.switch_player()
			KEY_E: sim.human_juke(_xs())
			KEY_J: sim.human_spin()
			KEY_K: sim.human_stiff_arm()
			KEY_L:
				if carrying: sim.human_hurdle()
				else: sim.human_swat()
			KEY_H: sim.human_hit_stick()
			KEY_SPACE:
				if carrying: sim.human_carrier_dive()
				else: sim.human_dive()
	elif event is InputEventJoypadButton and event.pressed and sim.can_rush_move() \
			and (event as InputEventJoypadButton).button_index in [JOY_BUTTON_A, JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]:
		var rb: int = (event as InputEventJoypadButton).button_index
		sim.human_rush_move({JOY_BUTTON_A: "spin", JOY_BUTTON_LEFT_SHOULDER: "cross_chop", JOY_BUTTON_RIGHT_SHOULDER: "rip"}[rb])
	elif event is InputEventJoypadMotion and sim.can_rush_move() and absf((event as InputEventJoypadMotion).axis_value) > 0.75 \
			and (event as InputEventJoypadMotion).axis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
		# Right stick: up = bull rush, left / right = swim, down = long arm.
		var jm := event as InputEventJoypadMotion
		if jm.axis == JOY_AXIS_RIGHT_X:
			sim.human_rush_move("swim")
		else:
			sim.human_rush_move("bull" if jm.axis_value < 0 else "long_arm")
	elif event is InputEventJoypadButton and event.pressed:
		var b: int = (event as InputEventJoypadButton).button_index
		var lob2 := Input.is_joy_button_pressed(event.device, JOY_BUTTON_LEFT_SHOULDER)
		if sim.can_throw():
			match b:
				JOY_BUTTON_A: sim.human_pass_icon("A", lob2)
				JOY_BUTTON_B: sim.human_pass_icon("B", lob2)
				JOY_BUTTON_X: sim.human_pass_icon("X", lob2)
				JOY_BUTTON_Y: sim.human_pass_icon("Y", lob2)
				JOY_BUTTON_RIGHT_SHOULDER: sim.human_pass_icon("RB", lob2)
				JOY_BUTTON_RIGHT_STICK: sim.throw_away()
		elif carrying:
			match b:
				JOY_BUTTON_B: sim.human_spin()
				JOY_BUTTON_A: sim.human_stiff_arm()
				JOY_BUTTON_Y: sim.human_hurdle()
				JOY_BUTTON_X: sim.human_carrier_dive()
		else:
			match b:
				JOY_BUTTON_B: sim.switch_player()
				JOY_BUTTON_X: sim.human_dive()
				JOY_BUTTON_Y: sim.human_swat()
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		# Right stick flicks: left / right juke (with the ball), up = hit stick (defense).
		if m.axis == JOY_AXIS_RIGHT_X and absf(m.axis_value) > 0.75 and carrying:
			sim.human_juke(signf(m.axis_value) * _xs())
		elif m.axis == JOY_AXIS_RIGHT_Y and m.axis_value < -0.75 and not carrying:
			sim.human_hit_stick()
