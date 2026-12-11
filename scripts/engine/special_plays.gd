class_name SpecialPlays
extends RefCounted
## Clock plays and trick plays from the SPECIAL sheet, and two-point tries.

var g  # Game


func _init(game) -> void:
	g = game


func _qb() -> Player:
	return g.offense_roster().qb(1)


## Spike: stops the clock at the cost of a down (counts as an incomplete pass).
func spike() -> void:
	var qb := _qb()
	qb.attempts += 1
	g.clock.change_game_seconds(GameClock.UNITS_PER_SECOND)
	g.clock.stop_clock()
	g.rec.kind = "spike"
	g.set_message(qb.name + " spikes the ball to stop the clock.")
	g.add_alert("Clock stopped", Color.ORANGE)
	g.add_down()
	if g.down > 4:
		g.events.turnover()
		g.add_alert("TURNOVER ON DOWNS", Color.RED)


## Victory formation: lose a yard and let the clock run.
func kneel() -> void:
	var qb := _qb()
	qb.rush_att += 1
	qb.rush_yds -= 1
	g.clock.start_play()
	g.clock.set_play_clock(40)
	g.clock.change_game_seconds(2 * GameClock.UNITS_PER_SECOND)
	g.add_yards(-1)
	g.rec.kind = "kneel"
	g.set_message(qb.name + " takes a knee.")
	g.add_down()
	g.distance += 1
	if g.down > 4:
		g.events.turnover()
		g.add_alert("TURNOVER ON DOWNS", Color.RED)
	else:
		g.events.check_safety()


## Fake spike: looks like a spike, then a quick throw. Works best when the clock is running.
func fake_spike() -> void:
	g.edge_adjust = -2 if g.clock.running else 0
	g.pass_engine.run_concept("DoubleSlants")
	g.edge_adjust = 0


## Fake field goal / fake punt pass. Great vs a special-teams unit, bad vs a real defense.
func fake_kick_pass(is_punt: bool) -> void:
	g.pass_engine.play("FakeKickPass", 30, 2, 8, 15, 9, 15, 5, 16, 30, 40, 5, 70, 0, 4, 20, 5, 10, 8, 11, 25)
	g.add_message(" (fake punt)" if is_punt else " (fake field goal)")


## Fake field goal / fake punt run.
func fake_kick_run(is_punt: bool) -> void:
	g.run_engine.run_play("RB", 35, -3, 1, 40, 2, 6, 15, 7, 15, "FakeKickRun", 0)
	g.add_message(" (fake punt)" if is_punt else " (fake field goal)")


# ---------------------------------------------------------------- two-point tries

func two_point_pass(play_name: String, success: int, p1: int, air1: int, p2: int, air2: int, air3: int) -> void:
	var r: int = g.rand(1, 100)
	var air_roll: int = g.rand(1, 100)
	var air := air3
	if air_roll < p1:
		air = air1
	elif air_roll < p2:
		air = air2
	success -= 8 * g.matchup(play_name).edge
	var qb := _qb()
	var target: Player = g.st.target(g.pass_engine.target_pos(play_name, air))
	g.rec.target = target
	g.rec.air = 2
	g.rec.kind = "catch" if r < success else "inc"
	g.rec.gain = 2 if r < success else 0
	g.rec.td = r < success
	if r < success:
		g.set_message(qb.name + " throws to " + target.name + " for the TWO POINT CONVERSION!")
		g.add_alert("2 POINT SUCCESS", Color.GREEN)
		g.events.add_two_point()
	else:
		g.set_message("Two point attempt failed")
		g.add_alert("2 POINT FAILED", Color.RED)
	g.set_pat(false)
	g.set_trigger_kickoff(true)


func two_point_run(pos: String, success: int) -> void:
	var rusher: Player = g.run_engine.target_rusher(pos)
	success -= 8 * g.matchup(g.current_play_name).edge
	var made: bool = g.rand(1, 100) < success
	g.rec.kind = "run"
	g.rec.carrier = rusher
	g.rec.gain = 2 if made else 0
	g.rec.td = made
	if made:
		g.set_message(rusher.name + " runs it in for the TWO POINT CONVERSION!")
		g.add_alert("2 POINT SUCCESS", Color.GREEN)
		g.events.add_two_point()
	else:
		g.set_message("Two point attempt failed")
		g.add_alert("2 POINT FAILED", Color.RED)
	g.set_pat(false)
	g.set_trigger_kickoff(true)
