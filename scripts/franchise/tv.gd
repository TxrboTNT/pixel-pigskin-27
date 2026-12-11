class_name Tv
extends RefCounted
## Who broadcasts each game, NFL-style (the scorebug changes with the network; see scorebug.gd).
##
##   Sunday afternoon   CBS when the road team is from the AC, FOX when it's from the NC
##   Sunday night       NBC (Sunday Night Football)
##   Monday night       ESPN (Monday Night Football)
##   Thursday night     Prime Video (Thursday Night Football); the season opener is on NBC
##   Thanksgiving       Lions and Cowboys in the afternoon (FOX / CBS), NBC at night;
##                      Netflix has the night before, Prime the day after (Black Friday)
##   Christmas Day      Netflix
##   Week 18            a Saturday game on Netflix, the finale on Sunday night (NBC)
##   Playoffs           spread over everyone; conference title games on CBS (AC) and FOX (NC)
##   Pigskin Bowl         rotates ESPN, CBS, FOX, NBC (2026 season: ESPN)
## The 2026 season uses the real slots (data/nfl_schedules.txt).

const NETS := ["CBS", "FOX", "NBC", "ESPN", "PRIME", "NETFLIX"]
const SUPER_BOWL := ["ESPN", "CBS", "FOX", "NBC"]


## FOX's America's Game of the Week: its national Sunday 4:25 PM game.
static func is_gotw(net: String, day: String, time: String) -> bool:
	return net == "FOX" and day == "SUN" and time == "4:25PM"


## The game's TV slot: "SUNDAY NIGHT SHOWDOWN", "MONDAY NIGHT MATCHUP" ...
static func show_name(net: String, day: String = "", time: String = "") -> String:
	if net == "FOX GOTW" or is_gotw(net, day, time):
		return "GAME OF THE WEEK"
	match net:
		"NBC": return "SUNDAY NIGHT SHOWDOWN" if day in ["", "SUN"] else "PRIMETIME"
		"ESPN": return "MONDAY NIGHT MATCHUP" if day in ["", "MON"] else "PRIMETIME"
		"PRIME": return "THURSDAY NIGHT KICKOFF" if day in ["", "THU"] else "PRIMETIME"
		"NETFLIX": return "HOLIDAY SPECIAL"
	var days := {"SAT": "SATURDAY", "MON": "MONDAY", "THU": "THURSDAY", "FRI": "FRIDAY",
			"TUE": "TUESDAY", "WED": "WEDNESDAY"}
	if days.has(day):
		return "%s %s" % [days[day], "NIGHT" if time.contains("8:") else "SHOWCASE"]
	return "SUNDAY AFTERNOON"


## Short label for schedules: "SUN NT", "MON NT", "THU NT" ...
static func short_name(net: String, day: String = "") -> String:
	match net:
		"NBC": return "SUN NT" if day in ["", "SUN"] else "PRIME"
		"ESPN": return "MON NT" if day in ["", "MON"] else "PRIME"
		"PRIME": return "THU NT" if day in ["", "THU"] else "PRIME"
		"NETFLIX": return "HOLIDAY"
	return "SUN"


static var _logos := {}


## Network artwork isn't shipped with the game.
static func image(_name: String) -> Texture2D:
	return null


static func show_logo(_net: String, _day: String = "", _time: String = "") -> Texture2D:
	return null


static func default_net(away: int) -> String:
	return "CBS" if away <= 16 else "FOX"


static func super_bowl_net(season: int) -> String:
	return SUPER_BOWL[posmod(season - 2026, SUPER_BOWL.size())]


# ---------------------------------------------------------------- dates

static func _unix(y: int, m: int, d: int) -> int:
	return Time.get_unix_time_from_datetime_dict({year = y, month = m, day = d, hour = 12})


static func _weekday(y: int, m: int, d: int) -> int:
	return Time.get_datetime_dict_from_unix_time(_unix(y, m, d)).weekday   # 0 = Sunday


## The season's first Thursday: the Thursday after Labor Day (the first Monday in September).
static func opener(season: int) -> int:
	var labor := 1
	while _weekday(season, 9, labor) != 1:
		labor += 1
	return _unix(season, 9, labor + 3)


## Which week (1-18) a date falls in (weeks run Wednesday to Tuesday).
static func week_of(season: int, unix: int) -> int:
	return int(floor(float(unix - (opener(season) - 86400)) / (7.0 * 86400.0))) + 1


static func thanksgiving_week(season: int) -> int:
	var d := 1
	while _weekday(season, 11, d) != 4:
		d += 1
	return week_of(season, _unix(season, 11, d + 21))


static func christmas_week(season: int) -> int:
	return week_of(season, _unix(season, 12, 25))


static func christmas_day(season: int) -> String:
	return ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"][_weekday(season, 12, 25)]


# ---------------------------------------------------------------- generated seasons

## Gives every game of a generated season a day, kickoff time and network. `weeks`: arrays of
## game dicts {home, away}; `score`: Callable(game) -> float, how big the matchup is.
static func assign(weeks: Array, season: int, score: Callable, champion: int, rng: RandomNumberGenerator) -> void:
	var prime_count := {}
	for w in weeks:
		for gm in w:
			gm.day = "SUN"
			gm.t = "1:00PM" if rng.randf() < 0.72 else ("4:25PM" if rng.randf() < 0.6 else "4:05PM")
			gm.net = default_net(int(gm.away))
	var tg := thanksgiving_week(season)
	var xmas := christmas_week(season)
	for wi in weeks.size():
		var wk := wi + 1
		var games: Array = weeks[wi]
		var taken := {}
		var pick := func(pref: Callable = Callable()) -> Dictionary:
			var best: Dictionary = {}
			var bs := -INF
			for gm in games:
				if taken.has(gm):
					continue
				var sc: float = score.call(gm)
				sc -= 6.0 * (prime_count.get(int(gm.home), 0) + prime_count.get(int(gm.away), 0))
				if pref.is_valid() and pref.call(gm):
					sc += 1000.0
				if sc > bs:
					bs = sc
					best = gm
			if not best.is_empty():
				taken[best] = true
				for t in [int(best.home), int(best.away)]:
					prime_count[t] = prime_count.get(t, 0) + 1
			return best
		var slot := func(gm: Dictionary, day: String, t: String, net: String) -> void:
			if gm.is_empty():
				return
			gm.day = day
			gm.t = t
			gm.net = net
		if wk == 1:
			slot.call(pick.call(func(gm): return int(gm.home) == champion), "THU", "8:20PM", "NBC")
		elif wk == tg:
			slot.call(pick.call(func(gm): return int(gm.home) == 22), "THU", "12:30PM", "FOX" if season % 2 == 1 else "CBS")
			slot.call(pick.call(func(gm): return int(gm.home) == 17), "THU", "4:30PM", "CBS" if season % 2 == 1 else "FOX")
			slot.call(pick.call(), "THU", "8:20PM", "NBC")
			slot.call(pick.call(), "WED", "8:00PM", "NETFLIX")
			slot.call(pick.call(), "FRI", "3:00PM", "PRIME")
		elif wk == WEEKS_LAST:
			slot.call(pick.call(), "SAT", "1:00PM", "NETFLIX")
			slot.call(pick.call(), "SUN", "8:20PM", "NBC")
			continue
		elif wk == xmas:
			var cd := christmas_day(season)
			slot.call(pick.call(), cd, "1:00PM", "NETFLIX")
			slot.call(pick.call(), cd, "4:30PM", "NETFLIX")
			if cd != "THU":
				slot.call(pick.call(), "THU", "8:15PM", "PRIME")
		else:
			slot.call(pick.call(), "THU", "8:15PM", "PRIME")
		slot.call(pick.call(), "SUN", "8:20PM", "NBC")
		slot.call(pick.call(), "MON", "8:15PM", "ESPN")


const WEEKS_LAST := 18


## Networks for a playoff round's games (wild card: 6, divisional: 4, conference: 2).
static func playoff(rnd: int, games: Array, season: int) -> void:
	var afc := []
	var nfc := []
	for gm in games:
		(afc if int(gm.home) <= 16 else nfc).append(gm)
	match rnd:
		1:
			var nets := {"AC": ["CBS", "NBC", "PRIME"], "NC": ["FOX", "ESPN", "NETFLIX"]}
			for pair in [["AC", afc], ["NC", nfc]]:
				for i in pair[1].size():
					pair[1][i].net = nets[pair[0]][i % 3]
					pair[1][i].day = ["SAT", "SUN", "MON"][i % 3] if i < 3 else "SUN"
		2:
			for i in afc.size():
				afc[i].net = ["CBS", "ESPN"][i % 2]
			for i in nfc.size():
				nfc[i].net = ["FOX", "NBC"][i % 2]
		3:
			for gm in afc:
				gm.net = "CBS"
			for gm in nfc:
				gm.net = "FOX"
		4:
			for gm in games:
				gm.net = super_bowl_net(season)
