class_name Presnap
extends RefCounted
## The few seconds between both calls locking in and the snap.
##
##   OFFENSE  pick 1: motion (cycles none / jet / orbit / short)
##            pick 2: audible (then pick 1-3 to choose a play from the same formation,
##                    group key to cancel)
##            pick 3: SNAP
##   DEFENSE  pick 1: line   (base / pinch / wide 9 / slant)
##            pick 2: linebackers (base / walk up / drop deep / QB spy)
##            pick 3: secondary   (base / press / off-bail / safety down)
##            stunt key: line stunt (none / T-E / E-T / tackle twist)
##
## Everything is visible on the field (it's all pre-snap alignment) except the audible,
## which only shows "AUDIBLE". A human offense snaps when it's ready; if the play clock runs
## out first it's delay of game. A CPU offense snaps on its own timing.

const DURATION_MS := 4500.0
## A motion takes this long to run across the formation.
const MOTION_MS := 1300.0

var g  # Game
var off_option: Option
var def_option: Option
var ms_left := DURATION_MS
var ms_total := 0.0
var motion := "NONE"
var motion_ms := 0.0
var dl := "NORMAL"
var lb := "NORMAL"
var db := "NORMAL"
var stunt := "NONE"
## Hand-controlled motion (action mode): his sideways speed right now (yd/s), for the snap.
var motion_vx := 0.0
var audible_open := false
var audibled := false
var audibles: Array = []    # OffPlay options
var done := false
## Recent changes for the field banner, newest last: {text, color, left}.
var log: Array = []
# CPU timing.
var _cpu_def_ms := -1.0
var _cpu_off_snap_ms := -1.0
var _cpu_off_motion_ms := -1.0
var _cpu_reacted_motion := false
var _cpu_audible_checked := false


func _init(game, off: Option, def: Option) -> void:
	g = game
	off_option = off
	def_option = def
	audibles = _audible_options()
	if Session.vs_cpu or g.supersim != "":
		var cpu_off: bool = g.is_cpu_controlled(_side(true))
		_cpu_def_ms = randf_range(300, 800) if not cpu_off else -1.0
		if cpu_off:
			_cpu_off_motion_ms = randf_range(200, 500) if randf() < 0.4 else -1.0
			# Give a human defense time to adjust (less in a hurry-up situation).
			_cpu_off_snap_ms = randf_range(400, 900) if g.coach_for(_side(true)).hurry() else randf_range(1000, 2200)


func off_play() -> OffPlay:
	return off_option.off_play


func def_play() -> DefPlay:
	return def_option.def_play if def_option != null else null


func def_call() -> DefensiveCall:
	var d := def_play()
	return d.call if d != null else null


## The offense is the computer's (it snaps on its own timing).
func offense_cpu() -> bool:
	return g.is_cpu_controlled(_side(true))


func _side(offense: bool) -> int:
	var off_p: int = Controls.P1 if g.player_ball else Controls.P2
	return off_p if offense else 1 - off_p


## Three audibles from the same formation: a run, a quick/screen pass and a shot, never
## the play already called.
func _audible_options() -> Array:
	var cur := off_play()
	var plays: Array = cur.formation.plays.filter(func(p): return p != cur and p.concept != "HailMary")
	var picks := []
	var groups := [
		func(p): return p.is_run(),
		func(p): return Matchup.type_of(p.concept) in [Matchup.Type.QUICK, Matchup.Type.SCREEN],
		func(p): return Matchup.type_of(p.concept) in [Matchup.Type.INTERMEDIATE, Matchup.Type.DEEP, Matchup.Type.PLAY_ACTION],
	]
	for grp in groups:
		for p in plays:
			if grp.call(p) and not picks.has(p):
				picks.append(p)
				break
	for p in plays:
		if picks.size() >= 3:
			break
		if not picks.has(p):
			picks.append(p)
	return picks


func _note(text: String, c: Color) -> void:
	log.append({text = text, color = c, left = 2600.0})
	while log.size() > 3:
		log.remove_at(0)


# ---------------------------------------------------------------- input

## A command from a human player (PICK i, TAB). Returns true if it was used.
func command(player: int, cmd: Dictionary) -> bool:
	if done:
		return false
	var offense := player == _side(true)
	if cmd.a == "TAB" and offense and audible_open:
		audible_open = false
		return true
	if cmd.a != "PICK":
		return false
	if offense:
		if audible_open:
			if cmd.i < audibles.size():
				_audible(audibles[cmd.i])
			audible_open = false
			return true
		match cmd.i:
			0: cycle_motion()
			1:
				if not audibled:
					audible_open = true
			2: snap()
	else:
		match cmd.i:
			0: set_dl(_next(Adjust.DL, dl))
			1: set_lb(_next(Adjust.LB, lb))
			2: set_db(_next(Adjust.DB, db))
	return true


static func _next(list: Array, cur: String) -> String:
	return list[(list.find(cur) + 1) % list.size()]


func cycle_motion() -> void:
	# Once a man is in motion he can't go back; cycling restarts the motion.
	motion = _next(Adjust.MOTIONS, motion)
	motion_ms = 0.0
	if motion != "NONE":
		_note(g.offense_team().abbr + ": " + Adjust.label(motion).to_upper(), Color8(150, 190, 255))
	_cpu_reacted_motion = false


func _audible(p: OffPlay) -> void:
	off_option = Option.of_off_play(p)
	audibled = true
	audibles = []
	_note(g.offense_team().abbr + ": AUDIBLE!", Color8(255, 200, 60))


func set_dl(v: String) -> void:
	dl = v
	_note(g.defense_team().abbr + " LINE: " + Adjust.label(v).to_upper(), Color8(240, 120, 110))


func set_lb(v: String) -> void:
	lb = v
	_note(g.defense_team().abbr + " LBs: " + Adjust.label(v).to_upper(), Color8(240, 120, 110))


## Line stunt (a separate call from the line shift, like a console game's stunt menu).
func set_stunt(v: String) -> void:
	stunt = v
	_note(g.defense_team().abbr + " LINE: " + ("NO STUNT" if v == "NONE" else Adjust.label(v).to_upper()), Color8(240, 120, 110))


func cycle_stunt() -> void:
	set_stunt(_next(Adjust.STUNTS, stunt))


func set_db(v: String) -> void:
	db = v
	_note(g.defense_team().abbr + " DBs: " + Adjust.label(v).to_upper(), Color8(240, 120, 110))


func snap() -> void:
	done = true


## The coverage family the motion revealed, for the offense ("" if none).
func motion_read() -> String:
	if motion_ms < MOTION_MS * 0.5:
		return ""
	return Adjust.motion_read(motion, def_call())


# ---------------------------------------------------------------- update

func tick(delta_ms: float) -> void:
	if done:
		return
	ms_left -= delta_ms
	ms_total += delta_ms
	if motion != "NONE":
		motion_ms += delta_ms
	for l in log:
		l.left -= delta_ms
	log = log.filter(func(l): return l.left > 0)
	if Session.vs_cpu or g.supersim != "":
		_cpu(delta_ms)
	if ms_left <= 0 and offense_cpu():
		done = true          # (a human snaps it himself; the play clock is his only limit)


func _cpu(_delta_ms: float) -> void:
	var temp: float = g.cpu_coach.diff_info().get("temperature", 0.5)
	var cpu_off: bool = g.is_cpu_controlled(_side(true))
	if not cpu_off:
		# CPU defense: set up once, then react to motion.
		if _cpu_def_ms >= 0 and ms_total >= _cpu_def_ms:
			_cpu_def_ms = -1.0
			_cpu_defend(temp)
		if motion != "NONE" and not _cpu_reacted_motion and motion_ms > 450:
			_cpu_reacted_motion = true
			if Session.difficulty > 0:
				_cpu_defend(temp)
		return
	# CPU offense.
	if _cpu_off_motion_ms >= 0 and ms_total >= _cpu_off_motion_ms:
		_cpu_off_motion_ms = -1.0
		motion = ["JET", "ORBIT", "SHORT"].pick_random()
		motion_ms = 0.0
		_note(g.offense_team().abbr + ": " + Adjust.label(motion).to_upper(), Color8(150, 190, 255))
	if not _cpu_audible_checked and Session.difficulty > 0 and ms_total > 700:
		_cpu_audible_checked = true
		var knows := motion_read() != ""
		var pick := Adjust.cpu_pick_audible(off_play(), audibles, def_call(), motion, dl, lb, db, knows)
		if pick != null:
			_audible(pick)
	if _cpu_off_snap_ms >= 0 and ms_total >= _cpu_off_snap_ms:
		snap()


func _cpu_defend(temp: float) -> void:
	var p_run: float = g.cpu_coach.expected_run_rate(off_play().formation.personnel)
	var pick: Array = Adjust.cpu_pick_defense(off_play().formation, def_call(), p_run, motion, temp * 0.6)
	if pick[0] != dl: set_dl(pick[0])
	if pick[1] != lb: set_lb(pick[1])
	if pick[2] != db: set_db(pick[2])
	# Line games on passing downs (good coaches mix them in; more on 3rd and long).
	if stunt == "NONE" and p_run < 0.5 and randf() < (0.45 if g.distance >= 7 and g.down >= 2 else 0.2):
		set_stunt(["TE", "ET", "TWIST"].pick_random())
