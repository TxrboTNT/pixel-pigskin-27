class_name GameEvents
extends RefCounted
## Touchdowns, fumbles, safeties, turnovers and two-point scores.

var g  # Game


func _init(game) -> void:
	g = game


func score_td() -> void:
	g.add_alert("TOUCHDOWN!", Color.GREEN)
	g.clock.stop_clock()
	if g.player_ball:
		g.player_score += 6
		g.set_pat(true)
	if g.cpu_ball:
		g.cpu_score += 6
		g.set_pat(true)
	g.set_trigger_kickoff(false)


## fumble_chance is the percent chance the ball is lost on this touch.
func check_fumbles(fumble_chance: float, downs_fumble: bool) -> void:
	var r1: int = g.rand(1, 100)
	if randf() * 100.0 < fumble_chance:
		if g.rec.has("kind"):
			g.rec.fumble = true
		g.down = 1
		g.distance = 10
		g.add_message("Fumble! Recovered by the defense!")
		g.add_alert("FUMBLE!", Color.RED)
		if not downs_fumble:
			turnover()
		var og: int = g.yardline
		g.add_message("recovered at the " + str(100 - og if og > 50 else og) + " line!")
		if r1 < 50:
			g.add_yards(5)
		elif r1 < 90:
			g.add_yards(g.rand(5, 20))
		else:
			g.add_yards(100)
		if g.yardline >= 100:
			g.add_message("Returned for a Touchdown! " + str(100 - og) + " yards!")
			if g.rec.has("kind"):
				g.rec.fumble_td = true
			g.tc.fumble_return_time(100 - og)
			score_td()
			g.add_alert("FUMBLE SIX!", Color.RED)
		else:
			g.tc.fumble_return_time(g.yardline - og)
			g.add_message(str(g.yardline - og) + " yard return!")
	else:
		check_safety()


func check_safety() -> void:
	if g.yardline <= 0:
		g.add_alert("SAFETY!", Color.RED)
		g.clock.stop_clock()
		g.add_message("SAFETY")
		if g.player_ball:
			g.cpu_score += 2
		else:
			g.player_score += 2
		g.safety_kickoff = true
		g.set_trigger_kickoff(true)
		g.yardline = 20


func turnover() -> void:
	g.clock.stop_clock()
	g.clock.set_play_clock(25)
	if g.player_ball and not g.cpu_ball:
		g.cpu_ball = true
		g.yardline = 100 - g.yardline
		g.down = 1
		g.distance = 10 if 100 - g.yardline > 10 else 100 - g.yardline
		g.player_ball = false
	else:
		g.player_ball = true
		g.yardline = 100 - g.yardline
		g.down = 1
		g.distance = 10 if 100 - g.yardline >= 10 else 100 - g.yardline
		g.cpu_ball = false


func add_two_point() -> void:
	g.add_alert("TWO POINT CONVERSION!", Color.GREEN)
	g.clock.stop_clock()
	if g.player_ball:
		g.player_score += 2
	if g.cpu_ball:
		g.cpu_score += 2
