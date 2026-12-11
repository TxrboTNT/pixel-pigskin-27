class_name PixelSprites
extends RefCounted
## Pixel-art players, built from layered 16x24 templates (head, torso, legs, arms, ball) and
## recolored for each team (home colors / road whites) and skin tone. Frames are composed on
## demand, scaled up 4x with hard pixels, and cached as textures.
##
## Views (8 directions): "back" (going up the field), "back34" (up and to the right), "side"
## (right), "front34" (down and to the right), "front" (toward the camera); the left-facing ones
## are mirrors. Legs: stand, run cycles (`run_frame`), crouch; a legs name ending in "_m" is
## that frame mirrored (the other stride). Arms (prefix fb / side / q for the 3/4 views): down,
## swing_a / swing_b, up, throw_back, throw_fwd, stiff, stance.
##
## Template characters:
##   . clear   o outline   H helmet  h helmet shade  S helmet stripe  m face mask  e dark (eyes)
##   K skin    k skin shade  J jersey  j jersey shade  T trim (pads, sleeves, belt)  P pants
##   p pants shade  W socks  C cleats  B ball  L laces

const W := 16
const H := 24
const UP := 4          # texture scale (hard pixels)

const HEAD := {
	"front": [
		"......oooo......",
		"....ooHHHHoo....",
		"...oHHHSSHHHo...",
		"..oHHHHSSHHHHo..",
		"..oHHmmmmmmHHo..",
		"..ohmeKKKKemho..",
		"...ohmkmmkmho...",
		"....oommmmoo....",
	],
	"back": [
		"......oooo......",
		"....ooHHHHoo....",
		"...oHHHSSHHHo...",
		"..oHHHHSSHHHHo..",
		"..oHHHHSSHHHHo..",
		"..ohHHHSSHHHho..",
		"...ohhHSSHhho...",
		"....oohhhhoo....",
	],
	"side": [
		".....ooooo......",
		"...ooHHHHHoo....",
		"..oSSSSSHHHHo...",
		"..oHHHHHHHHHHo..",
		"..ohHHHHHHmmmo..",
		"..ohhHHHHmeKmo..",
		"...ohhHHHmmmmo..",
		"....oohhhoomo...",
	],
	"front34": [
		"......ooooo.....",
		"....ooHHHHHo....",
		"...oHHSSHHHHo...",
		"..oHHHSSHHHHHo..",
		"..oHHHHSHmmmmo..",
		"..ohHHHHmeKKeo..",
		"...ohhHHmkmmko..",
		"....oohhommmo...",
	],
	"back34": [
		"......ooooo.....",
		"....ooHHHHHo....",
		"...oHHHHSSHHo...",
		"..oHHHHHHSSHHo..",
		"..oHHHHHHSSHHmo.",
		"..ohHHHHHSSHHmo.",
		"...ohhHHHHShhmo.",
		"....oohhhhhhoo..",
	],
}

const TORSO := {
	"front": [
		".ooTTTokkoTTToo.",
		"oTTJJJJJJJJJJTTo",
		"oTJJJJJJJJJJJJTo",
		".oJJJJJJJJJJJJo.",
		".ojJJJJJJJJJJjo.",
		"..ojJJJJJJJJjo..",
		"..oTTTTTTTTTTo..",
		"..oPPPPPPPPPPo..",
	],
	"back": [
		".ooTTTohhoTTToo.",
		"oTTJJJJJJJJJJTTo",
		"oTJJJJJJJJJJJJTo",
		".oJJJJJJJJJJJJo.",
		".ojJJJJJJJJJJjo.",
		"..ojJJJJJJJJjo..",
		"..oTTTTTTTTTTo..",
		"..oPPPPPPPPPPo..",
	],
	"side": [
		".....oTTJTo.....",
		"....oTJJJJTo....",
		"....oJJJJJJo....",
		"....oJJJJJJo....",
		"....ojJJJJJo....",
		"....ojJJJJjo....",
		"....oTTTTTTo....",
		"....oPPPPPPo....",
	],
	"front34": [
		"...ooTTokkoTToo.",
		"..oTTJJJJJJJJTo.",
		"..oTJJJJJJJJJTo.",
		"...oJJJJJJJJJo..",
		"...ojJJJJJJJJo..",
		"....ojJJJJJJjo..",
		"....oTTTTTTTTo..",
		"....oPPPPPPPPo..",
	],
	"back34": [
		"...ooTTohhoTToo.",
		"..oTTJJJJJJJJTo.",
		"..oTJJJJJJJJJTo.",
		"...oJJJJJJJJJo..",
		"...ojJJJJJJJJo..",
		"....ojJJJJJJjo..",
		"....oTTTTTTTTo..",
		"....oPPPPPPPPo..",
	],
}

const LEGS := {
	"fb_stand": [
		"..oPPPPooPPPPo..",
		"..oPPPo..oPPPo..",
		"..opPPo..oPPpo..",
		"...oWWo..oWWo...",
		"...oWWo..oWWo...",
		"...oWWo..oWWo...",
		"..oCCCo..oCCCo..",
		"..ooooo..ooooo..",
	],
	"fb_crouch": [
		"..oPPPPPPPPPPo..",
		".oPPPo....oPPPo.",
		".opPo......oPpo.",
		".oWWo......oWWo.",
		".oCCCo....oCCCo.",
		".ooooo....ooooo.",
		"................",
		"................",
	],
	"side_stand": [
		"....oPPPPPPo....",
		"....oPPPPPo.....",
		".....oPPPpo.....",
		".....oWWWo......",
		".....oWWWo......",
		".....oWWWo......",
		".....oCCCCo.....",
		".....oooooo.....",
	],
	"side_run0": [
		"....oPPPPPPo....",
		"...oPPpooPPPo...",
		"..oPPpo..oPPPo..",
		"..oWWo....oWWo..",
		".oWWo......oWWo.",
		".oCCo......oCCCo",
		".ooo.......ooooo",
		"................",
	],
	"side_run1": [
		"....oPPPPPPo....",
		"....oPPPPPPo....",
		"...oPPPopPPo....",
		"..oWWoo.oPPo....",
		"..oCCo..oWWo....",
		"..ooo...oWWo....",
		"........oCCCo...",
		"........ooooo...",
	],
	"side_run3": [
		"....oPPPPPPo....",
		"....oPPPPPPPo...",
		"....oPPo.oPPPo..",
		"....oPPo..oWWo..",
		"....oWWo..oCCo..",
		"....oWWo...ooo..",
		"...oCCCo........",
		"...ooooo........",
	],
	"back_run": [
		"..oPPPPooPPPPo..",
		"..oPPPo..oPPPo..",
		"..opPPo..oPPpo..",
		"..oCCCo..oWWo...",
		"..oCCCo..oWWo...",
		"..ooooo..oWWo...",
		".........oCCCo..",
		".........ooooo..",
	],
	"back_pass": [
		"..oPPPPooPPPPo..",
		"..oPPPo..oPPPo..",
		"..opPPo..oPPpo..",
		"...oWWo..oWWo...",
		"...oWWo..oWWo...",
		"...oCCo..oWWo...",
		"...ooo...oCCCo..",
		".........ooooo..",
	],
	"front_run": [
		"..oPPPPooPPPPo..",
		".oPPPPPo.oPPPo..",
		".opPPPPo.oPPpo..",
		"..oWWWo...oWWo..",
		"..oCCCo...oWWo..",
		"..ooooo...oWWo..",
		"..........oCCCo.",
		"..........ooooo.",
	],
	"front_pass": [
		"..oPPPPooPPPPo..",
		"..oPPPPo.oPPPo..",
		"..opPPPo.oPPpo..",
		"...oWWWo.oWWo...",
		"...oWWWo.oWWo...",
		"...oCCCo.oWWo...",
		"...ooooo.oCCCo..",
		".........ooooo..",
	],
	"fb_tuck": [
		"..oPPPPooPPPPo..",
		".oPPPPPooPPPPPo.",
		".opPPWWooWWPPpo.",
		"..oCCCo..oCCCo..",
		"..ooooo..ooooo..",
		"................",
		"................",
		"................",
	],
	"side_tuck": [
		"....oPPPPPPo....",
		"...oPPPPPPPPPo..",
		"..oWWpooooPPPo..",
		"..oCCo....oWWo..",
		"..ooo.....oCCCo.",
		"..........ooooo.",
		"................",
		"................",
	],
	"side_kick": [
		"....oPPPPPPPPoo.",
		"....oPPPoPPPPWWo",
		"....oPPo.ooooCCo",
		"....oWWo.....oo.",
		"....oWWo........",
		"....oWWo........",
		"...oCCCo........",
		"...ooooo........",
	],
}

## Arms: [x, y, rows] stamps (front/back views use two, the side view the near arm).
const ARMS := {
	"fb_down": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [13, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]]],
	"fb_swing_a": [[0, 11, ["oJo", "oKo", ".o."]], [13, 11, ["oJo", "oJo", "oKo", "oKo", "oKo", ".o."]]],
	"fb_swing_b": [[0, 11, ["oJo", "oJo", "oKo", "oKo", "oKo", ".o."]], [13, 11, ["oJo", "oKo", ".o."]]],
	"fb_up": [[0, 1, [".oKo", ".oKo", "oKo.", "oJo.", "oJo.", "oJo.", "oJo.", "oJo.", "oJo."]],
			[12, 1, ["oKo.", "oKo.", ".oKo", ".oJo", ".oJo", ".oJo", ".oJo", ".oJo", ".oJo"]]],
	"fb_throw_back": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [12, 1, ["oBBo", "oKKo", ".oKo", ".oJo", ".oJo", ".oJo", ".oJo", ".oJo", ".oJo"]]],
	"fb_throw_fwd": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [11, 3, ["oKo.", "oKo.", "oJo.", ".oJo", ".oJo", ".oJo", ".oJo"]]],
	"fb_stiff": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [13, 7, ["oKo", "oKo", "oJo", "oJo", "oJo"]]],
	"fb_stance": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [11, 11, [".oJo", ".oJo", ".oJo", ".oKo", ".oKo", ".oKo", "oKKo", "oooo"]]],
	"side_down": [[6, 9, ["oJo", "oJo", "oJo", "oKo", "oKo", ".o."]]],
	"side_swing_a": [[7, 9, ["oJJo.", ".oJJo", "..oKo", "..oKo", "...o."]]],
	"side_swing_b": [[3, 9, [".oJJo", "oJJo.", "oKo..", "oKo..", ".o..."]]],
	"side_up": [[8, 3, ["..oKo", ".oKKo", ".oJo.", "oJJo.", "oJo..", "oJo.."]]],
	"side_throw_back": [[2, 3, ["oBBo..", "oKKo..", ".oKo..", "..oJo.", "...oJo", "....oJ"]]],
	"side_throw_fwd": [[8, 3, ["...oKo", "..oKo.", ".oJo..", "oJo...", "oJo..."]]],
	"side_stiff": [[7, 9, ["oJJJJKKo", "oJJJJKKo", ".oooooo."]]],
	"side_stance": [[6, 9, ["oJo", "oJo", "oJo", "oJo", "oKo", "oKo", "oKo", "oKKo", "oooo"]]],
	# ---- the line: hand fighting and pass-rush moves (front view = the rusher coming at us) ----
	"fb_punch": [[1, 10, ["oJJo.", "oJKKo", ".oKKo", "..oo."]], [10, 10, [".oJJo", "oKKJo", "oKKo.", ".oo.."]]],
	"fb_bull": [[2, 11, ["oJJo..", ".oJKKo", "..oKKo", "...oo."]], [8, 11, ["..oJJo", "oKKJo.", "oKKo..", ".oo..."]]],
	"fb_swim": [[1, 10, ["oJJo.", "oJKKo", ".oKKo", "..oo."]], [9, 1, ["oKKo...", ".oKo...", "..oJo..", "...oJo.", "....oJo", "....oJo", "....oJo", "....oJo"]]],
	"fb_rip": [[1, 10, ["oJJo.", "oJKKo", ".oKKo", "..oo."]], [10, 4, ["oKKo.", "oKKo.", ".oJo.", ".oJo.", ".oJo.", ".oJJo", "..oJo"]]],
	"fb_club": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [3, 9, ["oKKoJJJJJJJo", ".oooooooooo."]]],
	"fb_chop": [[1, 10, ["oJJo.", "oJKKo", ".oKKo", "..oo."]], [6, 10, ["...oJJo", "..oJJo.", ".oJJo..", "oKKo...", ".oo...."]]],
	"fb_cross": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [3, 10, ["....oJJo", "...oJJo.", "..oJJo..", ".oJJo...", "oKKo....", ".oo....."]]],
	"fb_longarm": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [8, 9, ["oJJo.", "oKKKo", "oKKKo", ".ooo."]]],
	"bk_punch": [[0, 9, ["oJo", "oJo", ".o."]], [13, 9, ["oJo", "oJo", ".o."]]],
	"fb_catch_high": [[1, 1, ["..oKKo", "..oKo.", ".oJo..", ".oJo..", "oJo...", "oJo...", "oJo...", "oJo..."]], [9, 1, ["oKKo..", ".oKo..", "..oJo.", "..oJo.", "...oJo", "...oJo", "...oJo", "...oJo"]]],
	"fb_catch_chest": [[2, 9, ["oJJo..", ".oJJo.", "..oKKo", "...oo."]], [8, 9, ["..oJJo", ".oJJo.", "oKKo..", ".oo..."]]],
	"fb_catch_low": [[1, 11, ["oJo...", "oJo...", ".oJo..", "..oKKo", "...oo."]], [9, 11, ["...oJo", "...oJo", "..oJo.", "oKKo..", ".oo..."]]],
	"fb_onehand": [[0, 11, ["oJo", "oJo", "oKo", "oKo", ".o."]], [11, 0, ["oKKo", "oKo.", "oJo.", "oJo.", "oJo.", "oJo.", "oJo.", "oJo.", "oJo."]]],
	"bk_catch_chest": [[0, 9, ["oJo", "oJo", ".o."]], [13, 9, ["oJo", "oJo", ".o."]]],
	"bk_catch_low": [[0, 11, ["oJo", "oJo", "oKo", ".o."]], [13, 11, ["oJo", "oJo", "oKo", ".o."]]],
}
## Line poses seen from the side: the nearest existing pose.
const SIDE_ALIAS := {"side_punch": "side_stiff", "side_bull": "side_stiff", "side_longarm": "side_stiff",
		"side_swim": "side_up", "side_rip": "side_throw_fwd", "side_club": "side_swing_a", "side_chop": "side_swing_b",
		"side_cross": "side_swing_b", "side_catch_high": "side_up", "side_catch_chest": "side_stiff",
		"side_catch_low": "side_swing_a", "side_onehand": "side_up"}
## Where the ball sits in his hands for each catch pose: [sprite row, columns off center].
const HOLD := {"catch_high": [1.5, 0.0], "catch_chest": [10.5, 0.0], "catch_low": [14.0, 0.0], "onehand": [0.6, 5.0],
		"throw_fb": [1.6, 5.5], "throw_q": [1.6, 4.5], "throw_side": [3.6, -4.5]}

const BALL := ["oBBo", "BLLB", "oBBo"]
## The football on its own (in flight, on the tee, loose): laces up, and the spiral's other face.
const FOOTBALL := [
	["...oooooo...", ".ooBBBBBBoo.", "oBBBLLLLBBBo", "oBBBBBBBBBBo", ".oobbbbbboo.", "...oooooo..."],
	["...oooooo...", ".ooBBBBBBoo.", "oBBBBBBBBBBo", "oBBbbbbbbBBo", ".oobbbbbboo.", "...oooooo..."],
]

## 3x5 digits for jersey numbers.
const DIGITS := {
	"0": ["###", "#.#", "#.#", "#.#", "###"], "1": [".#.", "##.", ".#.", ".#.", "###"],
	"2": ["###", "..#", "###", "#..", "###"], "3": ["###", "..#", "###", "..#", "###"],
	"4": ["#.#", "#.#", "###", "..#", "..#"], "5": ["###", "#..", "###", "..#", "###"],
	"6": ["###", "#..", "###", "#.#", "###"], "7": ["###", "..#", ".#.", ".#.", ".#."],
	"8": ["###", "#.#", "###", "#.#", "###"], "9": ["###", "#.#", "###", "..#", "###"],
}

const SKIN := [[Color8(214, 168, 132), Color8(184, 136, 104)], [Color8(156, 104, 72), Color8(124, 80, 54)],
		[Color8(104, 66, 44), Color8(80, 50, 34)]]

static var _cache := {}


## The colors a team wears in a kit: "COLOR" its colors, "WHITE" road whites, "ALT" alternates.
static func palette(t: Team, kit: String, tone: int) -> Dictionary:
	var home := kit == "COLOR"
	var helmet: Color = t.primary if Gfx.luminance(t.primary) < 0.8 else t.alt
	var trim: Color = t.secondary
	if absf(Gfx.luminance(trim) - Gfx.luminance(t.primary)) < 0.12:
		trim = t.alt
	var jersey: Color = Session.jersey_color(t, kit)
	if kit == "WHITE":
		trim = t.primary if Gfx.luminance(t.primary) < 0.75 else t.alt
	elif kit == "ALT":
		trim = Color.WHITE if Gfx.luminance(jersey) < 0.55 else Color8(24, 24, 28)
	var pants: Color = (t.alt if Gfx.luminance(t.alt) > 0.45 else Color8(236, 236, 232)) if home else Color8(232, 232, 228)
	var num: Color = trim if kit != "WHITE" else (t.primary if Gfx.luminance(t.primary) < 0.75 else t.alt)
	var stripe: Color = Color.WHITE if Gfx.luminance(helmet) < 0.5 else trim
	var sk: Array = SKIN[tone % SKIN.size()]
	return {
		"o": Color8(24, 20, 26), "H": helmet, "h": helmet.darkened(0.32), "S": stripe, "m": Color8(176, 178, 186),
		"e": Color8(18, 18, 22), "K": sk[0], "k": sk[1], "J": jersey, "j": jersey.darkened(0.18), "T": trim,
		"P": pants, "p": pants.darkened(0.16), "W": t.primary if home else trim, "C": Color8(30, 30, 34),
		"B": Color8(130, 66, 28), "L": Color.WHITE, "N": num,
	}


## A frame: view, legs, arms, upper-body drop (crouching), the ball (carried / none), mirrored.
static func frame(t: Team, kit: String, tone: int, view: String, legs: String, arms: String, drop: int, ball: bool, flip: bool) -> ImageTexture:
	var key := "%s|%s|%d|%s|%s|%s|%d|%s|%s" % [t.abbr, kit, tone, view, legs, arms, drop, ball, flip]
	if _cache.has(key):
		return _cache[key]
	var pal := palette(t, kit, tone)
	var img := _compose(pal, view, legs, arms, drop, ball)
	if flip:
		img.flip_x()
	img.resize(W * UP, H * UP, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## The football sprite (frame 0 laces up, 1 turned away), 4x hard pixels.
static func football(f: int) -> ImageTexture:
	var key := "football|%d" % f
	if _cache.has(key):
		return _cache[key]
	var rows: Array = FOOTBALL[f % 2]
	var img := Image.create(12, rows.size(), false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var pal := {"o": Color8(40, 20, 8), "B": Color8(150, 78, 32), "b": Color8(112, 56, 22), "L": Color.WHITE}
	for y in rows.size():
		var line: String = rows[y]
		for x in line.length():
			if pal.has(line[x]):
				img.set_pixel(x, y, pal[line[x]])
	img.resize(12 * UP, rows.size() * UP, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## An official: black cap, black-and-white striped shirt, white knickers, black socks.
static func official(view: String, legs: String, arms: String, flip: bool) -> ImageTexture:
	var key := "ref|%s|%s|%s|%s" % [view, legs, arms, flip]
	if _cache.has(key):
		return _cache[key]
	var pal := {"o": Color8(24, 20, 26), "H": Color8(20, 20, 22), "h": Color8(40, 40, 44), "S": Color8(20, 20, 22),
			"m": Color8(214, 168, 132), "e": Color8(30, 24, 20), "K": Color8(214, 168, 132), "k": Color8(184, 136, 104),
			"J": Color8(246, 246, 246), "j": Color8(220, 220, 222), "T": Color8(20, 20, 22), "P": Color8(240, 240, 238),
			"p": Color8(210, 210, 210), "W": Color8(20, 20, 22), "C": Color8(20, 20, 22), "B": Color8(130, 66, 28), "L": Color.WHITE}
	var img := _compose(pal, view, legs, arms, 0, false)
	# The stripes.
	for y in range(8, 15):
		for x in W:
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.r > 0.8 and x % 2 == 0:
				img.set_pixel(x, y, Color8(20, 20, 22))
	if flip:
		img.flip_x()
	img.resize(W * UP, H * UP, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


const VIEWS := ["back", "back34", "side", "front34", "front"]


## Whether a view has a left-facing mirror image.
static func mirrored(view: String) -> bool:
	return view != "back" and view != "front"


## The arms prefix for a view: "fb" (front/back), "side", or "q" (3/4).
static func arm_prefix(view: String) -> String:
	if view == "side":
		return "side"
	return "q" if view.ends_with("34") else "fb"


## The standing legs for a view.
static func stand_legs(view: String) -> String:
	return "fb_stand" if arm_prefix(view) == "fb" else "side_stand"


## One frame of the run cycle (0-3): [legs, arms, bob]. Legs apart = in the air (high), legs
## passing under the body = landing (the body drops a pixel); the arms swing against the legs.
static func run_frame(view: String, cyc: int) -> Array:
	cyc = posmod(cyc, 4)
	var pre := arm_prefix(view)
	var arms := pre + ("_swing_a" if cyc < 2 else "_swing_b")
	var bob := cyc % 2
	if pre == "fb":
		var base := "back" if view == "back" else "front"
		return [[base + "_run", base + "_pass", base + "_run_m", base + "_pass_m"][cyc], arms, bob]
	return [["side_run0", "side_run1", "side_run0", "side_run3"][cyc], arms, bob]


## Builds one unscaled frame: back arm (side views), legs, torso, head, front arms, ball.
static func _compose(pal: Dictionary, view: String, legs: String, arms: String, drop: int, ball: bool) -> Image:
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var pre := arm_prefix(view)
	var mirror := legs.ends_with("_m")
	var lname := legs.trim_suffix("_m")
	if not LEGS.has(lname):
		lname = stand_legs(view)
	var behind := pre == "side" and arms == "side_swing_b"
	_stamp_rows(img, LEGS[lname], 0, 16 + (1 if lname == "fb_crouch" else 0), pal, mirror)
	if behind:
		_stamp_arms(img, arms, drop, pal)
	_stamp_rows(img, TORSO.get(view, TORSO["side"]), 0, 8 + drop, pal)
	_stamp_rows(img, HEAD.get(view, HEAD["side"]), 0, drop, pal)
	if not behind:
		_stamp_arms(img, arms, drop, pal, view.begins_with("back"))
	if ball:
		_stamp_rows(img, BALL, 11 if pre == "fb" else 10, 12 + drop, pal)
	return img


## The legs frame flipped left-right (for the other stride).
static func _stamp_rows(img: Image, rows: Array, x0: int, y0: int, pal: Dictionary, mirror: bool = false) -> void:
	for r in rows.size():
		var line: String = rows[r]
		for c in line.length():
			var ch := line[c]
			if ch == "." or ch == " ":
				continue
			var x := x0 + (line.length() - 1 - c if mirror else c)
			var y := y0 + r
			if x >= 0 and x < W and y >= 0 and y < H and pal.has(ch):
				img.set_pixel(x, y, pal[ch])


static func _stamp_arms(img: Image, arms: String, drop: int, pal: Dictionary, from_behind := false) -> void:
	arms = SIDE_ALIAS.get(arms, arms)
	# From behind, a pose with its own back version (hands hidden out front) uses it.
	if from_behind and (arms.begins_with("fb_") or arms.begins_with("q_")):
		var back_name := "bk_" + arms.substr(arms.find("_") + 1)
		if ARMS.has(back_name):
			arms = ("q_" if arms.begins_with("q_") else "fb_") + "@" + back_name
	if arms.begins_with("fb_@"):
		arms = arms.substr(4)
	if arms.begins_with("q_"):
		# 3/4 views: the front/back poses pulled in to the narrower body (far arm, near arm).
		var src := arms.substr(3) if arms.begins_with("q_@") else "fb_" + arms.substr(2)
		var l: Array = ARMS.get(src, ARMS["fb_down"])
		for k in l.size():
			_stamp_rows(img, l[k][2], l[k][0] + (2 if k == 0 else -1), l[k][1] + drop, pal)
		return
	for a in ARMS.get(arms, []):
		_stamp_rows(img, a[2], a[0], a[1] + drop, pal)


## The legs of a front/back run cycle (frame b is frame a mirrored).
static func legs_rows(name: String) -> Array:
	return LEGS[name]


## Draws a jersey number on a sprite drawn at (x, y) with `px` screen pixels per sprite pixel.
static func draw_number(g: Gfx, num: String, x: float, y: float, px: float, c: Color, drop: int) -> void:
	if num.length() == 0:
		return
	var digits := num.substr(0, 2)
	var tw := digits.length() * 4 - 1
	var sx := x + (W - tw) / 2.0 * px
	var sy := y + (10 + drop) * px
	for d in digits.length():
		var rows: Array = DIGITS.get(digits[d], [])
		for r in rows.size():
			var line: String = rows[r]
			for k in 3:
				if line[k] == "#":
					g.rect(sx + (d * 4 + k) * px, sy + r * px, px + 0.3, px + 0.3, c)


# ================================================================ the crowd

## A strip of fans (64 sprite pixels wide, 10 tall): heads and shirts, mostly in the home colors;
## frame 1 has more of them on their feet with their arms up.
static func crowd_strip(home: Team, variant: int, cheer: int) -> ImageTexture:
	var key := "crowd|%s|%d|%d" % [home.abbr if home != null else "", variant, cheer]
	if _cache.has(key):
		return _cache[key]
	var w := 64
	var h := 11
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color8(44, 46, 56))
	var rng := RandomNumberGenerator.new()
	rng.seed = variant * 7919 + (hash(home.abbr) if home != null else 0)
	var x := 0
	while x < w - 3:
		var shirt := Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.8), rng.randf_range(0.5, 0.95))
		if home != null and rng.randf() < 0.65:
			shirt = (home.primary if rng.randf() < 0.7 else home.secondary).lightened(rng.randf_range(-0.1, 0.15))
		var skin: Color = SKIN[rng.randi_range(0, 2)][0]
		var hair: Color = [Color8(30, 22, 16), Color8(80, 50, 30), Color8(200, 170, 110), Color8(20, 20, 20)][rng.randi_range(0, 3)]
		var up := rng.randf() < (0.55 if cheer == 1 else 0.12)
		var y0 := 3 if up else 4
		# Head (with hair or a cap), shirt, arms raised when cheering.
		img.set_pixel(x + 1, y0, hair)
		img.set_pixel(x + 2, y0, hair)
		img.set_pixel(x + 1, y0 + 1, skin)
		img.set_pixel(x + 2, y0 + 1, skin)
		for yy in range(y0 + 2, h):
			for xx in range(x, x + 4):
				img.set_pixel(xx, yy, shirt if yy < h - 1 else shirt.darkened(0.4))
		if up:
			img.set_pixel(x, y0, skin)
			img.set_pixel(x + 3, y0, skin)
			img.set_pixel(x, y0 + 1, shirt)
			img.set_pixel(x + 3, y0 + 1, shirt)
		x += 4 + (1 if rng.randf() < 0.25 else 0)
	img.resize(w * 3, h * 3, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## A grass tile (subtle blades and speckles), repeated across the field.
static func grass(light: bool) -> ImageTexture:
	var key := "grass|%s" % light
	if _cache.has(key):
		return _cache[key]
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var base := Color8(66, 132, 72) if light else Color8(58, 121, 65)
	var rng := RandomNumberGenerator.new()
	rng.seed = 17 if light else 29
	for y in n:
		for x in n:
			var v := rng.randf_range(-0.05, 0.05)
			var c := base.lightened(v) if v > 0 else base.darkened(-v)
			if rng.randf() < 0.06:
				c = base.lightened(0.12)
			elif rng.randf() < 0.05:
				c = base.darkened(0.14)
			img.set_pixel(x, y, c)
	img.resize(n * 4, n * 4, Image.INTERPOLATE_NEAREST)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
