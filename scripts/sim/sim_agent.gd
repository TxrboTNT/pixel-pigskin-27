class_name SimAgent
extends RefCounted
## One player in the play simulation: where he is, how he moves (from his ratings) and
## what he's doing. Coordinates are yards: x across the field, y downfield from the line
## of scrimmage (the offense / kicking team goes toward +y).

var idx := 0
var off := true
var team: Team
var player: Player
## Alignment role (QB RB F X Y Z H A OL | DL LB CB NB S | K P H W G PP CV KR BL RU J PR).
var role := ""
var pos := Vector2.ZERO
var vel := Vector2.ZERO
## Top speed (yd/s) and acceleration (yd/s^2), from SPD / ACC.
var top := 7.0
var acc := 8.0
## How sharply he cuts (0..1, from AGI / COD and route running).
var cut := 0.6

## What he's doing (see PlaySim): qb, route, pass_block, run_block, lead, stalk, carry_path,
## carrier, rush, man, zone, spy, pursue, fit, track, field, kneel, stand ...
var task := "stand"
var route: Array = []
var route_i := 1
var route_code := ""
## Man coverage / spy target, zone landmark.
var man: SimAgent
var zone := Vector2.ZERO
var deep := false
## Blocking.
var engaged: SimAgent
var drive := Vector2(0, 1)
var block_target: SimAgent
var pull := false
## Timers (seconds).
var stun := 0.0
var shed_cool := 0.0
var tackle_cool := 0.0
var jam := 0.0
var read_delay := 0.5
var ball_react := 99.0
var rusher := false
var blitz := false
## Pass rush: his plan ([main move, counter]), the move he's working (and when it lands),
## when he can try the next one, a bull rush driving the blocker back, a speed rush arc.
var rush_plan: Array = []
var rush_move := ""
var rush_move_at := -1.0
var rush_move_start := -1.0
## Coming off a block: slipping past the blocker to this spot (no teleporting).
var slip_pt := Vector2.ZERO
var slip_until := -1.0
var rush_next := 0.0
var bull_until := -1.0
var speed_arc := false
## Line stunt: "crash" (slants into the next gap) or "loop" (comes around behind him);
## the gap point / loop waypoint; when the loop is done the line still has to pass him off.
var stunt := ""
var stunt_pt := Vector2.ZERO
var ghost_until := -1.0
var stunt_was := ""             # what he ran (the line's pass-off needs to know)
var passed_off := false
var down := false
## The move he's doing (for the action-mode animations): throw catch juke spin stiff hurdle
## dive tackle swat, and when it started (sim seconds).
var act := ""
var act_t := -9.0


func _init(i: int, is_off: bool, t: Team, pl: Player, r: String, p: Vector2) -> void:
	idx = i
	off = is_off
	team = t
	player = pl
	role = r
	pos = p
	if pl != null:
		top = 5.4 + (pl.r("SPD") - 50) * 0.11
		acc = 7.0 + (pl.r("ACC") - 50) * 0.09
		cut = clampf(0.25 + (pl.r("AGI") + pl.r("COD")) / 2.0 * 0.006, 0.3, 0.9)
		read_delay = clampf(0.22 + (100 - pl.r("PRC")) * 0.011, 0.25, 0.85)
	else:
		top = 6.5


func r(code: String) -> int:
	return player.r(code) if player != null else 50


func speed() -> float:
	return vel.length()


func is_free() -> bool:
	return engaged == null and stun <= 0.0 and not down
