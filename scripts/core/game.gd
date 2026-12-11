class_name Game
extends RefCounted
## The game itself (no drawing; see GameScreen). Player 1 controls `Session.player_team`
## ("player" in the code), player 2 (or the CPU coach) controls `Session.cpu_team`.
## Before every snap the offense and the defense each lock in a call (hidden from the
## other player); when both are in, the play runs and the matchup between the two calls
## shifts the odds (see Matchup).

signal play_sound(sound_name: String)
signal overtime_toss_requested

const ALERT_MS := 5000.0
const MAX_ALERTS := 4

var player_ball := false
var cpu_ball := false
var fumble_changer := 0
var player_score := 0
var cpu_score := 0
var yardline := 35
var down := 1
var distance := 10
var trigger_kickoff := false
var safety_kickoff := false
var down_dist := ""
var field_pos := ""
var pat := false
var player_timeouts := 3
var cpu_timeouts := 3
## Situation: "ALL" (normal), "KICKOFF", "PAT" or "TWO POINT".
var play_filter := "ALL"
var message := ""
## Big fading alerts over the field: {text, color, left}.
var alerts: Array = []

# ---- play calling ----
var selectors: Array = []
var defense_call: DefensiveCall
var last_matchup: Matchup = Matchup.neutral()
var edge_adjust := 0
var current_play_name := ""
## The playbook calls for the current snap.
var current_off_play: OffPlay
var current_def_play: DefPlay
## Who carries on a run when the play overrides its engine's default ("QB" for read options).
var carrier_override := ""
## "KC: PA Read  vs  PHI: Cover 3" for the last snap.
var last_call_summary := ""
var delay_flagged := false
var cpu_coach: CpuCoach
var tendencies := Tendencies.new()
## Counts snaps (the CPU coach uses it to know a new play is being called).
var snap_count := 0

## Pre-snap phase (motions, audibles, adjustments) while it's running, else null.
var presnap: Presnap
## The adjustments of the snap being run: {motion, dl, lb, db} (empty = none).
var adjust := {}
## What happened on the last scrimmage snap, for the play view (filled by the engines).
var rec := {}
## The play view (alignment, then the animated play); stays up until the next snap.
var play_view: PlayView
## Time left in the play animation; the game waits (clock stopped) until it's done.
var anim_ms := 0.0
## Scoreboard values from before the snap, shown until the animation reveals the result.
var _display := {}
var _held_alerts: Array = []
## Lining up: both calls are in and the players are going to their spots.
var lineup := false
## This snap is no-huddle (the players sprint to the line, the ball is snapped fast).
var no_huddle := false
var _scrimmage_pending := false
## Real time since the last snap (outside the animation / lineup / pre-snap), and when
## the offense locked its call in that time (-1 = not locked).
var _since_play_ms := 0.0
var _off_lock_ms := -1.0

var clock: GameClock
var player_roster: Roster
var cpu_roster: Roster
var player_team: Team
var cpu_team: Team

# ---- outcome engines ----
var st: StatTrackers
var tc: TimeChange
var events: GameEvents
var run_engine: RunEngine
var pass_engine: PassEngine
var kicking: Kicking
var specials: SpecialPlays
var talent: Talent
var results: SimResults
var penalties: Penalties
## A flag the human has to decide on: {foul, before, after, accept, play_msg, chooser}.
var pending_penalty := {}
## The last call to show on screen: {title, lines, ms, color}.
var penalty_notice := {}
## Where the flag landed this snap (play coordinates) for the field: {snap, spot}.
var flag := {}
## Every flag this game: {name, off, accepted} (box score / tests).
var penalty_log: Array = []
## The last simulated play (for the play view and tests).
var last_sim: PlaySim

## In-game supersim: the CPU coaches both teams until a stopping point ("key" moment,
## end of "quarter", "half" or "game"). The game screen runs the clock faster meanwhile.
var supersim := ""
var sim_coach: CpuCoach            # coaches player 1 while simming
var drive_log: Array = []          # this drive's plays: {off_p1, start, end, cat}
var last_play := {}
## Action mode: the snap being played live, and what's needed to finish it.
var live_sim: PlaySim
var _live := {}
var _live_score := Callable()
## Action mode pre-snap: the defender the user is moving around (actor index), -1 if none.
var presnap_pick := -1
## Action mode pre-snap, on offense: the man the user can send in motion (D-pad picks him,
## the left stick moves him), -1 if none.
var offense_pick := -1
var _sim_stop := false
var _sim_q := 0


func _init() -> void:
	selectors = [PlaySelector.new(self, Controls.P1), PlaySelector.new(self, Controls.P2)]
	cpu_coach = CpuCoach.new(self)
	sim_coach = CpuCoach.new(self, Controls.P1)
	st = StatTrackers.new(self)
	tc = TimeChange.new(self)
	events = GameEvents.new(self)
	run_engine = RunEngine.new(self)
	pass_engine = PassEngine.new(self)
	kicking = Kicking.new(self)
	specials = SpecialPlays.new(self)
	talent = Talent.new(self)
	results = SimResults.new(self)
	penalties = Penalties.new(self)
	clock = GameClock.new(self)


## Puts every piece of per-game state back to its starting value.
func reset_game() -> void:
	live_sim = null
	presnap_pick = -1
	_live = {}
	player_team = Session.player_team
	cpu_team = Session.cpu_team
	player_roster = Roster.load_team(player_team.name)
	cpu_roster = Roster.load_team(cpu_team.name)
	clock = GameClock.new(self)
	player_score = 0
	cpu_score = 0
	down = 1
	distance = 10
	player_ball = false
	cpu_ball = false
	pat = false
	safety_kickoff = false
	player_timeouts = 3
	cpu_timeouts = 3
	play_filter = "ALL"
	message = ""
	defense_call = null
	last_matchup = Matchup.neutral()
	last_call_summary = ""
	snap_count = 0
	presnap = null
	play_view = null
	anim_ms = 0.0
	adjust = {}
	lineup = false
	no_huddle = false
	_held_alerts.clear()
	for s in selectors:
		s.clear()
	tendencies.reset()
	alerts.clear()
	supersim = ""
	drive_log.clear()
	last_play = {}
	# Fresh coaches: a coach remembers the role / snap it last called for, and a new game
	# starts at snap 0 again (a game quit during its opening kickoff would leave it "locked").
	cpu_coach = CpuCoach.new(self)
	sim_coach = CpuCoach.new(self, Controls.P1)


## Called when the game screen is entered (new game, or back from the overtime coin toss).
func enter() -> void:
	if Session.new_game_requested:
		reset_game()
		Session.new_game_requested = false
	if Session.overtime_toss:
		reset_timeouts(2)
	Session.overtime_toss = false
	down = 1
	distance = 10
	pat = false
	_set_ball()
	for s in selectors:
		s.clear()


func _set_ball() -> void:
	if Session.cpu_return:
		player_ball = true
		cpu_ball = false
	if Session.player_return:
		cpu_ball = true
		player_ball = false
	yardline = 35
	set_trigger_kickoff(true)


# ---------------------------------------------------------------- frame update

func update(delta_ms: float) -> void:
	for a in alerts:
		a.left -= delta_ms
	alerts = alerts.filter(func(a): return a.left > 0)
	if live_sim != null:
		# Action mode: the play is happening right now (the clocks wait; the result charges the time).
		live_sim.live_advance(delta_ms / 1000.0 * Session.game_speed)
		if _live.view != null:
			_live.view.follow_live(live_sim)
		for e in live_sim.events.slice(_live.get("seen", 0)):
			match e.type:
				"big_hit": add_alert("BIG HIT!", Color8(255, 120, 40))
				"interception": add_alert("INTERCEPTED!", Color8(255, 70, 60))
				"fumble": add_alert("FUMBLE!", Color8(255, 70, 60))
		_live.seen = live_sim.events.size()
		if live_sim.dead:
			_finish_live()
		return
	if lineup:
		# Breaking the huddle (or hurrying to the line): the clocks run.
		clock.tick(delta_ms)
		play_view.advance(delta_ms)
		if play_view.is_set():
			_finish_lineup()
		_update_down_and_distance_text()
		return
	if presnap != null:
		# Set: motions, audibles and adjustments run off the play clock.
		clock.tick(delta_ms)
		presnap.tick(delta_ms)
		if play_view != null:
			play_view.advance(delta_ms)
		if clock.play_clock <= 0:
			if presnap.offense_cpu():
				presnap.snap()          # the ball has to be snapped
			else:
				# Waited too long: delay of game, back to the huddle.
				var dog := Penalties._foul("DELAY_OF_GAME", "Delay of game", true, null, 5)
				dog.decidable = false
				presnap = null
				_presnap_foul(dog)
				return
		if presnap.done:
			_finish_presnap()
		_update_down_and_distance_text()
		return
	if play_view == null and Session.action and trigger_kickoff and supersim == "" and not clock.game_over:
		# Action mode starts on the field: the kickoff units run on while the calls are made.
		var ko_view := PlayView.new(self)
		ko_view.setup_kick("KICKOFF", null)
		play_view = ko_view
	if play_view != null:
		play_view.advance(delta_ms)
	if anim_ms > 0:
		# Watching the play. Time passes as it always did after a snap (and the next calls
		# can be made), but nothing is snapped until the play has been shown.
		anim_ms -= delta_ms
		if anim_ms <= 0:
			end_animation()
	if not penalty_notice.is_empty():
		penalty_notice.ms -= delta_ms
		if penalty_notice.ms <= 0:
			penalty_notice = {}
	if not pending_penalty.is_empty():
		return          # waiting on accept / decline (the clocks wait too)
	clock.tick(delta_ms)
	if clock.game_over and supersim != "":
		supersim = ""
	if not clock.game_over:
		_update_selectors()
		if supersim != "" and not animating() and not lineup and presnap == null and _human_has_call() and _sim_should_stop():
			stop_supersim()
		if Session.vs_cpu or supersim != "":
			cpu_coach.update(delta_ms)
		if supersim != "":
			sim_coach.update(delta_ms)
		if not animating():
			_since_play_ms += delta_ms
		var o := offense_selector()
		if o.is_locked():
			if _off_lock_ms < 0:
				_off_lock_ms = 0.0 if animating() else _since_play_ms
		else:
			_off_lock_ms = -1.0
		if not animating():
			_check_delay_of_game()
			if _ready_to_snap():
				_begin_snap()
	_update_down_and_distance_text()


func play_clock_negative() -> bool:
	return clock.play_clock < 0


## The clock keeps running but the quarter can't end while a snap is being set up or shown.
func clock_hold() -> bool:
	return lineup or presnap != null or animating()


## True while the play animation is running (results not shown yet).
func animating() -> bool:
	return anim_ms > 0


## Skips the rest of the play animation.
func end_animation() -> void:
	anim_ms = 0.0
	_display = {}
	for a in _held_alerts:
		alerts.append(a)
	_held_alerts.clear()
	while alerts.size() > MAX_ALERTS:
		alerts.remove_at(0)
	if play_view != null and play_view.phase == PlayView.Phase.PLAY:
		play_view.begin_after(rec)


## Both calls are in: the units line up (from the huddle, or sprinting in a no-huddle),
## then scrimmage plays get the pre-snap phase and kicks are snapped.
func _begin_snap() -> void:
	var o := offense_selector()
	var d := defense_selector()
	var off: Option = o.locked
	var def: Option = d.locked
	var prev := play_view
	var view := PlayView.new(self)
	_scrimmage_pending = false
	no_huddle = false
	match o.role:
		PlaySelector.Role.KICKING:
			view.onside_kick = off != null and off.code == Option.ONSIDE
			view.setup_kick("KICKOFF", prev)
		PlaySelector.Role.PAT:
			if off.code == Option.GO_FOR_TWO:
				_snap()      # just sets up the try; the play itself is the next snap
				return
			view.setup_kick("XP", prev)
		_:
			if off.off_play != null:
				_scrimmage_pending = def != null and def.def_play != null and not def.def_play.call.is_special_teams() \
						and (play_filter == "ALL" or play_filter == "TWO POINT")
				no_huddle = _is_no_huddle()
				view.setup_scrimmage(off, def, prev, no_huddle)
			else:
				match off.code:
					Option.FIELD_GOAL, Option.FAKE_FG_PASS, Option.FAKE_FG_RUN: view.setup_kick("FG", prev)
					Option.PUNT, Option.FAKE_PUNT_PASS, Option.FAKE_PUNT_RUN: view.setup_kick("PUNT", prev)
					_: view.setup_clock_play(Option.KNEEL if off.code == Option.KNEEL else Option.SPIKE, prev)
	play_view = view
	lineup = true
	if no_huddle:
		add_alert("NO HUDDLE!", Color8(255, 200, 60))


## Hurry-up: the offense called its play right away, or it's a two-minute drill.
func _is_no_huddle() -> bool:
	if play_filter != "ALL":
		return false
	var off_player: int = Controls.P1 if player_ball else Controls.P2
	var lead: int = (player_score - cpu_score) * (1 if player_ball else -1)
	var q: int = clock.quarter
	var secs: int = clock.game_seconds / GameClock.UNITS_PER_SECOND
	var drill: bool = clock.running and (((q == 2 or q == 4) and secs < 120 and lead <= 8) or (q == 4 and secs < 300 and lead < 0))
	# Only on a drive in progress (never the first snap after a kick or a change of possession).
	var prev := play_view
	if prev == null or prev.kind != "SCRIMMAGE" or prev.off_team != offense_team():
		return false
	if drill:
		return true
	if is_cpu_controlled(off_player):
		return false
	return _off_lock_ms >= 0 and _off_lock_ms < 3000.0


## Everyone is set: the play clock reads 15-20 (about 30 in a no-huddle); the game clock
## runs off the time the huddle and walk to the line took.
func _finish_lineup() -> void:
	lineup = false
	play_view.settle_lineup()
	var o := offense_selector()
	if o.role == PlaySelector.Role.OFFENSE and play_filter != "PAT":
		var target := randi_range(27, 32) if no_huddle else randi_range(15, 20)
		var target_units := target * GameClock.UNITS_PER_SECOND
		if clock.play_clock > target_units:
			var skip := clock.play_clock - target_units
			if clock.running:
				clock.game_seconds = maxi(GameClock.UNITS_PER_SECOND, clock.game_seconds - skip)
			clock.play_clock = target_units
	if _scrimmage_pending:
		var off: Option = o.locked
		var def: Option = defense_selector().locked
		# Third down: the home crowd's music, once the visiting offense is set at the line.
		if down == 3 and play_filter == "ALL" and supersim == "" and defense_team() == Session.home_team and randf() < 0.85:
			play_sound.emit("third_down")
		presnap = Presnap.new(self, off, def)
		var p1_live := not is_cpu_controlled(Controls.P1)
		presnap_pick = _default_presnap_pick() if Session.action and (two_humans() or (not player_ball and p1_live)) else -1
		offense_pick = _default_offense_pick() if Session.action and (two_humans() or (player_ball and p1_live)) and play_filter == "ALL" else -1
		current_off_play = off.off_play
		current_def_play = def.def_play
		play_view.attach_presnap(presnap)
		return
	_snap()


func _finish_presnap() -> void:
	var ps := presnap
	presnap = null
	offense_pick = -1
	# Somebody jumped: dead ball, no play.
	var pre := penalties.roll_presnap()
	if not pre.is_empty():
		_presnap_foul(pre)
		return
	offense_selector().locked = ps.off_option     # an audible replaces the call
	adjust = {motion = ps.motion, dl = ps.dl, lb = ps.lb, db = ps.db, stunt = ps.stunt, motion_vx = ps.motion_vx}
	_snap()
	adjust = {}


## Swaps the scoreboard to its pre-snap values while the animation runs (on = true), and
## back (on = false). Used by the game screen around drawing.
func show_presnap_scoreboard(on: bool) -> void:
	if _display.is_empty():
		return
	var keys := ["yardline", "down", "distance", "player_score", "cpu_score", "player_ball", "cpu_ball", "down_dist", "field_pos", "message"]
	for k in keys:
		var cur = get(k)
		set(k, _display[k])
		_display[k] = cur
	var ck := ["game_seconds", "play_clock", "quarter"]
	for k in ck:
		var cur2 = clock.get(k)
		clock.set(k, _display["clock_" + k])
		_display["clock_" + k] = cur2


## Which sheet each player should be on, based on the situation.
func _update_selectors() -> void:
	var offense: PlaySelector.Role
	var defense: PlaySelector.Role
	if clock.quarter_transition or clock.game_over:
		offense = PlaySelector.Role.NONE
		defense = PlaySelector.Role.NONE
	elif trigger_kickoff:
		offense = PlaySelector.Role.KICKING    # the team "with the ball" kicks off
		defense = PlaySelector.Role.RECEIVING
	elif play_filter == "PAT":
		offense = PlaySelector.Role.PAT
		defense = PlaySelector.Role.WAITING
	else:
		offense = PlaySelector.Role.OFFENSE
		defense = PlaySelector.Role.DEFENSE
	offense_selector().set_role(offense)
	defense_selector().set_role(defense)


func selector(player: int) -> PlaySelector:
	return selectors[player]


func offense_selector() -> PlaySelector:
	return selectors[Controls.P1] if player_ball else selectors[Controls.P2]


func defense_selector() -> PlaySelector:
	return selectors[Controls.P2] if player_ball else selectors[Controls.P1]


func team_of(player: int) -> Team:
	return player_team if player == Controls.P1 else cpu_team


func offense_team() -> Team:
	return player_team if player_ball else cpu_team


func defense_team() -> Team:
	return cpu_team if player_ball else player_team


func _ready_to_snap() -> bool:
	var o := offense_selector()
	var d := defense_selector()
	if o.role == PlaySelector.Role.NONE:
		return false
	return (o.is_locked() or o.is_passive()) and (d.is_locked() or d.is_passive()) and (o.is_locked() or d.is_locked())


## Both calls are in: run the play.
func _snap() -> void:
	var o := offense_selector()
	var d := defense_selector()
	var off: Option = o.locked
	var def: Option = d.locked
	var off_team := offense_team()
	var def_team := defense_team()
	if o.role == PlaySelector.Role.OFFENSE:
		_accelerated_clock()
	delay_flagged = false
	penalty_notice = {}
	play_sound.emit("stop_third_down")     # the music cuts out at the snap
	snap_count += 1
	_since_play_ms = 0.0
	_off_lock_ms = -1.0
	rec = {kind = "", start = yardline, off_is_player = player_ball, carrier = null, target = null,
			tackler = null, sacker = null, picker = null, returner = null, gain = 0, air = 0, td = false, fumble = false}
	var view := play_view
	var display := {yardline = yardline, down = down, distance = distance, player_score = player_score,
			cpu_score = cpu_score, player_ball = player_ball, cpu_ball = cpu_ball, down_dist = down_dist,
			field_pos = field_pos, message = "",
			clock_game_seconds = clock.game_seconds, clock_play_clock = clock.play_clock, clock_quarter = clock.quarter}
	var alerts_before := alerts.size()
	var sim: PlaySim = null
	match o.role:
		PlaySelector.Role.KICKING:
			var hands := def != null and def.code == Option.HANDS_TEAM
			last_call_summary = off_team.abbr + ": " + off.name + "   vs   " + def_team.abbr + ": " + ("-" if def == null else def.name)
			defense_call = null
			last_matchup = Matchup.neutral()
			down = 1
			distance = 10
			var how := "deep"
			match off.code:
				Option.ONSIDE: how = "onside"
				Option.SQUIB: how = "squib"
				Option.SAFETY_KICK: how = "free"
			var spot := 20 if safety_kickoff else 35
			var kicker: Player = offense_roster().p if safety_kickoff else offense_roster().k
			sim = PlaySim.new(self)
			sim.setup_kick(view, "KICKOFF", {how = how, hands = hands})
			var ko_sim := sim
			var score_ko := func() -> Dictionary:
				safety_kickoff = false
				set_trigger_kickoff(false)
				return _score_flagged(ko_sim, "KICKOFF", func() -> Dictionary: return results.kickoff(ko_sim, kicker, spot))
			if _live_ok_kick():
				_go_live(sim, score_ko, how != "onside")
			else:
				sim.run()
				rec = score_ko.call()
		PlaySelector.Role.PAT:
			last_call_summary = off_team.abbr + ": " + off.name
			defense_call = null
			last_matchup = Matchup.neutral()
			if off.code == Option.GO_FOR_TWO:
				play_filter = "TWO POINT"
				yardline = 98
				down = 1
				distance = 2
				set_message(off_team.name + " are going for two!")
			else:
				sim = PlaySim.new(self)
				sim.setup_kick(view, "XP", {})
				var xp_sim := sim
				var xk: Player = offense_roster().k
				var score_xp := func() -> Dictionary: return results.extra_point(xp_sim, xk)
				if _live_ok_kick():
					_go_live(sim, score_xp, true)
				else:
					sim.run()
					rec = score_xp.call()
		_:
			sim = run_calls(off, def, view)
	if sim != null and sim.live:
		# Action mode: the snap is played live (see update()); it's scored when the whistle blows.
		live_sim = sim
		_live = {display = display, alerts_before = alerts_before, o = o, d = d, view = view, score = _live_score}
		_live_score = Callable()
		if view != null:
			view.follow_live(sim)
		return
	last_sim = sim
	_log_play(display)
	o.after_snap()
	d.after_snap()
	# Show the simulated play; hold the result until the animation reaches it.
	if view != null and sim != null:
		view.play_sim(sim, rec)
		anim_ms = view.duration + 350.0
		_display = display
		_held_alerts = alerts.slice(alerts_before)
		alerts = alerts.slice(0, alerts_before)
	elif view != null:
		view.begin_after(rec)


# ---------------------------------------------------------------- action mode (live plays)

## Marks a sim as live: it runs in real time (update()), `score` turns it into the play's result.
## meter: the user's kicker uses the kick meter (only when the user is the kicking team).
func _go_live(sim: PlaySim, score: Callable, meter: bool) -> void:
	sim.live = true
	sim.human_off = player_ball
	sim.wait_meter = meter and player_ball
	if two_humans():
		# 2 players: the offense (and the kicker) and the defense (and the returner) are both live.
		sim.wait_meter = meter
		sim.enable_two_humans()
	_live_score = score


## The defender the user starts with before the snap: a linebacker near the middle.
func _default_presnap_pick() -> int:
	var best := -1
	var bs := INF
	if play_view == null:
		return -1
	for i in play_view.actors.size():
		var a: PlayView.Actor = play_view.actors[i]
		if a.off:
			continue
		var s: float = absf(a.home.x) + absf(a.home.y - 5.0) * 1.3 - (4.0 if a.role == "LB" else 0.0)
		if s < bs:
			bs = s
			best = i
	return best


## Pre-snap: switch to the next defender across the formation (dir +1 = to the right).
func cycle_presnap_pick(dir: int = 1) -> void:
	if play_view == null or presnap_pick < 0:
		return
	var defs := []
	for i in play_view.actors.size():
		if not play_view.actors[i].off:
			defs.append(i)
	defs.sort_custom(func(a, b): return play_view.actors[a].pos.x < play_view.actors[b].pos.x)
	var k := defs.find(presnap_pick)
	presnap_pick = defs[posmod(k + dir, defs.size())]


const MOTION_ROLES := ["X", "Y", "Z", "H", "A", "F", "RB"]


## The receivers / tight ends / backs who can go in motion, left to right.
func _motion_eligible() -> Array:
	var out := []
	if play_view == null:
		return out
	for i in play_view.actors.size():
		var a: PlayView.Actor = play_view.actors[i]
		if a.off and a.role in MOTION_ROLES:
			out.append(i)
	out.sort_custom(func(a, b): return play_view.actors[a].pos.x < play_view.actors[b].pos.x)
	return out


## Starts on the slot / tight end nearest the ball (the usual motion man).
func _default_offense_pick() -> int:
	var best := -1
	var bs := INF
	for i in _motion_eligible():
		var a: PlayView.Actor = play_view.actors[i]
		var s: float = absf(a.home.x) + (30.0 if a.role in ["RB", "F"] else 0.0)
		if s < bs:
			bs = s
			best = i
	return best


## D-pad left / right: the next eligible man that way. The one in motion (if any) sets.
func cycle_offense_pick(dir: int) -> void:
	var el := _motion_eligible()
	if el.is_empty() or offense_pick < 0:
		return
	var k := el.find(offense_pick)
	offense_pick = el[posmod(k + dir, el.size())] if k >= 0 else el[0]
	if presnap != null:
		presnap.motion_vx = 0.0


## Left stick: run the picked man in motion along the line (he steps off the ball first;
## motion is sideways or back, never toward the line). Let go and he sets.
func move_offense_pick(mx: float, dt: float) -> void:
	if play_view == null or presnap == null or offense_pick < 0 or offense_pick >= play_view.actors.size():
		return
	var a: PlayView.Actor = play_view.actors[offense_pick]
	if absf(mx) < 0.25:
		presnap.motion_vx = 0.0
		return
	var vx := signf(mx) * lerpf(3.5, 6.0, clampf(absf(mx), 0.0, 1.0))      # jogging, not sprinting
	var p: Vector2 = a.home + a.shift
	p.x = clampf(p.x + vx * dt, -24.0, 24.0)
	if p.y > -1.2:
		p.y = move_toward(p.y, -1.3, 5.0 * dt)       # off the line of scrimmage
	a.shift = p - a.home
	if presnap.motion != "MANUAL":
		presnap.motion = "MANUAL"
		presnap.motion_ms = 0.0
		presnap._note(offense_team().abbr + ": MOTION", Color8(150, 190, 255))
	presnap.motion_vx = vx
	play_view.motion_actor = a


## Pre-snap: move the user's defender (field yards; stays on his side of the ball).
func move_presnap_pick(delta: Vector2) -> void:
	if play_view == null or presnap_pick < 0 or presnap_pick >= play_view.actors.size():
		return
	var a: PlayView.Actor = play_view.actors[presnap_pick]
	var p: Vector2 = a.home + a.shift + delta
	p.x = clampf(p.x, -25.5, 25.5)
	p.y = clampf(p.y, 1.0, 22.0)
	a.shift = p - a.home


## Kicks (kickoffs, punts, field goals, extra points) are live in action mode too.
func _live_ok_kick() -> bool:
	return Session.action and supersim == "" and not is_cpu_controlled(Controls.P1)


## Action mode: the user plays the snap (P1's side), unless simming or it's a special play.
func _live_ok() -> bool:
	return Session.action and supersim == "" and (play_filter == "ALL" or play_filter == "TWO POINT") \
			and not is_cpu_controlled(Controls.P1)


## The whistle blew on a live play: score it and carry on like a simulated snap.
func _finish_live() -> void:
	var sim := live_sim
	live_sim = null
	presnap_pick = -1
	rec = _live.score.call()
	current_off_play = null
	current_def_play = null
	carrier_override = ""
	last_sim = sim
	_log_play(_live.display)
	_live.o.after_snap()
	_live.d.after_snap()
	var view: PlayView = _live.view
	if view != null:
		view.play_sim(sim, rec)
		view.finish()
		# A beat on the result before the after-play (longer for the plays you need to see:
		# a pick, a fumble, a touchdown, a pass knocked away).
		var big: bool = rec.get("kind", "") == "int" or rec.get("td", false) or rec.get("fumble", false) \
				or sim.result.get("broken_up") is SimAgent
		anim_ms = 2600.0 if big else 1900.0
		_display = _live.display
		_held_alerts = alerts.slice(_live.alerts_before)
		alerts = alerts.slice(0, _live.alerts_before)
	_live = {}


# ---------------------------------------------------------------- penalties

const _PEN_FIELDS := Penalties.STATE_FIELDS


func _snapshot() -> Dictionary:
	var st := {}
	for k in _PEN_FIELDS:
		st[k] = get(k)
	var stats := {}
	for ro in [player_roster, cpu_roster]:
		for pl in ro.all_players:
			var vals := []
			for f in Penalties.STAT_FIELDS:
				vals.append(pl.get(f))
			stats[pl] = vals
	st.stats = stats
	return st


func _restore(st: Dictionary) -> void:
	for k in _PEN_FIELDS:
		set(k, st[k])
	var stats: Dictionary = st.get("stats", {})
	for pl in stats:
		var vals: Array = stats[pl]
		for i in Penalties.STAT_FIELDS.size():
			pl.set(Penalties.STAT_FIELDS[i], vals[i])


## Scores a play, checking for flags: the play's result applies first (that's "decline");
## accepting rewinds it and enforces the foul instead.
func _score_flagged(sim: PlaySim, kind: String, score: Callable) -> Dictionary:
	var f := {}
	match kind:
		"SCRIMMAGE": f = penalties.roll_scrimmage(sim)
		"PUNT": f = penalties.roll_punt(sim)
		"KICKOFF": f = penalties.roll_kickoff(sim)
	if f.is_empty():
		return score.call()
	var b := _snapshot()
	var r: Dictionary = score.call()
	var a := _snapshot()
	a.erase("stats")
	var spot := Vector2.ZERO
	for ag in sim.agents:
		if f.player != null and ag.player == f.player:
			spot = ag.pos
	flag = {snap = snap_count, spot = spot}
	var pen := {foul = f, before = b, after = a, accept = penalties.accept_state(f, b, a), play_msg = message}
	clock.stop_clock()
	if not f.decidable:
		_apply_penalty(pen, true)
		return r
	var p1_chooses: bool = (not b.player_ball) if f.off else b.player_ball
	var chooser := Controls.P1 if p1_chooses else Controls.P2
	if is_cpu_controlled(chooser):
		_apply_penalty(pen, Penalties.best_choice(f, pen.accept, a, b))
	else:
		pen.chooser = chooser
		pending_penalty = pen
	return r


## The human's call on a pending flag.
func decide_penalty(accept: bool) -> void:
	if pending_penalty.is_empty():
		return
	var pen := pending_penalty
	pending_penalty = {}
	_apply_penalty(pen, accept)


func _apply_penalty(pen: Dictionary, accept: bool) -> void:
	var f: Dictionary = pen.foul
	var b: Dictionary = pen.before
	penalty_log.append({name = f.name, id = f.id, off = f.off, accepted = accept, p1_off = b.player_ball})
	var call := Penalties.call_text(f, self, b)
	var result := ""
	if accept:
		if not f.get("return_foul", false):
			_restore(b)
		for k in _PEN_FIELDS:
			if pen.accept.has(k):
				set(k, pen.accept[k])
		clock.set_play_clock(40)
		result = Penalties.describe(pen.accept, b, self)
		set_message("%s. %s. %s." % [call, Penalties.terms(f, b), result])
		# The play's "Gain of 7" doesn't stand.
		alerts.clear()
		_held_alerts = []
	else:
		result = Penalties.describe(pen.after, b, self)
		set_message("%s  (%s declined)" % [pen.play_msg, f.name])
	penalty_notice = {title = "PENALTY" if f.id != "OFFSETTING" else "OFFSETTING PENALTIES", ms = 4200.0,
			lines = [call, (Penalties.terms(f, b) if accept else "Declined: the play stands"), result],
			color = Color8(255, 214, 40) if accept else Color8(200, 200, 210)}
	last_play["penalty"] = f.name + (" (accepted)" if accept else " (declined)")
	_update_down_and_distance_text()


## A false start / offside: whistle, walk it off, back to the huddle.
func _presnap_foul(f: Dictionary) -> void:
	penalty_log.append({name = f.name, id = f.id, off = f.off, accepted = true, p1_off = player_ball})
	snap_count += 1           # a "no play" still ends this snap for the coaches (they call the next one)
	var b := _snapshot()
	b.erase("stats")
	var acc := penalties.accept_state(f, b, b)
	for k in _PEN_FIELDS:
		set(k, acc[k])
	play_sound.emit("stop_third_down")
	current_off_play = null
	current_def_play = null
	presnap_pick = -1
	offense_pick = -1
	if play_view != null:
		play_view.begin_after({kind = ""})
	offense_selector().after_snap()
	defense_selector().after_snap()
	clock.stop_clock()
	clock.set_play_clock(40)
	var call := Penalties.call_text(f, self, b)
	set_message("%s. %s." % [call, Penalties.terms(f, b)])
	penalty_notice = {title = "PENALTY", ms = 3800.0, lines = [call, Penalties.terms(f, b) + " (dead ball)", Penalties.describe(acc, b, self)],
			color = Color8(255, 214, 40)}
	_update_down_and_distance_text()


## Accelerated clock (like console football games): with the clock running, an offense that isn't hurrying
## uses most of the play clock before the snap (snapping with 4-10 seconds left, 1-3 when
## protecting a late lead), so a game has a realistic ~150 snaps without real-time waiting.
func _accelerated_clock() -> void:
	if not clock.running or play_filter != "ALL" or no_huddle:
		return
	var q: int = clock.quarter
	var secs: int = clock.game_seconds / GameClock.UNITS_PER_SECOND
	var lead: int = (player_score - cpu_score) * (1 if player_ball else -1)
	if ((q == 2 or q == 4) and secs < 120 and lead <= 8) or (q == 4 and secs < 300 and lead < 0):
		return          # two-minute drill
	var left := randi_range(4, 10)
	if q >= 4 and lead > 0 and secs < 300:
		left = randi_range(1, 3)
	var units := left * GameClock.UNITS_PER_SECOND
	if clock.play_clock > units:
		clock.game_seconds = maxi(GameClock.UNITS_PER_SECOND, clock.game_seconds - (clock.play_clock - units))
		clock.play_clock = units


## Runs a scrimmage snap from the two locked calls (offensive play or special, defensive
## call) through the play simulation.
func run_calls(off: Option, def: Option, view: PlayView) -> PlaySim:
	# Remember the human's run/pass habits (the CPU defense learns them on harder levels).
	if Session.vs_cpu and supersim == "" and player_ball and off.off_play != null and play_filter == "ALL":
		tendencies.record(down, distance, off.off_play.is_run())
	var off_team := offense_team()
	var def_team := defense_team()
	rec = {kind = "", start = yardline, off_is_player = player_ball, carrier = null, target = null,
			tackler = null, sacker = null, picker = null, gain = 0, air = 0, td = false, fumble = false}
	current_def_play = null if def == null else def.def_play
	defense_call = null if current_def_play == null else current_def_play.call
	current_off_play = off.off_play
	var off_text := off.name
	if off.off_play != null:
		off_text = off.off_play.formation.name + " - " + off.name + " (" + off.off_play.formation.personnel.code() + ")"
	var def_text := "-"
	if current_def_play != null:
		def_text = current_def_play.name if current_def_play.formation.pkg.id == "SPECIAL" \
				else current_def_play.formation.name + " - " + current_def_play.name
	last_call_summary = off_team.abbr + ": " + off_text + "   vs   " + def_team.abbr + ": " + def_text
	last_matchup = Matchup.neutral()
	var sim := PlaySim.new(self)
	var ro := offense_roster()
	if off.off_play != null:
		sim.setup_scrimmage(view, off.off_play, current_def_play, adjust)
		if _live_ok():
			# Action mode: the play runs in real time with the user in control (see update()).
			var sc_sim := sim
			_go_live(sim, func() -> Dictionary: return results.two_point(sc_sim) if play_filter == "TWO POINT" \
					else _score_flagged(sc_sim, "SCRIMMAGE", func() -> Dictionary: return results.scrimmage(sc_sim)), false)
			if presnap_pick >= 0 and presnap_pick < sim.agents.size() and not player_ball:
				sim._def_pick = sim.agents[presnap_pick]       # the defender the user lined up
			return sim
		sim.run()
		var sm := sim
		rec = results.two_point(sim) if play_filter == "TWO POINT" \
				else _score_flagged(sim, "SCRIMMAGE", func() -> Dictionary: return results.scrimmage(sm))
	else:
		match off.code:
			Option.FIELD_GOAL:
				sim.setup_kick(view, "FG", {})
				var fg_sim := sim
				var score_fg := func() -> Dictionary: return results.field_goal(fg_sim, ro.k)
				if _live_ok_kick():
					_go_live(sim, score_fg, true)
					return sim
				sim.run()
				rec = score_fg.call()
			Option.PUNT:
				sim.setup_kick(view, "PUNT", {})
				var pt_sim := sim
				var score_pt := func() -> Dictionary: return _score_flagged(pt_sim, "PUNT", func() -> Dictionary: return results.punt(pt_sim, ro.p))
				if _live_ok_kick():
					_go_live(sim, score_pt, true)
					return sim
				sim.run()
				rec = score_pt.call()
			Option.FAKE_FG_PASS, Option.FAKE_FG_RUN, Option.FAKE_PUNT_PASS, Option.FAKE_PUNT_RUN:
				var run_it: bool = off.code == Option.FAKE_FG_RUN or off.code == Option.FAKE_PUNT_RUN
				sim.setup_fake(view, run_it, defense_call)
				sim.run()
				rec = results.scrimmage(sim)
				add_message(" (fake punt)" if off.code in [Option.FAKE_PUNT_PASS, Option.FAKE_PUNT_RUN] else " (fake field goal)")
			Option.KNEEL, Option.SPIKE:
				sim.setup_clock(view, off.code == Option.KNEEL)
				sim.run()
				if off.code == Option.KNEEL:
					specials.kneel()
				else:
					specials.spike()
				rec = {kind = "kneel" if off.code == Option.KNEEL else "spike", td = false, carrier = null}
			Option.FAKE_SPIKE:
				var quick: OffPlay = null
				for p in view._formation.plays:
					if not p.is_run() and Matchup.type_of(p.concept) == Matchup.Type.QUICK:
						quick = p
				if quick == null:
					quick = view._formation.plays[0]
				sim.setup_scrimmage(view, quick, current_def_play, {})
				sim.run()
				rec = results.scrimmage(sim)
	current_off_play = null
	current_def_play = null
	carrier_override = ""
	return sim


## Offense took too long: 5-yard penalty (half the distance near the goal line).
func _check_delay_of_game() -> void:
	var scrimmage := not trigger_kickoff and not pat and play_filter == "ALL" and not clock.quarter_transition
	if not scrimmage or clock.play_clock > 0 or offense_selector().is_locked() or delay_flagged:
		if clock.play_clock > 0:
			delay_flagged = false
		return
	delay_flagged = true
	var yards := mini(5, int(yardline / 2.0))
	add_yards(-yards)
	distance += yards
	clock.stop_clock()
	clock.set_play_clock(25)
	set_message("Delay of game on %s. %d-yard penalty, repeat the down." % [offense_team().name, yards])
	add_alert("DELAY OF GAME", Color.YELLOW)


## Timeout for player 1 or 2: stops the clock and resets the play clock.
func call_timeout(player: int) -> void:
	if clock.game_over or clock.quarter_transition:
		return
	var p1 := player == Controls.P1
	var left := player_timeouts if p1 else cpu_timeouts
	if left <= 0:
		add_alert("No timeouts left", Color.RED)
		return
	if p1:
		player_timeouts -= 1
	else:
		cpu_timeouts -= 1
	# Called while lining up or set: everybody goes back to the huddle, and the humans can
	# change their calls (a CPU coach keeps its call).
	if lineup or presnap != null:
		lineup = false
		presnap = null
		play_sound.emit("stop_third_down")
		current_off_play = null
		current_def_play = null
		if play_view != null:
			play_view.begin_after({kind = ""})
		for p in [Controls.P1, Controls.P2]:
			if not is_cpu_controlled(p):
				selector(p).clear()
	clock.stop_clock()
	clock.set_play_clock(40)
	add_alert("TIMEOUT " + team_of(player).name.to_upper(), Color.ORANGE)
	set_message("Timeout, %s. %d left this half." % [team_of(player).name, left - 1])


## Each team gets 3 timeouts per half (2 in overtime).
func reset_timeouts(count: int) -> void:
	player_timeouts = count
	cpu_timeouts = count


## Builds the "1st & 10" / "Ball on the KC 25" strings.
func _update_down_and_distance_text() -> void:
	if trigger_kickoff:
		down_dist = "SAFETY KICK" if safety_kickoff else "KICKOFF"
		yardline = 20 if safety_kickoff else 35
	elif play_filter == "TWO POINT":
		down_dist = "2 PT"
	elif pat:
		down_dist = "PAT"
		yardline = 98   # spot the ball at the 2 for the try
	else:
		var suffix := "th"
		match down:
			1: suffix = "st"
			2: suffix = "nd"
			3: suffix = "rd"
		var goal_to_go := yardline + distance >= 100
		down_dist = str(down) + suffix + " & " + ("Goal" if goal_to_go else str(distance))
	field_pos = "Ball on the " + spot(yardline) if (player_ball or cpu_ball) else ""


# ---------------------------------------------------------------- running plays

## Runs a playbook play through its outcome engine (or the two-point resolver).
func _run_off_play(p: OffPlay) -> void:
	current_play_name = p.engine
	carrier_override = p.carrier if p.carrier != "" and p.carrier != "RB" and p.carrier != "WR" else ""
	if play_filter == "TWO POINT":
		# Every play resolves a two-point try the same way (the matchup still applies).
		if p.is_run():
			specials.two_point_run("RB" if p.carrier == "" else p.carrier, 42)
		else:
			specials.two_point_pass(p.engine, 42, 40, 3, 80, 2, 1)
		return
	run_engine_by_name(p.engine)


## The original tuned play tables, by engine name.
func run_engine_by_name(engine: String) -> void:
	if engine in RunEngine.ENGINES:
		run_engine.run_concept(engine)
	elif engine in PassEngine.ENGINES:
		pass_engine.run_concept(engine)
	else:
		push_error("Unknown play engine: " + engine)


func _run_special(code: int) -> void:
	match code:
		Option.FIELD_GOAL: kicking.field_goal()
		Option.PUNT: kicking.punt()
		Option.SPIKE: specials.spike()
		Option.FAKE_SPIKE:
			current_play_name = "DoubleSlants"
			specials.fake_spike()
		Option.KNEEL: specials.kneel()
		Option.FAKE_FG_PASS: specials.fake_kick_pass(false)
		Option.FAKE_FG_RUN:
			current_play_name = "FakeKickRun"
			specials.fake_kick_run(false)
		Option.FAKE_PUNT_PASS: specials.fake_kick_pass(true)
		Option.FAKE_PUNT_RUN:
			current_play_name = "FakeKickRun"
			specials.fake_kick_run(true)


## What the offense has sent onto the field ("12 PERSONNEL", "PUNT UNIT", ...), or "".
func shown_offense_unit() -> String:
	return offense_selector().shown_unit()


func shown_offense_personnel() -> Personnel:
	return offense_selector().shown_personnel()


## True when this player's side is coached by the computer.
func is_cpu_controlled(player: int) -> bool:
	return (Session.vs_cpu and player == Controls.P2) or supersim != ""


## Action mode with 2 players: one on offense, one on defense, both playing every snap.
func two_humans() -> bool:
	return Session.action and not Session.vs_cpu and supersim == ""


## Who has the ball (the kicking team on kicks) and who's defending.
func off_player() -> int:
	return Controls.P1 if player_ball else Controls.P2


func def_player() -> int:
	return Controls.P2 if player_ball else Controls.P1


## Matchup between `play_name` and the defense that was called (also remembered for the
## YAC phase and the play-by-play note).
func matchup(play_name: String) -> Matchup:
	if current_off_play == null:
		last_matchup = Matchup.evaluate(play_name, defense_call).with_edge_delta(edge_adjust)
		return last_matchup
	# Playbook snap: the play's own concept vs the coverage, plus the personnel matchup.
	var concept := current_off_play.concept
	var base := Matchup.evaluate(concept, defense_call)
	var personnel := 0
	if current_def_play != null:
		personnel = Matchup.personnel_edge(current_off_play.formation.personnel, current_def_play.formation.pkg, Matchup.type_of(concept))
	# Pre-snap motion and defensive adjustments.
	var ef := {edge = 0, sack = 0.0, ints = 0.0, notes = []}
	if not adjust.is_empty() and defense_call != null:
		ef = Adjust.effect(concept, Matchup.type_of(concept), defense_call, adjust.motion, adjust.dl, adjust.lb, adjust.db)
	var e := clampi(base.edge + personnel + edge_adjust + ef.edge, -4, 4)
	var note := ""
	if defense_call != null and e != 0:
		var size := "Big edge" if absi(e) >= 3 else ("Edge" if absi(e) == 2 else "Slight edge")
		note = size + " " + ("OFFENSE" if e < 0 else "DEFENSE") + ":  " + current_off_play.name + " vs " \
				+ (current_def_play.name if current_def_play != null else defense_call.display_name)
		if personnel != 0:
			note += "   (" + current_off_play.formation.personnel.code() + " personnel vs " + current_def_play.formation.pkg.label + ")"
	elif base.note.begins_with("The fake") or base.note.contains("unit was caught"):
		note = base.note
	if ef.edge != 0 or not ef.notes.is_empty():
		var why: String = ef.notes[0] if not ef.notes.is_empty() else ("pre-snap adjustments helped the " + ("defense" if ef.edge > 0 else "offense"))
		note = (note + "   |   " if note != "" else "") + "Pre-snap: " + why
	var ints: float = base.int_shift + maxi(0, e - base.edge) * 0.8 + ef.ints
	last_matchup = Matchup.of(e, base.sack_shift + ef.sack, maxf(0.0, ints), note)
	return last_matchup


## A yard line as a broadcaster would say it, from the offense's point of view:
## own 23 -> "KC 23", opponent's 17 -> "PHI 17", "50" at midfield.
func spot(yl: int) -> String:
	var off := offense_team()
	var def := defense_team()
	if off == null:
		return str(yl)
	if yl == 50:
		return "50"
	if yl <= 0:
		return off.abbr + " end zone"
	if yl >= 100:
		return def.abbr + " end zone"
	return off.abbr + " " + str(yl) if yl < 50 else def.abbr + " " + str(100 - yl)


## Inclusive random int (arguments in either order).
func rand(lo: int, hi: int) -> int:
	if hi < lo:
		var t := lo
		lo = hi
		hi = t
	return randi_range(lo, hi)


func rand_double(lo: int, hi: int) -> float:
	return randf() * (hi - lo + 1) + lo


## End of regulation with a tie: go to the coin toss, then come back here for OT.
func start_overtime_toss() -> void:
	supersim = ""
	Session.overtime_toss = true
	add_alert("OVERTIME", Color.ORANGE)
	overtime_toss_requested.emit()


# ---------------------------------------------------------------- state helpers used by the engines

func set_pat(value: bool) -> void:
	if value:
		play_filter = "PAT"
	pat = value


func set_trigger_kickoff(t: bool) -> void:
	trigger_kickoff = t
	if t:
		play_filter = "KICKOFF"
	elif not pat:
		play_filter = "ALL"


func set_message(s: String) -> void:
	message = s


## Appends to the play-by-play, adding a space between sentences when needed.
func add_message(msg: String) -> void:
	if msg.is_empty():
		return
	var needs_space := not message.is_empty() and message[message.length() - 1] != " " and msg[0] != " "
	message = message + (" " if needs_space else "") + msg


func add_yards(yards: int) -> void:
	yardline = clampi(yardline + yards, 0, 100)


func add_down() -> void:
	down += 1


func add_alert(text: String, color: Color) -> void:
	alerts.append({text = text, color = color, left = ALERT_MS})
	while alerts.size() > MAX_ALERTS:
		alerts.remove_at(0)


func gain_message(gain: int) -> void:
	# Touchdowns get their own alert from GameEvents.score_td().
	if yardline >= 100:
		return
	if gain > 0:
		add_alert("Gain of " + str(gain), Color.GREEN)
	elif gain < 0:
		add_alert("Loss of " + str(absi(gain)), Color.RED)
	else:
		add_alert("No gain", Color.RED)


func add_return_message(return_yds: int, good: int, bad: int, kickoff_mode: bool) -> void:
	var yds := yardline if kickoff_mode else return_yds
	var c := Color.ORANGE
	if yds >= good:
		c = Color.GREEN
	elif yds <= bad:
		c = Color.RED
	add_alert("Return of " + str(return_yds), c)


## Roster of the team with the ball.
func offense_roster() -> Roster:
	return player_roster if player_ball else cpu_roster


## Roster of the team on defense.
func defense_roster() -> Roster:
	return cpu_roster if player_ball else player_roster


func home_score() -> int:
	return player_score if Session.home_team == player_team else cpu_score


func away_score() -> int:
	return player_score if Session.away_team == player_team else cpu_score


# ---------------------------------------------------------------- supersim

## The coach driving a side right now.
func coach_for(player: int) -> CpuCoach:
	return sim_coach if player == Controls.P1 else cpu_coach


func start_supersim(target: String) -> void:
	supersim = target
	_sim_stop = false
	_sim_q = clock.quarter
	sim_coach = CpuCoach.new(self, Controls.P1)
	if not Session.vs_cpu:
		cpu_coach = CpuCoach.new(self, Controls.P2)


## Back to the human(s): calls the CPU made for their side are dropped so they choose.
func stop_supersim() -> void:
	supersim = ""
	_sim_stop = false
	if not animating() and not lineup and presnap == null:
		for p in [Controls.P1, Controls.P2]:
			if not is_cpu_controlled(p) and selector(p).is_locked():
				selector(p).ai_unlock()


func _sim_should_stop() -> bool:
	if clock.game_over or _sim_stop:
		return true
	match supersim:
		"key", "quarter":
			return clock.quarter != _sim_q
		"half":
			return _sim_q <= 2 and clock.quarter >= 3
		"game":
			return false
	return false


## A human has something to call right now (so a stop hands them a real decision).
func _human_has_call() -> bool:
	if clock.game_over:
		return true
	for p in [Controls.P1, Controls.P2]:
		if _human(p) and not selector(p).is_passive():
			return true
	return false


## Is this player a human (when not simming)?
func _human(player: int) -> bool:
	return player == Controls.P1 or not Session.vs_cpu


## Records a play for the supersim drive chart and result board, and flags key moments.
func _log_play(before: Dictionary) -> void:
	var off_p1: bool = before.player_ball
	var start: int = before.yardline
	var kind: String = rec.get("kind", "")
	var changed: bool = before.player_ball != player_ball
	var scored: bool = player_score != before.player_score or cpu_score != before.cpu_score
	var end := yardline
	if rec.get("td", false) and not changed:
		end = 100
	elif changed:
		end = 100 - yardline
	var gain := end - start
	var off_team := player_team if off_p1 else cpu_team
	var def_team := cpu_team if off_p1 else player_team
	var cat := "run"
	var head := ""
	var who: Player = rec.get("carrier")
	var who_team := off_team
	var turnover := changed and not scored and not (kind in ["kickoff", "onside", "punt", "fg", "xp"])
	match kind:
		"catch":
			cat = "pass"
			head = "%d YARD %sRECEPTION" % [gain, "TOUCHDOWN " if rec.td else ""]
		"run":
			head = ("%d YARD %sRUN" % [gain, "TOUCHDOWN " if rec.td else ""]) if gain >= 0 else "LOSS OF %d" % -gain
		"inc", "drop":
			cat = "pass"
			head = "INCOMPLETE PASS"
			who = rec.get("target") if rec.get("target") is Player else null
		"sack":
			cat = "neg"
			head = "SACK" + (" - LOSS OF %d" % -gain if gain < 0 else "")
			who = rec.get("sacker")
			who_team = def_team
		"int":
			cat = "neg"
			head = "INTERCEPTION" + (" - PICK SIX!" if rec.td else "")
			who_team = def_team
		"fg":
			cat = "kick"
			head = "%d YARD FIELD GOAL %s" % [100 - start + 17, "IS GOOD" if rec.get("good", false) else "NO GOOD"]
			who = offense_roster_of(off_p1).k
			end = 100
		"xp":
			cat = "kick"
			head = "EXTRA POINT " + ("IS GOOD" if rec.get("good", false) else "NO GOOD")
			who = offense_roster_of(off_p1).k
		"punt", "kickoff", "onside":
			cat = "kick"
			head = {"punt": "PUNT", "kickoff": "KICKOFF", "onside": "ONSIDE KICK"}[kind]
			var ret := int(rec.get("ret", 0))
			if rec.get("td", false):
				head += " RETURN TOUCHDOWN"
			elif ret > 0:
				head += " - %d YARD RETURN" % ret
			who_team = def_team if rec.get("carrier") != null else off_team
			if changed:
				end = 100 - yardline - ret
		"kneel":
			head = "KNEEL DOWN"
		"spike":
			cat = "pass"
			head = "SPIKE"
	if turnover and kind in ["run", "catch"]:
		head = "TURNOVER ON DOWNS" if int(before.down) == 4 and gain < int(before.distance) else "FUMBLE!"
		cat = "neg"
		who_team = off_team
	if gain < 0 and cat in ["run", "pass"]:
		cat = "neg"
	# The drive chart (a new drive when the ball changes hands).
	if drive_log.is_empty() or drive_log[drive_log.size() - 1].off_p1 != off_p1:
		drive_log.clear()
	if not kind in ["xp"]:
		drive_log.append({off_p1 = off_p1, start = start, end = clampi(end, 0, 100), cat = cat})
	if kind in ["kickoff", "punt"] and changed and not scored and int(rec.get("ret", 0)) > 0:
		drive_log.clear()
		drive_log.append({off_p1 = not off_p1, start = yardline - int(rec.ret), end = yardline, cat = "return"})
	var pts_off := (player_score - int(before.player_score)) if off_p1 else (cpu_score - int(before.cpu_score))
	var pts_def := (cpu_score - int(before.cpu_score)) if off_p1 else (player_score - int(before.player_score))
	last_play = {head = head, text = message, player = who, team = who_team, cat = cat, snap = snap_count,
			# For the broadcast booth (commentary.gd):
			kind = kind, gain = gain, start = start, down = int(before.down), dist = int(before.distance),
			td = rec.get("td", false), turnover = turnover, changed = changed, pts_off = pts_off, pts_def = pts_def,
			off_team = off_team, def_team = def_team, carrier = rec.get("carrier"), sacker = rec.get("sacker"),
			target = rec.get("target") if rec.get("target") is Player else null,
			passer = last_sim.qb.player if last_sim != null and last_sim.qb != null else offense_roster_of(off_p1).qb(1),
			good = rec.get("good", false), ret = int(rec.get("ret", 0)), two_pt = play_filter == "TWO POINT",
			first_down = not changed and kind in ["run", "catch"] and gain >= int(before.distance) and not rec.get("td", false)}
	# Key moments (stop a "key" supersim before the next snap).
	if supersim != "key":
		return
	var user_off := _human(Controls.P1 if player_ball else Controls.P2)
	var secs := clock.game_seconds / GameClock.UNITS_PER_SECOND
	var before_secs: int = before.clock_game_seconds / GameClock.UNITS_PER_SECOND
	var q := clock.quarter
	if scored or turnover or kind == "int":
		_sim_stop = true
	elif user_off and not trigger_kickoff and play_filter == "ALL" and yardline >= 80 and (changed or start < 80):
		_sim_stop = true                 # into the red zone
	elif user_off and down == 4 and not trigger_kickoff and play_filter == "ALL" \
			and (yardline >= 55 or distance <= 2 or (q >= 4 and (player_score - cpu_score) * (1 if player_ball else -1) < 0)):
		_sim_stop = true                 # 4th down: go for it?
	elif (q == 2 or q == 4) and secs <= 120 and before_secs > 120:
		_sim_stop = true                 # two-minute warning
	elif q >= 4 and secs <= 300 and absi(player_score - cpu_score) <= 8 and before_secs > 300:
		_sim_stop = true                 # crunch time


func offense_roster_of(p1: bool) -> Roster:
	return player_roster if p1 else cpu_roster
