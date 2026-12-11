class_name Session
extends RefCounted
## Settings and state shared between screens (what the Java version kept in static
## fields on TeamSelection, Cointoss and Gameplay).

const P1 := 0
const P2 := 1

## Player 1's team (home). The engine calls it "player".
static var player_team: Team
## Player 2's team (away, or the CPU). The engine calls it "cpu".
static var cpu_team: Team
static var home_team: Team
static var away_team: Team
static var home_num := 1
## This game's uniforms: "COLOR" (team colors), "WHITE" (road whites), "ALT" (alternates).
## Picked on the jersey step before each game; the defaults never clash.
const KITS := ["COLOR", "WHITE", "ALT"]
const KIT_NAMES := {"COLOR": "TEAM COLORS", "WHITE": "ROAD WHITES", "ALT": "ALTERNATES"}
static var home_kit := "COLOR"
## Show the jersey step before each game (scripted screenshot runs turn it off).
static var kit_step := true
static var away_kit := "WHITE"
static var away_num := 2

## 1 player vs the CPU coach (player 2's side), or 2 players.
static var vs_cpu := true
## Index into CpuCoach.DIFFICULTIES.
static var difficulty := 1

## Player 1 starts on the left / right end (switches every quarter).
static var player_left := true
static var player_right := false
## Who receives the opening kick.
static var player_return := false
static var cpu_return := false

## Tells the game screen to start a fresh game instead of resuming (overtime).
static var new_game_requested := true
## True while the coin toss screen is showing for overtime.
static var overtime_toss := false

## Roster / depth chart screen: which team (1..32), which screen Back returns to, and
## whether it was last showing the depth chart.
static var roster_team_num := 1
static var roster_return := "teams"
static var roster_depth_mode := false

## F3: debug overlay.
static var debug := false
## True while playing a franchise game (the result goes back to the franchise).
static var franchise_game := false
## True while playing the franchise's All-Star Game (AC vs NC).
static var pro_bowl := false
## Who's broadcasting (the scorebug style; see Tv / Scorebug) and the game's day ("SUN", ...).
static var network := "CBS"
static var tv_day := "SUN"
## The broadcast the player picked: "AUTO" (the schedule's network; random in exhibitions)
## or one of Tv.NETS.
static var broadcast := "AUTO"
const BROADCASTS := ["AUTO", "CBS", "FOX", "FOX GOTW", "NBC", "ESPN", "PRIME", "NETFLIX"]
## FOX's America's Game of the Week (its national 4:25 PM game: its own open and badge).
static var fox_gotw := false
## The booth: 0 voice + captions, 1 voice only, 2 captions only, 3 off (see Commentary).
static var commentary := 3
## Action mode: you play each snap yourself (QB / ball carrier / a defender) instead of only
## calling the plays. G toggles it in a game.
static var action := true
## Action mode: how fast live plays run (1 = real time).
static var game_speed := 1.0


## Picks the game's network: the player's choice, else `auto`.
static func set_network(auto: String, day: String, time: String = "") -> void:
	if broadcast == "AUTO":
		network = auto
		tv_day = day
		fox_gotw = Tv.is_gotw(auto, day, time)
	else:
		network = "FOX" if broadcast == "FOX GOTW" else broadcast
		tv_day = {"NBC": "SUN", "ESPN": "MON", "PRIME": "THU"}.get(network, "SUN")
		fox_gotw = broadcast == "FOX GOTW"


static func next_broadcast() -> void:
	broadcast = BROADCASTS[(BROADCASTS.find(broadcast) + 1) % BROADCASTS.size()]


static func broadcast_label() -> String:
	if broadcast == "FOX GOTW":
		return "FOX (AMERICA'S GAME)"
	return "AUTO" if broadcast == "AUTO" else Tv.short_name(broadcast, "") + (" (" + broadcast + ")" if broadcast in ["NBC", "ESPN", "PRIME"] else "")


static func request_new_game() -> void:
	new_game_requested = true
	overtime_toss = false


static func difficulty_label() -> String:
	return CpuCoach.DIFFICULTIES[difficulty].label


## The kit a team is wearing this game.
static func kit_for(t: Team) -> String:
	return home_kit if t == home_team else away_kit


## The jersey color of a team in a kit.
static func jersey_color(t: Team, kit: String) -> Color:
	match kit:
		"WHITE":
			return Color8(242, 242, 240)
		"ALT":
			return alt_jersey(t)
	return t.primary


## The alternate: the team's second color if it reads as a jersey, otherwise a dark version
## of the main color.
static func alt_jersey(t: Team) -> Color:
	for c in [t.secondary, t.alt]:
		if Gfx.luminance(c) < 0.8 and _cdist(c, t.primary) > 0.3:
			return c
	return t.primary.darkened(0.5)


static func _cdist(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()


## Whether two jerseys are too alike to tell the teams apart.
static func kits_clash(home_k: String, away_k: String) -> bool:
	if home_team == null or away_team == null:
		return false
	return _cdist(jersey_color(home_team, home_k), jersey_color(away_team, away_k)) < 0.35


## Defaults for a new game: home in colors, visitors in white, changed if they still clash.
static func default_kits() -> void:
	home_kit = "COLOR"
	away_kit = "WHITE"
	fix_clash(true)


## If the kits clash, the side that isn't `keep_home` changes to the first one that doesn't.
static func fix_clash(keep_home: bool) -> void:
	if not kits_clash(home_kit, away_kit):
		return
	for k in KITS:
		if keep_home and not kits_clash(home_kit, k):
			away_kit = k
			return
		if not keep_home and not kits_clash(k, away_kit):
			home_kit = k
			return
