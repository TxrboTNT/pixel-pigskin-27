class_name Controls
extends RefCounted
## Keyboard + gamepad controls. Every input becomes a "command" Dictionary:
##   {p: player (0/1, or -1 for shared keys), a: action, i: pick slot, src: "key"/"pad", dir: "up"/"down"}
##
##              KEYBOARD P1   KEYBOARD P2   GAMEPAD (controller 1 = P1, controller 2 = P2)
##   pick 1-3   Q W E         I O P         X  Y  B   (left, top, right face buttons)
##   prev page  A             J             LB / D-pad left
##   next page  D             L             RB / D-pad right
##   group/back S             K             D-pad up / down
##   timeout    X             M             LT
##   continue   SPACE                       A
##   box score  TAB                         View (Back)
##   player card R                           R3 (right stick click)
##   commentary  C                           (cycles voice + captions / voice / captions / off)
##   action mode G                           (play each snap yourself / sim it)
## Live plays (action mode): WASD / arrows / left stick move, SHIFT / RT sprint,
##   QB: 1-5 / (X)(Y)(B) RB LB throw to that receiver; ball carrier: SPACE / (A) juke;
##   defense: SPACE / (A) dive, Q / (X) switch to the defender nearest the ball
##   quit       ESC (twice)                 Start (twice)
## In a 1-player game every controller drives player 1. 2 players need a controller: with one,
## the keyboard is player 1 and the controller player 2; with two, controller 1 (and the
## keyboard) is player 1 and controller 2 is player 2. Sharing one keyboard isn't supported.

const P1 := 0
const P2 := 1

const OPTION_KEYS := [[KEY_Q, KEY_W, KEY_E], [KEY_I, KEY_O, KEY_P]]
const PREV_KEYS := [KEY_A, KEY_J]
const NEXT_KEYS := [KEY_D, KEY_L]
const TAB_KEYS := [KEY_S, KEY_K]
const TIMEOUT_KEYS := [KEY_X, KEY_M]

const OPTION_LABEL := [["Q", "W", "E"], ["I", "O", "P"]]
const PREV_LABEL := ["A", "J"]
const NEXT_LABEL := ["D", "L"]
const TAB_LABEL := ["S", "K"]
const TIMEOUT_LABEL := ["X", "M"]

## Gamepad labels. "(X)" style = round face button (drawn as a colored circle by KeyHint).
const PAD_PICK_LABEL := ["(X)", "(Y)", "(B)"]
const PAD_PREV_LABEL := "LB"
const PAD_NEXT_LABEL := "RB"
const PAD_TAB_LABEL := "DPAD-DOWN"
const PAD_TIMEOUT_LABEL := "LT"

const TRIGGER_PRESS := 0.6

## Last trigger state per device (to turn the analog trigger into a button press).
static var _lt_down := {}
static var _rt_down := {}
## Tests only: pretend this many controllers are connected (device ids 0..n-1).
static var fake_pads := 0


static func _pads() -> Array:
	if fake_pads > 0:
		return range(fake_pads)
	return Input.get_connected_joypads()


# ---------------------------------------------------------------- devices

## The joypad device that belongs to this player, or -1.
static func pad_for(player: int) -> int:
	var pads := _pads()
	if Session.vs_cpu:
		return pads[0] if player == P1 and pads.size() > 0 else -1
	if pads.size() == 1:
		return pads[0] if player == P2 else -1      # keyboard = P1, the controller = P2
	return pads[player] if player < pads.size() else -1


## Whether a 2-player game can be played (it needs at least one controller).
static func two_player_ok() -> bool:
	return _pads().size() >= 1


static func has_pad(player: int) -> bool:
	return pad_for(player) >= 0


static func player_of_device(device: int) -> int:
	if Session.vs_cpu:
		return P1
	var pads := _pads()
	if pads.size() == 1:
		return P2 if device == pads[0] else -1
	var idx := pads.find(device)
	return idx if idx >= 0 and idx < 2 else -1


# ---------------------------------------------------------------- hint labels
# Keycap markup for the hints, e.g. "[Q]" or "[(X)]" when the player is on a controller.

static func pick_cap(player: int, slot: int) -> String:
	return "[" + (PAD_PICK_LABEL[slot] if has_pad(player) else OPTION_LABEL[player][slot]) + "]"


static func picks_cap(player: int) -> String:
	return pick_cap(player, 0) + pick_cap(player, 1) + pick_cap(player, 2)


static func prev_cap(player: int) -> String:
	return "[" + (PAD_PREV_LABEL if has_pad(player) else PREV_LABEL[player]) + "]"


static func next_cap(player: int) -> String:
	return "[" + (PAD_NEXT_LABEL if has_pad(player) else NEXT_LABEL[player]) + "]"


static func tab_cap(player: int) -> String:
	return "[" + (PAD_TAB_LABEL if has_pad(player) else TAB_LABEL[player]) + "]"


static func timeout_cap(player: int) -> String:
	return "[" + (PAD_TIMEOUT_LABEL if has_pad(player) else TIMEOUT_LABEL[player]) + "]"


static func any_pad() -> bool:
	return _pads().size() > 0


## Menu direction of a command: arrows / D-pad, plus W (up) and S (down) on the keyboard.
## "" if it isn't a move.
static func nav(cmd: Dictionary) -> String:
	var dir: String = cmd.get("dir", "")
	match cmd.a:
		"SCROLL":
			return dir
		"TAB":
			return dir if dir != "" else "down"
		"PICK":
			if cmd.get("src", "") == "key" and int(cmd.i) == 1:
				return "up"
	return ""


## The second action in a menu: (Y) on a controller, E on the keyboard (W moves up there).
static func is_alt(cmd: Dictionary) -> bool:
	if cmd.a != "PICK":
		return false
	return int(cmd.i) == (1 if cmd.get("src", "") == "pad" else 2)


static func alt_cap() -> String:
	return "[(Y)]" if any_pad() else "[E]"


static func move_cap() -> String:
	return "[DPAD-UD]" if any_pad() else "[W] [S]"


## Opens / closes the player card.
static func card_cap() -> String:
	return "[R3]" if any_pad() else "[R]"


static func sim_cap() -> String:
	return "[RT]" if any_pad() else "[F]"


static func continue_cap() -> String:
	return "[(A)]" if any_pad() else "[SPACE]"


static func box_cap() -> String:
	return "[VIEW]" if any_pad() else "[TAB]"


static func quit_cap() -> String:
	return "[START]" if any_pad() else "[ESC]"


# ---------------------------------------------------------------- translation

## Turns an InputEvent into zero or more commands.
static func translate(event: InputEvent) -> Array:
	var out := []
	if event is InputEventKey:
		var k := event as InputEventKey
		if not k.pressed or k.echo:
			return out
		var code := k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		for p in 2:
			if p == P2 and not Session.vs_cpu and _pads().size() >= 1:
				continue          # 2 players: player 2 is on a controller, the keyboard is player 1's
			var slot: int = OPTION_KEYS[p].find(code)
			if slot >= 0:
				out.append({p = p, a = "PICK", i = slot, src = "key"})
			elif code == PREV_KEYS[p]:
				out.append({p = p, a = "PREV", src = "key"})
			elif code == NEXT_KEYS[p]:
				out.append({p = p, a = "NEXT", src = "key"})
			elif code == TAB_KEYS[p]:
				out.append({p = p, a = "TAB", src = "key"})
			elif code == TIMEOUT_KEYS[p]:
				out.append({p = p, a = "TIMEOUT", src = "key"})
		match code:
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER: out.append({p = -1, a = "CONTINUE", src = "key"})
			KEY_TAB: out.append({p = -1, a = "BOX", src = "key"})
			KEY_ESCAPE: out.append({p = -1, a = "QUIT", src = "key"})
			KEY_UP: out.append({p = -1, a = "SCROLL", dir = "up", src = "key"})
			KEY_DOWN: out.append({p = -1, a = "SCROLL", dir = "down", src = "key"})
			KEY_LEFT: out.append({p = -1, a = "SCROLL", dir = "left", src = "key"})
			KEY_RIGHT: out.append({p = -1, a = "SCROLL", dir = "right", src = "key"})
			KEY_1, KEY_KP_1: out.append({p = -1, a = "MODE", i = 1, src = "key"})
			KEY_2, KEY_KP_2: out.append({p = -1, a = "MODE", i = 2, src = "key"})
			KEY_3, KEY_KP_3: out.append({p = -1, a = "MODE", i = 3, src = "key"})
			KEY_4, KEY_KP_4: out.append({p = -1, a = "MODE", i = 4, src = "key"})
			KEY_5, KEY_KP_5: out.append({p = -1, a = "MODE", i = 5, src = "key"})
			KEY_G: out.append({p = -1, a = "ACTION", src = "key"})
			KEY_F: out.append({p = -1, a = "SIM", src = "key"})
			KEY_R: out.append({p = -1, a = "CARD", src = "key"})
			KEY_C: out.append({p = -1, a = "COMMENTARY", src = "key"})
			KEY_F3: out.append({p = -1, a = "DEBUG", src = "key"})
			KEY_F11: out.append({p = -1, a = "FULLSCREEN", src = "key"})
			KEY_F5, KEY_F6, KEY_F8, KEY_F9, KEY_F10: out.append({p = -1, a = "DEV", i = code, src = "key"})
	elif event is InputEventJoypadButton:
		var b := event as InputEventJoypadButton
		if not b.pressed:
			return out
		var p := player_of_device(b.device)
		match b.button_index:
			JOY_BUTTON_X: out.append({p = p, a = "PICK", i = 0, src = "pad"})
			JOY_BUTTON_Y: out.append({p = p, a = "PICK", i = 1, src = "pad"})
			JOY_BUTTON_B: out.append({p = p, a = "PICK", i = 2, src = "pad"})
			JOY_BUTTON_A: out.append({p = p, a = "CONTINUE", src = "pad"})
			JOY_BUTTON_LEFT_SHOULDER: out.append({p = p, a = "PREV", src = "pad", bumper = true})
			JOY_BUTTON_RIGHT_SHOULDER: out.append({p = p, a = "NEXT", src = "pad", bumper = true})
			JOY_BUTTON_DPAD_LEFT: out.append({p = p, a = "PREV", src = "pad"})
			JOY_BUTTON_DPAD_RIGHT: out.append({p = p, a = "NEXT", src = "pad"})
			JOY_BUTTON_DPAD_UP: out.append({p = p, a = "TAB", dir = "up", src = "pad"})
			JOY_BUTTON_DPAD_DOWN: out.append({p = p, a = "TAB", dir = "down", src = "pad"})
			JOY_BUTTON_BACK: out.append({p = p, a = "BOX", src = "pad"})
			JOY_BUTTON_START: out.append({p = p, a = "QUIT", src = "pad"})
			JOY_BUTTON_RIGHT_STICK: out.append({p = p, a = "CARD", src = "pad"})
	elif event is InputEventJoypadMotion:
		var m := event as InputEventJoypadMotion
		if m.axis == JOY_AXIS_TRIGGER_LEFT:
			var was: bool = _lt_down.get(m.device, false)
			var now := m.axis_value >= TRIGGER_PRESS
			_lt_down[m.device] = now
			if now and not was:
				out.append({p = player_of_device(m.device), a = "TIMEOUT", src = "pad"})
		elif m.axis == JOY_AXIS_TRIGGER_RIGHT:
			var was_r: bool = _rt_down.get(m.device, false)
			var now_r := m.axis_value >= TRIGGER_PRESS
			_rt_down[m.device] = now_r
			if now_r and not was_r:
				out.append({p = player_of_device(m.device), a = "SIM", src = "pad"})
	return out
