class_name GameClock
extends RefCounted
## Game and play clocks.
## Times are stored in "units" of 1/60 of a second (the original frame-based unit), so the
## TimeChange math (e.g. 180 units = 3 seconds) still applies. The clocks are driven by
## real elapsed time.

const UNITS_PER_SECOND := 60
const QUARTER_SECONDS := 15 * 60
const TRANSITION_MS := 8000.0

var g  # Game
var quarter := 1
var game_seconds := QUARTER_SECONDS * UNITS_PER_SECOND
var play_clock := 40 * UNITS_PER_SECOND
var quarter_transition := false
var two_min_transition := false
var transition_ms := 0.0
var running := false
var two_minute := 0
var game_over := false
var _ms_acc := 0.0


func _init(game) -> void:
	g = game


func start_play() -> void:
	running = true


func stop_clock() -> void:
	running = false


func resume_clock() -> void:
	running = true


func set_play_clock(seconds: int) -> void:
	play_clock = seconds * UNITS_PER_SECOND


func change_play_clock(units: int) -> void:
	play_clock = maxi(0, play_clock - units)


func change_game_seconds(units: int) -> void:
	game_seconds -= units


## Debug: jump to 0:01 left in the quarter.
func set_one_second_left() -> void:
	game_seconds = UNITS_PER_SECOND


## (Old "normal pace" huddle skip. Huddle time is now charged when the players are set:
## see Game._finish_lineup.)
func acc_clock() -> void:
	pass


func start_quarter_transition(is_quarter: bool) -> void:
	if not is_quarter:
		two_min_transition = true
	running = false
	set_play_clock(25)
	quarter_transition = true
	transition_ms = TRANSITION_MS


## Advances the clocks by real elapsed time.
func tick(delta_ms: float) -> void:
	if game_over:
		return
	if quarter_transition:
		transition_ms -= delta_ms
		if transition_ms <= 0:
			quarter_transition = false
			if not two_min_transition:
				_end_quarter()
			else:
				two_min_transition = false
		return
	_ms_acc += delta_ms * (UNITS_PER_SECOND / 1000.0)
	var units := int(_ms_acc)
	_ms_acc -= units
	if running:
		game_seconds -= units
	play_clock = maxi(0, play_clock - units)
	if g.clock_hold():
		# The end of a quarter / two-minute warning waits until the play has been run and
		# shown; a snap that's being set up beats the clock.
		if not g.animating():
			game_seconds = maxi(game_seconds, 1)
		return
	if game_seconds <= 0 and not g.pat:
		game_seconds = 0
		start_quarter_transition(true)
		return
	if (quarter == 2 and two_minute == 0) or (quarter == 4 and two_minute == 1):
		if game_seconds <= 120 * UNITS_PER_SECOND:
			_two_minute_warning()
			start_quarter_transition(false)


func _two_minute_warning() -> void:
	g.add_message("This is the TWO-MINUTE WARNING.")
	stop_clock()
	set_play_clock(28)
	two_minute += 1


func _end_quarter() -> void:
	running = false
	var tied: bool = g.player_score == g.cpu_score
	if quarter < 4 or (quarter == 4 and tied):
		# Teams switch ends every quarter.
		Session.player_left = not Session.player_left
		Session.player_right = not Session.player_left
		if quarter == 2:
			g.reset_timeouts(3)   # new half
		if quarter == 2 or quarter == 4:
			# Second-half (or overtime fallback) kickoff: the team that received the opening kick kicks off.
			if Session.player_return:
				g.player_ball = true
				g.cpu_ball = false
			else:
				g.cpu_ball = true
				g.player_ball = false
			g.yardline = 35
			g.set_trigger_kickoff(true)
		quarter += 1
		game_seconds = QUARTER_SECONDS * UNITS_PER_SECOND
		set_play_clock(25)
		if quarter == 5:
			# Tied after regulation: new coin toss for overtime.
			g.start_overtime_toss()
	else:
		game_over = true
		game_seconds = 0
		var p1: String = Session.player_team.name
		var p2: String = Session.cpu_team.name
		var s1: int = g.player_score
		var s2: int = g.cpu_score
		if s1 != s2:
			var winner := p1 if s1 > s2 else p2
			g.set_message("Final: the %s win %d-%d. Press %s twice for a new game." % [winner, maxi(s1, s2), mini(s1, s2), Controls.quit_cap().trim_prefix("[").trim_suffix("]")])
		else:
			g.set_message("Final: tie game, %d-%d. Press %s twice for a new game." % [s1, s2, Controls.quit_cap().trim_prefix("[").trim_suffix("]")])


func time_string() -> String:
	if game_seconds <= 0:
		return "0:00"
	if game_seconds < UNITS_PER_SECOND:
		return "0:01"
	var seconds := int(game_seconds / float(UNITS_PER_SECOND))
	return "%d:%02d" % [int(seconds / 60.0), seconds % 60]


func quarter_str() -> String:
	match quarter:
		1: return "1st"
		2: return "2nd"
		3: return "3rd"
		4: return "4th"
	return "OT"


func skip_transition() -> void:
	transition_ms = 0
