class_name TimeChange
extends RefCounted
## How much game clock each kind of play takes (60 units = 1 second).

var g  # Game


func _init(game) -> void:
	g = game


func _burn(units: int) -> void:
	g.clock.change_game_seconds(units)


func calculate_run_time(gain: int, play_modifier: int) -> void:
	var units: int
	if gain < 0:
		units = g.rand(120, 180)
	elif gain <= 10:
		units = g.rand(180, 300)
	else:
		# 5s base plus roughly 1s for every 10 yards.
		units = g.rand(100, 300) + int((gain - 10) * 6.0) + g.rand(0, 120)
	units += play_modifier
	_burn(maxi(90, units))


func yac_time(yac_yds: int) -> void:
	var units: int
	if yac_yds <= 0:
		units = g.rand(60, 100)
	elif yac_yds <= 15:
		units = g.rand(120, 240)
	else:
		units = 180 + yac_yds * 6 + g.rand(0, 60)
	_burn(units)


func air_play_time(air_yards: int) -> void:
	var units: int
	if air_yards < 0:
		units = g.rand(70, 150)
	else:
		units = 150 + int(air_yards * 2.8) + g.rand(20, 60)
	_burn(units)


func punt_hangtime(dist: int, outcome: String) -> void:
	var time: int
	if dist < 35:
		time = g.rand(210, 250)
	elif dist < 45:
		time = g.rand(240, 290)
	elif dist < 55:
		time = g.rand(270, 320)
	else:
		time = g.rand(300, 350)
	if outcome == "leave":   # ball allowed to bounce
		if g.yardline <= 0:
			time -= 30
		else:
			time += g.rand(60, 180)
	_burn(time)


func _by_table(yds: int, table: Array) -> int:
	# table: [[limit, lo, hi], ...] - first row whose limit > yds; last row is the fallback.
	for row in table:
		if yds < row[0]:
			return g.rand(row[1], row[2])
	var last: Array = table[table.size() - 1]
	return g.rand(last[1], last[2])


func punt_return_time(pr_yds: int) -> void:
	_burn(_by_table(pr_yds, [[2, 60, 100], [10, 90, 150], [20, 120, 180], [30, 150, 210], [40, 180, 270],
		[50, 240, 330], [60, 300, 420], [70, 360, 510], [80, 420, 600], [90, 480, 690], [1 << 30, 600, 780]]))


func kick_return_time(kr_yds: int) -> void:
	_burn(_by_table(kr_yds, [[10, 60, 120], [20, 90, 150], [40, 120, 210], [60, 180, 300], [80, 240, 390], [1 << 30, 300, 480]]))


func interception_return_time(int_yds: int) -> void:
	_burn(_by_table(int_yds, [[10, 90, 180], [20, 120, 240], [40, 180, 360], [60, 270, 480], [80, 360, 600], [1 << 30, 480, 720]]))


func fumble_return_time(fum_yds: int) -> void:
	_burn(_by_table(fum_yds, [[10, 120, 240], [20, 180, 300], [40, 240, 420], [60, 360, 600], [80, 480, 780], [1 << 30, 600, 900]]))


func sack_time(sack_yds: int) -> void:
	var frames: int
	if sack_yds <= 2:
		frames = g.rand(210, 300)
	elif sack_yds <= 7:
		frames = g.rand(130, 210)
	elif sack_yds <= 12:
		frames = g.rand(180, 260)
	else:
		frames = g.rand(280, 450)
	if g.rand(1, 100) <= 10:
		frames += 90   # coverage sack
	_burn(frames)
