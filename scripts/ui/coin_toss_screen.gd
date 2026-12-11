class_name CoinTossScreen
extends Screen
## Coin toss (also used before overtime).
##   KIT     pick your jerseys (before the game, not overtime); the CPU avoids a clash
##   CALL    the away team (player 2 / CPU) calls heads or tails
##   CHOOSE  the winner picks receive or defer
##   SIDE    the loser picks which end of the field to start on
##   READY   continue enters the game
## Each player answers with their own pick keys (P1: Q/W, P2: I/O, controller: X/Y).

enum Step { KIT, CALL, CHOOSE, SIDE, READY }

const FLIP_TIME := 1700.0

var _step := Step.CALL
var _coin_heads := false
var _called_heads := false
var _winner := 0
var _result_line := ""
var _decision_line := ""
var _side_line := ""
## Time left on the coin-flip animation (results are hidden until it lands).
var _flip_ms := 0.0
## Time before the CPU answers.
var _cpu_wait := 1400.0


func enter() -> void:
	main.play_music("theme.wav")
	_step = Step.CALL
	if not Session.overtime_toss:
		Session.default_kits()
		if Session.kit_step:
			_step = Step.KIT
	_coin_heads = randf() < 0.5
	_flip_ms = 0
	_cpu_wait = 1400
	_result_line = ""
	_decision_line = ""
	_side_line = ""
	Session.cpu_return = false
	Session.player_return = false
	Session.player_left = false
	Session.player_right = false


func leave() -> void:
	main.stop_music()


func tick(delta_ms: float) -> void:
	if _flip_ms > 0:
		_flip_ms = maxf(0, _flip_ms - delta_ms)
		return
	# The CPU makes its coin-toss decisions after a short pause.
	if _step != Step.READY and _step != Step.KIT and _is_cpu(_actor()):
		_cpu_wait -= delta_ms
		if _cpu_wait <= 0:
			_decide(randf() < (0.4 if _step == Step.CHOOSE else 0.5))   # usually defers


static func _team(player: int) -> Team:
	return Session.player_team if player == Controls.P1 else Session.cpu_team


static func _is_cpu(player: int) -> bool:
	return Session.vs_cpu and player == Controls.P2


static func _who(player: int) -> String:
	var t := _team(player)
	var label := "CPU" if _is_cpu(player) else ("YOU" if Session.vs_cpu else "PLAYER %d" % (player + 1))
	return label + ("" if t == null else " (" + t.name.to_upper() + ")")


## "wins" / "win" depending on whether it's "YOU".
static func _verb(player: int, s: String) -> String:
	return s if _who(player).begins_with("YOU") else s + "s"


func _actor() -> int:
	match _step:
		Step.CALL: return Controls.P2
		Step.CHOOSE: return _winner
	return 1 - _winner


func render(g: Gfx) -> void:
	g.rect(0, 0, Layout.WIDTH, Layout.height + 400, BG)
	var cx := Layout.WIDTH / 2.0
	if _step == Step.KIT:
		_draw_kits(g)
		return
	g.text_centered(Fonts.title, "OVERTIME COIN TOSS" if Session.overtime_toss else "COIN TOSS", cx, 40, Color.WHITE)
	_draw_team(g, Controls.P1, Layout.WIDTH * 0.2)
	_draw_team(g, Controls.P2, Layout.WIDTH * 0.8)
	_draw_coin(g, cx, 228)
	var p2 := Controls.P2
	var y := 372.0
	if _step == Step.CALL:
		g.text_centered(Fonts.menu, _who(p2) + ", call it in the air:", cx, y, Color.WHITE)
		if _is_cpu(p2):
			g.text_centered(Fonts.menu, "CPU is calling it...", cx, y + 60, ACCENT)
		else:
			KeyHint.draw_centered(g, Fonts.menu, Controls.pick_cap(p2, 0) + "  HEADS          " + Controls.pick_cap(p2, 1) + "  TAILS", cx, y + 60, ACCENT)
		return
	var call_s := "HEADS" if _called_heads else "TAILS"
	if _flip_ms > 0:
		g.text_centered(Fonts.menu, _who(p2) + " " + _verb(p2, "call") + " " + call_s + "...", cx, y, Color.WHITE)
		return
	g.text_centered(Fonts.menu, _who(p2) + " called " + call_s + ". It's " + ("HEADS" if _coin_heads else "TAILS") + ".", cx, y, Color.WHITE)
	g.text_centered(Fonts.title, _result_line, cx, y + 60, ACCENT)
	if _decision_line != "":
		g.text_centered(Fonts.menu, _decision_line, cx, y + 150, Color.WHITE)
	if _side_line != "":
		g.text_centered(Fonts.menu, _side_line, cx, y + 195, Color.WHITE)
	var loser := 1 - _winner
	if (_step == Step.CHOOSE or _step == Step.SIDE) and _is_cpu(_actor()):
		g.text_centered(Fonts.menu, "CPU is deciding..." if _step == Step.CHOOSE else "CPU is picking an end...", cx, y + 280, ACCENT)
		return
	match _step:
		Step.CHOOSE:
			KeyHint.draw_centered(g, Fonts.menu, _who(_winner) + ":     " + Controls.pick_cap(_winner, 0) + "  RECEIVE        "
					+ Controls.pick_cap(_winner, 1) + "  DEFER", cx, y + 280, ACCENT)
		Step.SIDE:
			KeyHint.draw_centered(g, Fonts.menu, _who(loser) + ", pick your end:     " + Controls.pick_cap(loser, 0) + "  LEFT        "
					+ Controls.pick_cap(loser, 1) + "  RIGHT", cx, y + 280, ACCENT)
		Step.READY:
			KeyHint.draw_centered(g, Fonts.menu, "Press " + Controls.continue_cap() + " to kick off", cx, y + 280, ACCENT)


func _draw_team(g: Gfx, player: int, cx: float) -> void:
	var t := _team(player)
	if t == null:
		return
	var logo := t.logo()
	var h := 110.0
	var w := minf(220, h * logo.get_width() / logo.get_height())
	var lh := w * logo.get_height() / logo.get_width()
	g.image(logo, cx - w / 2.0, 110 + (h - lh) / 2.0, w, lh)
	var label := "CPU" if _is_cpu(player) else ("YOU" if Session.vs_cpu else "PLAYER %d" % (player + 1))
	g.text_centered(Fonts.stat_header, label, cx, 236, MUTED)
	g.text_centered(Fonts.menu, t.name.to_upper(), cx, 254, Color.WHITE)


## Silver game coin; spins (squashes horizontally) while flipping, then shows the result.
func _draw_coin(g: Gfx, cx: float, cy: float) -> void:
	var r := 92.0
	var squash := 1.0
	var show_heads := _coin_heads
	var lift := 0.0
	if _step == Step.CALL:
		show_heads = true
	elif _flip_ms > 0:
		var p := 1.0 - _flip_ms / FLIP_TIME
		var eased := 1.0 - pow(1 - p, 3)
		var angle := eased * 8 * PI        # four full turns, landing face-up on the result
		squash = absf(cos(angle))
		show_heads = (cos(angle) >= 0) == _coin_heads
		lift = sin(p * PI) * 50
	# Shadow on the "ground" shrinks as the coin goes up.
	var shadow_w := r * (1.7 - lift / 120.0)
	g.oval(cx - shadow_w / 2.0, cy + r + 10, shadow_w, 12, Color(0, 0, 0, 0.35))
	CoinArt.draw(g, Session.home_team, show_heads, cx, cy - lift, r, squash)


## The jersey step: each team's player in the kit it will wear, yours with arrows to change it.
func _draw_kits(g: Gfx) -> void:
	var cx := Layout.WIDTH / 2.0
	g.text_centered(Fonts.title, "PICK YOUR JERSEYS", cx, 70, Color.WHITE)
	for player in [Controls.P1, Controls.P2]:
		var t := _team(player)
		if t == null:
			continue
		var x := Layout.WIDTH * (0.3 if player == Controls.P1 else 0.7)
		var kit := Session.kit_for(t)
		var label := "CPU" if _is_cpu(player) else ("YOU" if Session.vs_cpu else "PLAYER %d" % (player + 1))
		var where := "HOME" if t == Session.home_team else "AWAY"
		g.text_centered(Fonts.stat_header, label + "  -  " + where, x, 160, MUTED)
		g.text_centered(Fonts.menu, t.name.to_upper(), x, 180, Color.WHITE)
		# Two players side by side (a back with a low number, a lineman with a high one).
		var hh := 250.0
		var px := hh / float(PixelSprites.H)
		var sw := PixelSprites.W * px
		for i in 2:
			var tex := PixelSprites.frame(t, kit, i + 1, "front", "fb_stand", "fb_down", 0, false, false)
			var sx := x - sw * 1.05 + i * sw * 1.1
			var sy := 236.0
			g.oval(sx + sw * 0.08, sy + hh - px * 1.6, sw * 0.84, px * 3.2, Color(0, 0, 0, 0.35))
			g.image(tex, sx, sy, sw, hh)
			PixelSprites.draw_number(g, ["12", "77"][i], sx, sy, px, PixelSprites.palette(t, kit, 1)["N"], 0)
		var name: String = Session.KIT_NAMES.get(kit, kit)
		if _is_cpu(player):
			g.text_centered(Fonts.menu, name, x, 514, Color.WHITE)
		else:
			KeyHint.draw_centered(g, Fonts.menu, "%s   %s   %s" % [Controls.prev_cap(player), name, Controls.next_cap(player)], x, 514, ACCENT)
	g.text_centered(Fonts.runpass, "The CPU switches jerseys if yours would look too much like theirs." if Session.vs_cpu
			else "If your jerseys would look too much alike, the other team switches.", cx, 584, MUTED)
	KeyHint.draw_centered(g, Fonts.menu, "Press " + Controls.continue_cap() + " to go to the coin toss", cx, 648, ACCENT)


## Cycle the user's kit (skipping any that would clash with the CPU's), then let the
## CPU change if it still clashes.
func _cycle_kit(player: int, d: int) -> void:
	var t := _team(player)
	var home := t == Session.home_team
	var cur: String = Session.home_kit if home else Session.away_kit
	var i := Session.KITS.find(cur)
	i = posmod(i + d, Session.KITS.size())
	if home:
		Session.home_kit = Session.KITS[i]
	else:
		Session.away_kit = Session.KITS[i]
	Session.fix_clash(home)


func on_command(cmd: Dictionary) -> void:
	if _step == Step.KIT:
		if cmd.a == "CONTINUE" or (cmd.a == "PICK" and cmd.i == 0):
			_step = Step.CALL
			_cpu_wait = 1400
		elif cmd.a == "NEXT" or cmd.a == "PREV":
			var who: int = cmd.get("p", Controls.P1)
			if who < 0 or _is_cpu(who):
				who = Controls.P1
			_cycle_kit(who, 1 if cmd.a == "NEXT" else -1)
		return
	if _flip_ms > 0:
		return   # let the coin land first
	if _step == Step.READY:
		if cmd.a == "CONTINUE":
			main.go("game")
		return
	var actor := _actor()
	if _is_cpu(actor):
		return   # the CPU makes this decision
	if cmd.a == "PICK" and cmd.p == actor and (cmd.i == 0 or cmd.i == 1):
		_decide(cmd.i == 0)


## first = heads / receive / left (option 1), otherwise tails / defer / right.
func _decide(first: bool) -> void:
	match _step:
		Step.CALL:
			_called_heads = first
			_winner = Controls.P2 if _called_heads == _coin_heads else Controls.P1
			_result_line = _who(_winner) + " " + _verb(_winner, "WIN").replace("WINs", "WINS") + " THE TOSS"
			_step = Step.CHOOSE
			_flip_ms = FLIP_TIME
		Step.CHOOSE:
			var p1_receives := (_winner == Controls.P1) == first
			Session.player_return = p1_receives
			Session.cpu_return = not p1_receives
			_decision_line = _who(_winner) + " " + _verb(_winner, "elect") + (" to RECEIVE" if first else " to DEFER")
			_step = Step.SIDE
		Step.SIDE:
			var loser := 1 - _winner
			var p1_left := (loser == Controls.P1) == first
			Session.player_left = p1_left
			Session.player_right = not p1_left
			_side_line = _who(loser) + " " + _verb(loser, "start") + " on the " + ("LEFT" if first else "RIGHT")
			_step = Step.READY
	_cpu_wait = 1100
