class_name Franchise
extends RefCounted
## Franchise mode ("Be a GM"): a league of 32 teams over many seasons.
##
## A season: 18 weeks, 17 games and a bye (the real 2026 NFL schedule, then the NFL's
## scheduling formula: see nfl_schedule.gd), then a 14-team playoff (7 per conference, the
## 1 seed gets a bye) and the Pigskin Bowl. Every game has a box score (league_stats.gd);
## awards after the regular season, careers archived after the Pigskin Bowl, and retired
## greats voted into the Hall of Fame.
## The offseason: progression / aging / retirements, re-signing expiring contracts, free
## agency, a 7-round draft, then the preseason (cut down to the roster limit).
## Contracts count against a salary cap. The user's games are played; everything else
## is simulated from the teams' ratings.
##
## Everything lives in one JSON save (user://franchise/franchise.json). Players are
## dictionaries: n (name), p (position group), m (detailed position), no, age, ht, wt, yp
## (years pro), ar (archetype), ovr, a (attributes), sal ($M per year), yrs (years left),
## dev (N / S / SS / X), s / ps (this season's regular-season / playoff stats), car (career:
## [{y, t, s, ps}]), aw (honors: "2026 MVP"...), hof (Hall of Fame points).
## Draft picks: {y (draft year), r (round), o (original team), own (team holding it)}.

## Tests point this elsewhere so they never touch the real save.
static var save_path := "user://franchise/franchise.json"
const CAP := 280.0
const ROSTER_MAX := 60
const ROSTER_MIN := 46
const WEEKS := 18
const DRAFT_ROUNDS := 7
const PLAYOFF_ROUNDS := ["Wild Card", "Divisional", "Conference Championship", "Pigskin Bowl"]
const DEV_NAMES := {"N": "Normal", "S": "Star", "SS": "Superstar", "X": "X-Factor"}

## The franchise being played, and whether rosters come from it (in franchise mode).
static var current: Franchise
static var in_use := false

var year := 2026
var user_team := 1
var phase := "REGULAR"      # REGULAR, PLAYOFFS, RESIGN, FREE_AGENCY, DRAFT, PRESEASON
var week := 1
var teams: Array = []       # index 0..31 (team number - 1): {players: [], depth: {}}
var schedule: Array = []    # weeks: [{home, away, hs, as}]
var playoffs := {}          # {round, games: [], alive: {AC: [[seed, team]], NC: ...}, champion}
var free_agents: Array = []
var draft_class: Array = []
var draft_order: Array = []    # the team picking at each slot (after trades)
var draft_orig: Array = []     # the team each slot originally belonged to
var draft_pick := 0
var picks: Array = []
var news: Array = []
var history: Array = []
var sched_hist := {}           # "year" -> [[away, home]] (home/away rotation)
var awards := {}               # "year" -> {MVP: {n, m, p, t, line}, ..., "All-League": [...], SBMVP, Champion}
var retired: Array = []        # notable retired players: {n, m, p, t, ret, hof, aw, tot, seasons, ind}
var _proj := {}
var _ratings_cache := {}
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


# ================================================================ create / save / load

static func save_exists() -> bool:
	return FileAccess.file_exists(save_path)


static func create(user_idx: int) -> Franchise:
	var was := in_use
	in_use = false
	var f := Franchise.new()
	f.user_team = user_idx
	for i in range(1, Teams.COUNT + 1):
		var ro := Roster.load_team(Teams.get_team(i).name, false)
		var players := []
		for pl in ro.all_players:
			var d := player_to_dict(pl)
			d.dev = _initial_dev(int(d.ovr), int(d.age))
			d.hof = snappedf(LeagueStats.legacy_points(d), 0.1)
			f._give_contract(d, _rng_years(f._rng, d.age))
			d.tx = [{y = f.year, w = "", e = "On the %s roster when the franchise began" % Teams.get_team(i).name}]
			players.append(d)
		f.teams.append({players = players, depth = {}})
		f._fit_cap(i)
	f.sched_hist = NflSchedule.real_history()
	f._init_picks(f.year + 1)
	f._init_picks(f.year + 2)
	f._new_season(false)
	f.news.push_front("You take over the %s as general manager." % Teams.full_name(Teams.get_team(user_idx)).capitalize())
	in_use = was
	current = f
	f.save()
	return f


## Development traits for the starting rosters, from rating and age (stars grow faster).
static func _initial_dev(ovr: int, age: int) -> String:
	if ovr >= 94 or (ovr >= 90 and age <= 25):
		return "X"
	if ovr >= 88 or (ovr >= 84 and age <= 25):
		return "SS"
	if ovr >= 80 or (ovr >= 72 and age <= 24):
		return "S"
	return "N"


static func load_save() -> Franchise:
	if not save_exists():
		return null
	var d = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not d is Dictionary:
		return null
	var f := Franchise.new()
	f.year = int(d.year)
	f.user_team = int(d.user_team)
	f.phase = d.phase
	f.week = int(d.week)
	f.teams = d.teams
	f.schedule = d.schedule
	f.playoffs = d.get("playoffs", {})
	f.free_agents = d.get("free_agents", [])
	f.draft_class = d.get("draft_class", [])
	f.draft_order = d.get("draft_order", [])
	f.draft_pick = int(d.get("draft_pick", 0))
	f.news = d.get("news", [])
	f.history = d.get("history", [])
	f.draft_orig = d.get("draft_orig", [])
	f.picks = d.get("picks", [])
	f.sched_hist = d.get("sched_hist", {})
	f.awards = d.get("awards", {})
	f.retired = d.get("retired", [])
	if f.sched_hist.is_empty():
		f.sched_hist = NflSchedule.real_history()
	if f.picks.is_empty():
		f._init_picks(f.year + 1)
		f._init_picks(f.year + 2)
	current = f
	return f


func save() -> void:
	DirAccess.make_dir_recursive_absolute("user://franchise")
	var d := {year = year, user_team = user_team, phase = phase, week = week, teams = teams, schedule = schedule,
			playoffs = playoffs, free_agents = free_agents, draft_class = draft_class, draft_order = draft_order,
			draft_pick = draft_pick, news = news.slice(0, 40), history = history, draft_orig = draft_orig,
			picks = picks, sched_hist = sched_hist, awards = awards, retired = retired}
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(d))
	_ratings_cache.clear()


static func player_to_dict(pl: Player) -> Dictionary:
	return {n = pl.name, p = pl.position, m = pl.mpos, no = pl.number, age = pl.age, ht = pl.height, wt = pl.weight,
			yp = pl.years_pro, ar = pl.archetype, ovr = pl.ovr, a = pl.attr.duplicate(), sal = 0.9, yrs = 1, dev = "N"}


static func dict_to_player(d: Dictionary) -> Player:
	var pl := Player.new(d.n, d.p)
	pl.mpos = d.m
	pl.number = int(d.no)
	pl.age = int(d.age)
	pl.height = int(d.ht)
	pl.weight = int(d.wt)
	pl.years_pro = int(d.yp)
	pl.archetype = d.ar
	pl.ovr = int(d.ovr)
	for k in d.a:
		pl.attr[k] = int(d.a[k])
	if Injuries.is_out(d):
		pl.injury = str(d.inj.t)
		pl.inj_weeks = int(d.inj.wk)
	return pl


# ================================================================ teams / rosters

func team_name(idx: int) -> String:
	return Teams.get_team(idx).name


func team_index(name: String) -> int:
	for i in range(1, Teams.COUNT + 1):
		if Teams.get_team(i).name == name:
			return i
	return -1


func players_of(idx: int) -> Array:
	return teams[idx - 1].players


## The team's players who can play this week (not injured).
func active_of(idx: int) -> Array:
	return players_of(idx).filter(func(d): return not Injuries.is_out(d))


## The team a player is on (1-32), or 0 (free agent, draft prospect, retired).
func team_of(d: Dictionary) -> int:
	for i in teams.size():
		for x in teams[i].players:
			if is_same(x, d):
				return i + 1
	return 0


## When something happens, for player histories: "Week 5", "Wild Card", "Free agency" ...
func _when() -> String:
	match phase:
		"REGULAR", "PLAYOFFS": return week_label()
		"RESIGN": return "Re-signing"
		"FREE_AGENCY": return "Free agency"
		"DRAFT": return "Draft"
		"PRESEASON": return "Preseason"
	return ""


## The calendar year of what's happening now (the offseason is the next spring).
func _cal_year() -> int:
	return year if phase in ["REGULAR", "PLAYOFFS"] else year + 1


## Adds a line to a player's transaction history.
func _log(d: Dictionary, text: String) -> void:
	if not d.has("tx"):
		d.tx = []
	d.tx.append({y = _cal_year(), w = _when(), e = text})


## A game Roster for a team, built from the franchise (used by Roster.load_team). "AC" and
## "NC" are the All-Star Game teams.
func roster(name: String) -> Roster:
	var idx := team_index(name)
	var r := Roster.new()
	r.team_name = name
	var list: Array = pro_bowlers(name) if name in ["AC", "NC"] else players_of(idx)
	for d in list:
		var pl := dict_to_player(d)
		if not (pl.position in Roster.GROUPS):
			continue
		r.group(pl.position).append(pl)
		r.all_players.append(pl)
		if pl.position in Roster.RETURN_POSITIONS:
			r.krs.append(pl)
			r.prs.append(pl)
	r.auto_order_all()
	r.load_depth()
	r.set_aside_injured()
	return r


func depth_of(name: String) -> Dictionary:
	var idx := team_index(name)
	return teams[idx - 1].depth if idx > 0 else {}


func set_depth(name: String, depth: Dictionary) -> void:
	var idx := team_index(name)
	if idx > 0:
		teams[idx - 1].depth = depth
		save()


func payroll(idx: int) -> float:
	var s := 0.0
	for d in players_of(idx):
		s += float(d.sal)
	return s


func cap_space(idx: int) -> float:
	return CAP - payroll(idx)


## Team ratings (OVR / OFF / DEF), cached until something changes.
func ratings(idx: int) -> Dictionary:
	if not _ratings_cache.has(idx):
		var was := in_use
		in_use = true
		_ratings_cache[idx] = roster(team_name(idx)).team_ratings()
		in_use = was
	return _ratings_cache[idx]


func invalidate(idx: int = -1) -> void:
	if idx < 0:
		_ratings_cache.clear()
	else:
		_ratings_cache.erase(idx)


# ================================================================ contracts and value

## Pay by position (top of the market: QB ~$55M, edge ~$45M, WR ~$40M, OT / CB / DT ~$30M,
## TE / RB / safeties ~$20M, kickers ~$5M).
const POS_PAY := {"QB": 1.3, "DE": 1.05, "WR": 0.92, "CB": 0.75, "OL": 0.72, "DT": 0.72, "LB": 0.58, "FS": 0.5, "SS": 0.5,
		"TE": 0.48, "RB": 0.45, "FB": 0.12, "K": 0.12, "P": 0.1}


## What a player is worth per year on the market ($M).
static func market_salary(d: Dictionary) -> float:
	var ovr := float(d.ovr)
	var base := 0.9 + pow(maxf(0.0, ovr - 60.0), 2.3) * 0.012
	var age := int(d.age)
	if age >= 31:
		base *= 0.8
	if age >= 33:
		base *= 0.75
	return snappedf(maxf(0.9, base * POS_PAY.get(d.p, 0.8)), 0.1)


static func _rng_years(rng: RandomNumberGenerator, age: int) -> int:
	if age >= 31:
		return rng.randi_range(1, 2)
	return rng.randi_range(1, 5)


func _give_contract(d: Dictionary, years: int, premium: float = 1.0) -> void:
	d.sal = snappedf(market_salary(d) * premium * _rng.randf_range(0.85, 1.15), 0.1)
	d.yrs = years


## Scale a team's contracts down if they don't fit under the cap.
func _fit_cap(idx: int) -> void:
	var total := payroll(idx)
	var limit := CAP * 0.95
	if total > limit:
		var k := limit / total
		for d in players_of(idx):
			d.sal = snappedf(maxf(0.9, float(d.sal) * k), 0.1)


## Trade value: talent (steeply), youth, position, minus the contract.
static func trade_value(d: Dictionary) -> float:
	var ovr := float(d.ovr)
	var v := pow(maxf(1.0, ovr - 50.0), 2.2) / 40.0
	var age := int(d.age)
	if age <= 25: v *= 1.2
	elif age >= 32: v *= 0.5
	elif age >= 30: v *= 0.75
	v *= POS_PAY.get(d.p, 0.8) * 0.5 + 0.5
	v -= float(d.sal) * 0.25 * maxf(0.0, float(d.yrs) - 1.0) * 0.3
	match d.get("dev", "N"):
		"S": v *= 1.1
		"SS": v *= 1.25
		"X": v *= 1.4
	return maxf(0.5, v)


# ================================================================ season

func _new_season(advance_year: bool) -> void:
	if advance_year:
		year += 1
	phase = "REGULAR"
	week = 1
	playoffs = {}
	_make_schedule()
	_ratings_cache.clear()


## The real NFL schedule for 2026; after that the NFL's formula, from last season's
## division finishes and the home/away rotation (see nfl_schedule.gd).
func _make_schedule() -> void:
	var weeks: Array
	if NflSchedule.has_real(year):
		weeks = NflSchedule.real_weeks(year)
	else:
		var place := {}
		var s := standings()
		for div in 8:
			var ranked := _ranked(division_teams(div), s)
			for k in ranked.size():
				place[int(ranked[k])] = k
		weeks = NflSchedule.assign_weeks(NflSchedule.formula_games(year, place, sched_hist), _rng)
	schedule = []
	var pairs := []
	var real_tv := true
	for w in weeks:
		var games := []
		for g in w:
			var gm := {home = int(g[1]), away = int(g[0]), hs = -1, aw = -1}
			if g.size() >= 5:
				gm.day = g[2]
				gm.t = g[3]
				gm.net = g[4]
			else:
				real_tv = false
			games.append(gm)
			pairs.append([int(g[0]), int(g[1])])
		schedule.append(games)
	if not real_tv:
		var champ := int(history[0].champion) if not history.is_empty() else 0
		Tv.assign(schedule, year, func(gm): return float(ratings(int(gm.home)).ovr + ratings(int(gm.away)).ovr) \
				+ (3.0 if division_of(int(gm.home)) == division_of(int(gm.away)) else 0.0), champ, _rng)
	sched_hist[str(year)] = pairs
	for k in sched_hist.keys():
		if int(k) < year - 4:
			sched_hist.erase(k)


## The user's bye week (1-18), or 0.
func bye_week(idx: int) -> int:
	for w in schedule.size():
		var plays := false
		for gm in schedule[w]:
			if int(gm.home) == idx or int(gm.away) == idx:
				plays = true
				break
		if not plays:
			return w + 1
	return 0


static func _pair_key(a: int, b: int) -> String:
	return "%d-%d" % [mini(a, b), maxi(a, b)]


static func division_of(idx: int) -> int:
	return (idx - 1) / 4


static func conference_of(idx: int) -> String:
	return "AC" if idx <= 16 else "NC"


func _random_matching(used: Dictionary) -> Array:
	var order := range(1, Teams.COUNT + 1)
	order.shuffle()
	var free := order.duplicate()
	var out := []
	while not free.is_empty():
		var a: int = free.pop_front()
		var options := free.filter(func(b): return division_of(b) != division_of(a) and not used.has(_pair_key(a, b)))
		if options.is_empty():
			return []
		var b: int = options[_rng.randi_range(0, options.size() - 1)]
		free.erase(b)
		out.append([a, b])
	return out


## The user's game this week (regular season or playoffs), or {} if none.
func user_game() -> Dictionary:
	for gm in current_games():
		if (int(gm.home) == user_team or int(gm.away) == user_team) and int(gm.hs) < 0:
			return gm
	return {}


func current_games() -> Array:
	if phase == "REGULAR" and week >= 1 and week <= schedule.size():
		return schedule[week - 1]
	if phase == "PLAYOFFS":
		return playoffs.get("games", [])
	return []


func week_label() -> String:
	match phase:
		"REGULAR": return "Week %d" % week
		"PLAYOFFS": return PLAYOFF_ROUNDS[int(playoffs.get("round", 1)) - 1]
		"RESIGN": return "Re-sign Players"
		"FREE_AGENCY": return "Free Agency"
		"DRAFT": return "%d Draft" % (year + 1)
		"PRESEASON": return "Preseason"
	return phase


## Records the user's played game; `rosters` ([[team, Roster], ...]) carry its stats.
func record_user_game(home_score: int, away_score: int, rosters: Array = []) -> void:
	var gm := user_game()
	if gm.is_empty():
		return
	if phase == "PLAYOFFS" and home_score == away_score:
		# Playoff games can't end tied: settle it with a field goal in a second overtime.
		if randf() < 0.5:
			home_score += 3
		else:
			away_score += 3
	gm.hs = home_score
	gm.aw = away_score
	var box := {}
	for pair in rosters:
		var idx: int = pair[0]
		var ro: Roster = pair[1]
		var by_key := {}
		for d in players_of(idx):
			by_key[d.n + "|" + str(d.no) + "|" + d.m] = d
		for pl in ro.all_players:
			var d: Dictionary = by_key.get(pl.name + "|" + str(pl.number) + "|" + pl.mpos, {})
			var st := LeagueStats.from_player(pl)
			if d.is_empty() or st.is_empty():
				continue
			for k in st:
				LeagueStats._put(box, d, k, st[k])
		LeagueStats.mark_played(box, active_of(idx))
	_after_game(gm, box)
	save()


## Sim every unplayed game this week (the user's too unless `skip_user`).
func sim_week(skip_user: bool = false) -> void:
	if pro_bowl_pending():
		sim_pro_bowl()
	for gm in current_games():
		if int(gm.hs) >= 0:
			continue
		if skip_user and (int(gm.home) == user_team or int(gm.away) == user_team):
			continue
		var sc := sim_game(int(gm.home), int(gm.away), phase == "PLAYOFFS")
		gm.hs = sc.hs
		gm.aw = sc.aw
		_after_game(gm, sc.box)
	_maybe_advance_week()
	save()


func _after_game(gm: Dictionary, box: Dictionary = {}) -> void:
	var key := "ps" if phase == "PLAYOFFS" else "s"
	for id in box:
		var e: Array = box[id]
		var d: Dictionary = e[0]
		if not d.has(key):
			d[key] = {}
		LeagueStats.add(d[key], e[1])
	if phase == "PLAYOFFS" and int(playoffs.get("round", 0)) == 4:
		_super_bowl_mvp(gm, box)
	_game_injuries(gm, box)
	var h := Teams.get_team(int(gm.home))
	var a := Teams.get_team(int(gm.away))
	if int(gm.home) == user_team or int(gm.away) == user_team:
		var mine: int = int(gm.hs) if int(gm.home) == user_team else int(gm.aw)
		var theirs: int = int(gm.aw) if int(gm.home) == user_team else int(gm.hs)
		var res := "W" if mine > theirs else ("L" if mine < theirs else "T")
		news.push_front("%s %s: %s %d, %s %d" % [week_label(), res, a.abbr, int(gm.aw), h.abbr, int(gm.hs)])


## Injuries from a game: players who sat out count a missed game, and anyone who played
## can get hurt (see injuries.gd).
func _game_injuries(gm: Dictionary, box: Dictionary) -> void:
	for idx in [int(gm.home), int(gm.away)]:
		var abbr := Teams.get_team(idx).abbr
		var played := []
		for d in players_of(idx):
			if Injuries.is_out(d):
				var ih: Array = d.get("ih", [])
				if not d.inj.get("new", false) and not ih.is_empty():
					ih[-1].miss = int(ih[-1].get("miss", 0)) + 1
				continue
			var e = box.get(hash(d.n + "|" + str(d.no) + "|" + d.m))
			if e != null and int(e[1].get("gp", 0)) > 0:
				played.append(d)
		played.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
		for d in Injuries.roll(played, _rng):
			hurt(d, idx, Injuries.pick(d, _rng))
		invalidate(idx)


## Puts a player on the injury report: `inj` = [type, games out].
func hurt(d: Dictionary, idx: int, inj: Array) -> void:
	var out: int = inj[1]
	d.inj = {t = inj[0], wk = out, tot = out, new = true}
	if not d.has("ih"):
		d.ih = []
	var e := {y = year, w = week_label(), t = inj[0], out = -1 if out >= Injuries.SEASON else out,
			tm = Teams.get_team(idx).abbr if idx > 0 else "FA", miss = 0}
	var lose: int = Injuries.LASTING.get(inj[0], 0)
	if lose > 0:
		for k in ["SPD", "ACC", "AGI"]:
			if d.a.has(k):
				d.a[k] = maxi(20, int(d.a[k]) - lose)
		e.note = "-%d SPD / ACC / AGI" % lose
	d.ih.append(e)
	if idx == user_team:
		news.push_front("%s: %s (%s) - %s, %s." % [week_label(), d.n, d.m, str(inj[0]).to_lower(), Injuries.status(d).to_lower()])
	invalidate(idx)


## A week passes: injured players get a week closer to coming back.
func _heal_week() -> void:
	for i in teams.size():
		for d in teams[i].players:
			if _heal(d) and i + 1 == user_team:
				news.push_front("%s (%s) is back from his %s." % [d.n, d.m, str(d.ih[-1].t).to_lower() if d.has("ih") else "injury"])
	for d in free_agents:
		_heal(d)
	invalidate()


## Returns true when he's healthy again.
func _heal(d: Dictionary) -> bool:
	if not d.has("inj"):
		return false
	if d.inj.get("new", false):
		d.inj.erase("new")
		return false
	if int(d.inj.wk) >= Injuries.SEASON:
		return false      # out for the season: healthy again in the offseason
	d.inj.wk = int(d.inj.wk) - 1
	if int(d.inj.wk) <= 0:
		d.erase("inj")
		return true
	return false


func _maybe_advance_week() -> void:
	for gm in current_games():
		if int(gm.hs) < 0:
			return
	_heal_week()
	if phase == "REGULAR":
		week += 1
		if week > schedule.size():
			_give_awards()
			_start_playoffs()
	elif phase == "PLAYOFFS":
		_next_playoff_round()


func week_done() -> bool:
	for gm in current_games():
		if int(gm.hs) < 0:
			return false
	return true


## Quick sim from team ratings (touchdowns and field goals around an expected score) with a
## box score for both teams: {hs, aw, box}.
func sim_game(home: int, away: int, no_ties: bool) -> Dictionary:
	var rh := ratings(home)
	var ra := ratings(away)
	var exp_h := 22.0 + (float(rh.off) - float(ra.def)) * 0.9 + 1.5
	var exp_a := 22.0 + (float(ra.off) - float(rh.def)) * 0.9 - 0.5
	var h := _score(exp_h)
	var a := _score(exp_a)
	if h.pts == a.pts:
		# Overtime: usually someone gets a field goal or a touchdown.
		var edge := 0.5 + (float(rh.ovr) - float(ra.ovr)) * 0.02
		if no_ties or _rng.randf() < 0.9:
			var w: Dictionary = h if _rng.randf() < clampf(edge, 0.2, 0.8) else a
			if _rng.randf() < 0.6:
				w.pts += 3
				w.fg += 1
			else:
				w.pts += 6
				w.td += 1
	var box := {}
	var hp := active_of(home)
	var ap := active_of(away)
	LeagueStats.sim_offense(box, hp, ap, h.pts, h.td, h.fg, a.pts, _rng)
	LeagueStats.sim_offense(box, ap, hp, a.pts, a.td, a.fg, h.pts, _rng)
	LeagueStats.mark_played(box, hp)
	LeagueStats.mark_played(box, ap)
	return {hs = h.pts, aw = a.pts, box = box}


func _score(expected: float) -> Dictionary:
	var e := maxf(3.0, expected)
	var td := _poisson(e * 0.62 / 7.0)
	var fg := _poisson(e * 0.38 / 3.0)
	var s := td * 7 + fg * 3
	if td > 0 and _rng.randf() < 0.06:
		s -= 1      # a missed extra point
	return {pts = s, td = td, fg = fg}


func _poisson(lam: float) -> int:
	var l := exp(-lam)
	var k := 0
	var p := 1.0
	while true:
		p *= _rng.randf()
		if p <= l:
			return k
		k += 1
	return k


# ================================================================ standings

## {W, L, T, PF, PA, DW, DL, CW, CL} for every team, from the schedule's results.
func standings() -> Dictionary:
	var s := {}
	for i in range(1, Teams.COUNT + 1):
		s[i] = {w = 0, l = 0, t = 0, pf = 0, pa = 0, dw = 0, dl = 0, cw = 0, cl = 0}
	for wk in schedule:
		for gm in wk:
			var hs := int(gm.hs)
			var as_ := int(gm.aw)
			if hs < 0:
				continue
			var h := int(gm.home)
			var a := int(gm.away)
			s[h].pf += hs; s[h].pa += as_
			s[a].pf += as_; s[a].pa += hs
			var same_div := division_of(h) == division_of(a)
			var same_conf := conference_of(h) == conference_of(a)
			if hs > as_:
				s[h].w += 1; s[a].l += 1
				if same_div: s[h].dw += 1; s[a].dl += 1
				if same_conf: s[h].cw += 1; s[a].cl += 1
			elif as_ > hs:
				s[a].w += 1; s[h].l += 1
				if same_div: s[a].dw += 1; s[h].dl += 1
				if same_conf: s[a].cw += 1; s[h].cl += 1
			else:
				s[h].t += 1; s[a].t += 1
	return s


static func win_pct(r: Dictionary) -> float:
	var g := int(r.w) + int(r.l) + int(r.t)
	return 0.0 if g == 0 else (float(r.w) + 0.5 * float(r.t)) / g


func record_str(idx: int) -> String:
	var r: Dictionary = standings()[idx]
	return "%d-%d" % [r.w, r.l] + ("-%d" % r.t if int(r.t) > 0 else "")


## Teams sorted best-first by win %, then division record, conference record, point diff.
func _ranked(list: Array, s: Dictionary) -> Array:
	var out := list.duplicate()
	out.sort_custom(func(a, b):
		var ra: Dictionary = s[a]
		var rb: Dictionary = s[b]
		if win_pct(ra) != win_pct(rb): return win_pct(ra) > win_pct(rb)
		var ca := float(ra.cw) / maxf(1.0, float(ra.cw) + float(ra.cl))
		var cb := float(rb.cw) / maxf(1.0, float(rb.cw) + float(rb.cl))
		if ca != cb: return ca > cb
		return (int(ra.pf) - int(ra.pa)) > (int(rb.pf) - int(rb.pa)))
	return out


func division_teams(div: int) -> Array:
	return range(div * 4 + 1, div * 4 + 5)


## Seven playoff seeds for a conference: the four division winners, then three wild cards.
func seeds(conf: String) -> Array:
	var s := standings()
	var first_div := 0 if conf == "AC" else 4
	var winners := []
	var others := []
	for div in range(first_div, first_div + 4):
		var ranked := _ranked(division_teams(div), s)
		winners.append(ranked[0])
		others.append_array(ranked.slice(1))
	return _ranked(winners, s) + _ranked(others, s).slice(0, 3)


# ================================================================ playoffs

func _start_playoffs() -> void:
	phase = "PLAYOFFS"
	var alive := {}
	for conf in ["AC", "NC"]:
		var sd := seeds(conf)
		var list := []
		for i in sd.size():
			list.append([i + 1, sd[i]])
		alive[conf] = list
		if sd.has(user_team):
			news.push_front("You're in the playoffs as the %s #%d seed!" % [conf, sd.find(user_team) + 1])
	playoffs = {round = 1, alive = alive, games = [], champion = 0}
	_build_playoff_games()
	if not _user_alive():
		news.push_front("Your season is over: no playoffs this year.")


func _user_alive() -> bool:
	for conf in ["AC", "NC"]:
		for e in playoffs.alive[conf]:
			if int(e[1]) == user_team:
				return true
	return false


func _build_playoff_games() -> void:
	var rnd := int(playoffs.round)
	var games := []
	if rnd == 4:
		var a: Array = playoffs.alive.AC[0]
		var n: Array = playoffs.alive.NC[0]
		var s := standings()
		var home_afc := win_pct(s[int(a[1])]) >= win_pct(s[int(n[1])])
		games.append({home = int(a[1]) if home_afc else int(n[1]), away = int(n[1]) if home_afc else int(a[1]), hs = -1, aw = -1})
	else:
		for conf in ["AC", "NC"]:
			var alive: Array = playoffs.alive[conf].duplicate()
			alive.sort_custom(func(x, y): return int(x[0]) < int(y[0]))
			if rnd == 1:
				alive = alive.slice(1)      # the 1 seed has the week off
			while alive.size() >= 2:
				var hi: Array = alive.pop_front()
				var lo: Array = alive.pop_back()
				games.append({home = int(hi[1]), away = int(lo[1]), hs = -1, aw = -1})
	Tv.playoff(rnd, games, year)
	playoffs.games = games


func _next_playoff_round() -> void:
	# Remove the losers.
	for gm in playoffs.games:
		var loser: int = int(gm.away) if int(gm.hs) > int(gm.aw) else int(gm.home)
		for conf in ["AC", "NC"]:
			playoffs.alive[conf] = playoffs.alive[conf].filter(func(e): return int(e[1]) != loser)
		if loser == user_team:
			news.push_front("Eliminated in the %s." % PLAYOFF_ROUNDS[int(playoffs.round) - 1])
	if int(playoffs.round) == 4:
		if pro_bowl_pending():
			sim_pro_bowl()
		var gm: Dictionary = playoffs.games[0]
		var champ: int = int(gm.home) if int(gm.hs) > int(gm.aw) else int(gm.away)
		playoffs.champion = champ
		news.push_front("%d PIGSKIN BOWL CHAMPIONS: %s" % [year + 1, Teams.full_name(Teams.get_team(champ))])
		_season_awards().Champion = Teams.get_team(champ).abbr
		for d in players_of(champ):
			_honor(d, "Champion")
		history.push_front({year = year, champion = champ, user = record_str(user_team)})
		_start_offseason()
		return
	playoffs.round = int(playoffs.round) + 1
	_build_playoff_games()


# ================================================================ offseason

func _start_offseason() -> void:
	for i in teams.size():
		for d in teams[i].players:
			d.erase("inj")
	for d in free_agents:
		d.erase("inj")
	_archive_season()
	_progress_players()
	_hall_of_fame_vote()
	phase = "RESIGN"
	_make_draft_order()
	draft_class = _make_draft_class()
	draft_pick = 0


## A year older: young players improve, veterans decline, some retire; contracts tick down.
func _progress_players() -> void:
	var gone := []
	for ti in teams.size():
		var keep := []
		for d in teams[ti].players:
			if _age_player(d):
				keep.append(d)
			else:
				gone.append([d, ti + 1])
		teams[ti].players = keep
	for d in free_agents:
		_age_player(d)
	for r in gone:
		var d: Dictionary = r[0]
		if int(d.ovr) >= 82:
			news.push_front("%s (%s, %s) retires." % [d.n, d.m, Teams.get_team(r[1]).abbr])
		_retire(d, Teams.get_team(r[1]).abbr)
	_ratings_cache.clear()


## Returns false if he retires.
func _age_player(d: Dictionary) -> bool:
	d.age = int(d.age) + 1
	d.yp = int(d.yp) + 1
	d.yrs = int(d.yrs) - 1
	var age := int(d.age)
	var delta: float
	if age <= 22: delta = 4.0
	elif age <= 24: delta = 3.0
	elif age <= 26: delta = 1.5
	elif age <= 28: delta = 0.3
	elif age <= 30: delta = -1.2
	elif age <= 32: delta = -2.8
	else: delta = -4.5
	match d.get("dev", "N"):
		"S": delta += 1.5
		"SS": delta += 3.0
		"X": delta += 4.0
	delta += _rng.randf_range(-2.0, 2.0)
	var step := int(round(delta))
	d.ovr = clampi(int(d.ovr) + step, 40, 99)
	for k in d.a:
		var v := int(d.a[k]) + int(round(step * _rng.randf_range(0.5, 1.3)))
		if k in ["SPD", "ACC", "AGI", "COD", "JMP"] and age >= 29:
			v -= _rng.randi_range(0, 2)
		d.a[k] = clampi(v, 20, 99)
	# Retirement: QBs and kickers last longer, and stars hang on.
	var eff := age - (4 if d.p == "QB" else (5 if d.p in ["K", "P"] else 0))
	if eff >= 33 and _rng.randf() < (eff - 32) * 0.18 + maxf(0.0, 74.0 - float(d.ovr)) * 0.03 - maxf(0.0, float(d.ovr) - 85.0) * 0.02:
		return false
	if age >= 30 and int(d.ovr) < 58:
		return false
	return true


## The user's players whose contracts are up (re-sign or let go).
func expiring(idx: int) -> Array:
	return players_of(idx).filter(func(d): return int(d.yrs) <= 0)


func resign_ask(d: Dictionary) -> float:
	return snappedf(market_salary(d) * 1.05, 0.1)


## Re-sign the user's player at his asking price.
func resign(d: Dictionary, years: int) -> String:
	var ask := resign_ask(d)
	if cap_space(user_team) + float(d.sal) < ask:
		return "Not enough cap space to re-sign %s ($%.1fM)." % [d.n, ask]
	d.sal = ask
	d.yrs = years
	_log(d, "Re-signed with the %s: %d yrs, $%.1fM per year" % [Teams.get_team(user_team).name, years, ask])
	save()
	return "%s re-signed: %d years, $%.1fM per year." % [d.n, years, ask]


func release(idx: int, d: Dictionary) -> void:
	_log(d, ("Not re-signed by the %s; became a free agent" if phase == "RESIGN" else "Released by the %s") % Teams.get_team(idx).name)
	players_of(idx).erase(d)
	d.yrs = 0
	free_agents.append(d)
	invalidate(idx)
	save()


## End of the re-sign phase: unsigned players hit the market; CPU teams keep most of theirs.
func advance_from_resign() -> void:
	for idx in range(1, Teams.COUNT + 1):
		for d in expiring(idx).duplicate():
			var keep := idx != user_team and int(d.ovr) >= 68 and int(d.age) <= 31 and _rng.randf() < 0.75 \
					and cap_space(idx) > market_salary(d)
			if keep:
				_give_contract(d, _rng.randi_range(1, 4), 1.05)
				_log(d, "Re-signed with the %s: %d yrs, $%.1fM per year" % [Teams.get_team(idx).name, int(d.yrs), float(d.sal)])
			else:
				_log(d, "Contract with the %s ran out; became a free agent" % Teams.get_team(idx).name)
				players_of(idx).erase(d)
				d.yrs = 0
				free_agents.append(d)
	free_agents.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	phase = "FREE_AGENCY"
	news.push_front("Free agency opens: %d players on the market." % free_agents.size())
	_ratings_cache.clear()
	save()


func fa_ask(d: Dictionary) -> float:
	return snappedf(market_salary(d) * 1.1, 0.1)


func sign_free_agent(d: Dictionary, years: int) -> String:
	var ask := fa_ask(d)
	if players_of(user_team).size() >= ROSTER_MAX + 15:
		return "Your roster is full."
	if cap_space(user_team) < ask:
		return "Not enough cap space: %s wants $%.1fM." % [d.n, ask]
	free_agents.erase(d)
	d.sal = ask
	d.yrs = years
	players_of(user_team).append(d)
	_log(d, "Signed with the %s: %d yrs, $%.1fM per year" % [Teams.get_team(user_team).name, years, ask])
	news.push_front("Signed %s (%s, %d OVR): %d yrs, $%.1fM." % [d.n, d.m, int(d.ovr), years, ask])
	invalidate(user_team)
	save()
	return "Signed %s." % d.n


## CPU teams fill their needs from the free-agent pool.
func _cpu_free_agency(target_size: int, include_user: bool = false) -> void:
	free_agents.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	for pass_i in 3:
		for idx in range(1, Teams.COUNT + 1):
			if (idx == user_team and not include_user) or players_of(idx).size() >= target_size:
				continue
			var need := _biggest_need(idx)
			for d in free_agents:
				if (need == "" or d.p == need or pass_i == 2) and cap_space(idx) >= fa_ask(d):
					free_agents.erase(d)
					_give_contract(d, _rng.randi_range(1, 3), 1.05)
					players_of(idx).append(d)
					_log(d, "Signed with the %s: %d yrs, $%.1fM per year" % [Teams.get_team(idx).name, int(d.yrs), float(d.sal)])
					break
	_ratings_cache.clear()


## The position group where this team is thinnest relative to how many it starts.
func _biggest_need(idx: int) -> String:
	var counts := {}
	var best := {}
	for d in players_of(idx):
		counts[d.p] = counts.get(d.p, 0) + 1
		best[d.p] = maxi(best.get(d.p, 0), int(d.ovr))
	var worst := ""
	var ws := INF
	for g in ["QB", "RB", "WR", "TE", "OL", "DE", "DT", "LB", "CB", "FS", "SS", "K", "P"]:
		var want: int = Roster.STARTERS.get(g, 1) + (2 if g in ["OL", "WR", "CB", "DE", "DT", "LB"] else 1)
		var score := float(counts.get(g, 0)) / want * 50.0 + float(best.get(g, 40)) * 0.5
		if score < ws:
			ws = score
			worst = g
	return worst


func advance_from_free_agency() -> void:
	_cpu_free_agency(53)
	_refresh_draft_owners()
	phase = "DRAFT"
	news.push_front("The %d draft is on the clock." % (year + 1))
	save()


# ---------------------------------------------------------------- draft

## Worst record picks first; playoff teams by how far they went; the champion last.
func _make_draft_order() -> void:
	var s := standings()
	var non_playoff := []
	var exits := {}
	for i in range(1, Teams.COUNT + 1):
		exits[i] = 0
	# Rounds survived (from the bracket history we don't keep: approximate by seed list).
	var playoff_teams := []
	for conf in ["AC", "NC"]:
		playoff_teams.append_array(seeds(conf))
	for i in range(1, Teams.COUNT + 1):
		if not playoff_teams.has(i):
			non_playoff.append(i)
	non_playoff = _ranked(non_playoff, s)
	non_playoff.reverse()
	var po := _ranked(playoff_teams, s)
	po.reverse()
	var champ := int(playoffs.get("champion", 0))
	if po.has(champ):
		po.erase(champ)
		po.append(champ)
	var one_round: Array = non_playoff + po
	draft_orig = []
	for r in DRAFT_ROUNDS:
		draft_orig.append_array(one_round)
	_refresh_draft_owners()


const FIRST := ["James", "Michael", "Jalen", "Tyler", "Marcus", "Isaiah", "Caleb", "Jaylen", "Bryce", "Elijah", "Trey",
		"Cameron", "Darius", "Malik", "Xavier", "Devin", "Jordan", "Brandon", "Justin", "Kobe", "Zion", "Quinn", "Drew",
		"Cole", "Logan", "Mason", "Ty", "Jaxon", "Amari", "Deion", "Tavion", "Keon", "Rashad", "Omari", "Nate", "Luke",
		"Carson", "Brock", "Dante", "Tre", "Josiah", "Micah", "Jabari", "Kendrick", "Roman", "Chase", "Aidan", "Grant"]
const LAST := ["Johnson", "Williams", "Brown", "Jackson", "Davis", "Harris", "Robinson", "Walker", "Young", "Allen",
		"King", "Wright", "Scott", "Green", "Baker", "Adams", "Nelson", "Hill", "Campbell", "Mitchell", "Carter",
		"Roberts", "Turner", "Phillips", "Parker", "Evans", "Edwards", "Collins", "Stewart", "Morris", "Rogers", "Reed",
		"Cook", "Bell", "Murphy", "Bailey", "Cooper", "Howard", "Ward", "Brooks", "Sanders", "Price", "Bennett", "Wood",
		"Barnes", "Ross", "Henderson", "Coleman", "Jenkins", "Perry", "Powell", "Long", "Patterson", "Hughes", "Washington"]
const CLASS_MIX := {"QB": 12, "RB": 18, "FB": 3, "WR": 32, "TE": 16, "OL": 42, "DE": 26, "DT": 22, "LB": 24, "CB": 30,
		"FS": 10, "SS": 10, "K": 3, "P": 3}


## Prospects modeled on real players at each position, scaled to their grade.
func _make_draft_class() -> Array:
	var by_pos := {}
	for t in teams:
		for d in t.players:
			if not by_pos.has(d.p):
				by_pos[d.p] = []
			by_pos[d.p].append(d)
	var slots := []
	for pos in CLASS_MIX:
		for i in CLASS_MIX[pos]:
			slots.append(pos)
	slots.shuffle()
	var used := {}
	for t in teams:
		for d in t.players:
			used[d.n] = true
	for d in free_agents:
		used[d.n] = true
	var out := []
	var n := slots.size()
	for i in n:
		var pos: String = slots[i]
		var templates: Array = by_pos.get(pos, [])
		if templates.is_empty():
			continue
		var tpl: Dictionary = templates[_rng.randi_range(0, templates.size() - 1)]
		# Grade: the top of the class is ~78-80, the bottom ~52.
		var target := int(round(80.0 - 28.0 * pow(float(i) / n, 0.7) + _rng.randf_range(-3.0, 3.0)))
		if pos in ["K", "P"]:
			target -= 6
		var d := tpl.duplicate(true)
		for tries in 40:
			d.n = FIRST[_rng.randi_range(0, FIRST.size() - 1)] + " " + LAST[_rng.randi_range(0, LAST.size() - 1)]
			if tries == 39:
				d.n += " Jr"
			if not used.has(d.n):
				break
		used[d.n] = true
		d.erase("car")
		d.erase("aw")
		d.erase("s")
		d.erase("ps")
		for k in ["tx", "ih", "inj", "hof"]:
			d.erase(k)
		d.hof = 0.0
		d.age = _rng.randi_range(21, 23)
		d.yp = 0
		d.no = _rng.randi_range(1, 99)
		var shift := target - int(tpl.ovr)
		for k in d.a:
			d.a[k] = clampi(int(tpl.a[k]) + int(round(shift * _rng.randf_range(0.7, 1.1))), 25, 99)
		d.ovr = clampi(target, 45, 85)
		var roll := _rng.randf()
		d.dev = "X" if roll < 0.01 else ("SS" if roll < 0.05 else ("S" if roll < 0.2 else "N"))
		d.sal = 0.9
		d.yrs = 4
		out.append(d)
	out.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	return out


func draft_team_on_clock() -> int:
	return int(draft_order[draft_pick]) if draft_pick < draft_order.size() else 0


func draft_round() -> int:
	return draft_pick / 32 + 1


func draft_done() -> bool:
	return draft_pick >= draft_order.size() or draft_class.is_empty()


## Rookie scale: the top picks get the most.
func _rookie_salary(pick: int) -> float:
	if pick < 32:
		return snappedf(lerpf(9.5, 3.0, pick / 31.0), 0.1)
	if pick < 64:
		return 1.8
	return snappedf(_rng.randf_range(0.9, 1.2), 0.1)


func draft_player(d: Dictionary) -> String:
	var team := draft_team_on_clock()
	if team == 0:
		return ""
	draft_class.erase(d)
	d.sal = _rookie_salary(draft_pick)
	d.yrs = 4
	players_of(team).append(d)
	var via := ""
	if draft_pick < draft_orig.size() and int(draft_orig[draft_pick]) != team:
		via = " (via %s)" % Teams.get_team(int(draft_orig[draft_pick])).abbr
	var msg := "Round %d, pick %d%s: %s select %s (%s, %d OVR)." % [draft_round(), draft_pick % 32 + 1, via, Teams.get_team(team).abbr, d.n, d.m, int(d.ovr)]
	_log(d, "Drafted by the %s: round %d, pick %d (#%d overall)%s" % [Teams.get_team(team).name, draft_round(), draft_pick % 32 + 1, draft_pick + 1, via])
	if team == user_team:
		news.push_front(msg)
	draft_pick += 1
	invalidate(team)
	return msg


## CPU teams pick until it's the user's turn (or the draft is over).
func sim_draft_to_user() -> void:
	while not draft_done() and draft_team_on_clock() != user_team:
		var team := draft_team_on_clock()
		var need := _biggest_need(team)
		var best: Dictionary = {}
		var bs := -INF
		for i in mini(12, draft_class.size()):
			var d: Dictionary = draft_class[i]
			var sc := float(d.ovr) + (4.0 if d.p == need else 0.0) + _rng.randf_range(-2.0, 2.0)
			if sc > bs:
				bs = sc
				best = d
		draft_player(best)
	save()


func auto_pick_user() -> void:
	if draft_team_on_clock() != user_team or draft_class.is_empty():
		return
	var need := _biggest_need(user_team)
	var best: Dictionary = draft_class[0]
	for i in mini(5, draft_class.size()):
		if draft_class[i].p == need:
			best = draft_class[i]
			break
	draft_player(best)
	save()


func advance_from_draft() -> void:
	while not draft_done():
		if draft_team_on_clock() == user_team:
			auto_pick_user()
		else:
			sim_draft_to_user()
	# Undrafted prospects go to free agency.
	for d in draft_class:
		d.yrs = 0
		_log(d, "Went undrafted; became a free agent")
		free_agents.append(d)
	draft_class = []
	picks = picks.filter(func(p): return int(p.y) != year + 1)
	phase = "PRESEASON"
	news.push_front("Training camp: get your roster down to %d." % ROSTER_MAX)
	save()


## Start the new season: CPU teams cut down, the user is cut to the limit if needed.
func advance_to_season() -> String:
	var note := ""
	_cpu_free_agency(50)
	for idx in range(1, Teams.COUNT + 1):
		var list := players_of(idx)
		if list.size() > ROSTER_MAX:
			list.sort_custom(func(a, b): return trade_value(a) > trade_value(b))
			var cut := list.slice(ROSTER_MAX)
			for d in cut:
				_log(d, "Released by the %s in final cuts" % Teams.get_team(idx).name)
				list.erase(d)
				d.yrs = 0
				free_agents.append(d)
			if idx == user_team:
				note = "Released %d players to get to %d." % [cut.size(), ROSTER_MAX]
		_fit_cap(idx)
		teams[idx - 1].depth = {}
	# Too few players: the league fills the user's roster with the best cheap free agents.
	var mine := players_of(user_team)
	if mine.size() < ROSTER_MIN:
		var need := ROSTER_MIN - mine.size()
		var cheap := free_agents.filter(func(d): return fa_ask(d) <= 2.0)
		cheap.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
		var signed := 0
		for d in cheap:
			if signed >= need or cap_space(user_team) < fa_ask(d):
				break
			free_agents.erase(d)
			d.sal = fa_ask(d)
			d.yrs = 1
			mine.append(d)
			_log(d, "Signed with the %s: 1 yr, $%.1fM" % [Teams.get_team(user_team).name, float(d.sal)])
			signed += 1
		if signed > 0:
			note = (note + " " if note != "" else "") + "Signed %d free agents to reach the %d-man minimum." % [signed, ROSTER_MIN]
	free_agents = free_agents.filter(func(d): return int(d.ovr) >= 50).slice(0, 300)
	_new_season(true)
	_init_picks(year + 2)
	news.push_front("The %d season kicks off!" % year)
	save()
	return note


# ================================================================ trades

func _trade_val(x: Dictionary) -> float:
	return pick_value(x) if x.has("r") else trade_value(x)


## The CPU accepts when what it gets is worth at least what it gives (and it fits). Players
## and draft picks can go either way.
func evaluate_trade(partner: int, give: Array, get: Array) -> Dictionary:
	if give.is_empty() and get.is_empty():
		return {ok = false, msg = "Pick players or draft picks to trade."}
	var v_give := 0.0
	var v_get := 0.0
	var s_give := 0.0
	var s_get := 0.0
	for d in give:
		v_give += _trade_val(d)
		s_give += 0.0 if d.has("r") else float(d.sal)
	for d in get:
		v_get += _trade_val(d)
		s_get += 0.0 if d.has("r") else float(d.sal)
	if cap_space(partner) + s_get - s_give < 0:
		return {ok = false, msg = "%s can't fit that salary under the cap." % Teams.get_team(partner).name}
	if cap_space(user_team) + s_give - s_get < 0:
		return {ok = false, msg = "That would put you over the cap."}
	if v_give < v_get * 1.05:
		return {ok = false, msg = "%s say no. They want more value (%.0f offered vs %.0f asked)." % [Teams.get_team(partner).name, v_give, v_get * 1.05]}
	return {ok = true, msg = "%s accept!" % Teams.get_team(partner).name}


func _trade_name(x: Dictionary) -> String:
	return pick_label(x) if x.has("r") else x.n


func execute_trade(partner: int, give: Array, get: Array) -> void:
	for d in give:
		if d.has("r"):
			d.own = partner
		else:
			players_of(user_team).erase(d)
			players_of(partner).append(d)
			_log(d, "Traded from the %s to the %s" % [Teams.get_team(user_team).name, Teams.get_team(partner).name])
	for d in get:
		if d.has("r"):
			d.own = user_team
		else:
			players_of(partner).erase(d)
			players_of(user_team).append(d)
			_log(d, "Traded from the %s to the %s" % [Teams.get_team(partner).name, Teams.get_team(user_team).name])
	teams[user_team - 1].depth = {}
	teams[partner - 1].depth = {}
	_refresh_draft_owners()
	news.push_front("Trade with %s: got %s for %s." % [Teams.get_team(partner).abbr,
			", ".join(get.map(_trade_name)), ", ".join(give.map(_trade_name))])
	invalidate()
	save()


# ================================================================ draft picks

func _init_picks(draft_year: int) -> void:
	for r in range(1, DRAFT_ROUNDS + 1):
		for o in range(1, Teams.COUNT + 1):
			picks.append({y = draft_year, r = r, o = o, own = o})


## A team's picks, soonest and highest first.
func picks_of(idx: int) -> Array:
	var l := picks.filter(func(p): return int(p.own) == idx)
	l.sort_custom(func(a, b): return int(a.y) * 10 + int(a.r) < int(b.y) * 10 + int(b.r))
	return l


func pick_label(p: Dictionary) -> String:
	var t := "%d Round %d" % [int(p.y), int(p.r)]
	if int(p.o) != int(p.own):
		t += " (%s)" % Teams.get_team(int(p.o)).abbr
	return t


## Where a pick is projected to land (1-224 overall).
func pick_slot(p: Dictionary) -> int:
	var r := int(p.r)
	if int(p.y) != year + 1:
		return (r - 1) * 32 + 16
	if not draft_orig.is_empty() and phase in ["RESIGN", "FREE_AGENCY", "DRAFT"]:
		return (r - 1) * 32 + draft_orig.slice(0, 32).find(int(p.o)) + 1
	var key := "%d-%d-%s" % [year, week, phase]
	if _proj.get("key", "") != key:
		var s := standings()
		var order := _ranked(range(1, Teams.COUNT + 1), s)
		order.reverse()
		_proj = {key = key, order = order}
	var idx: int = _proj.order.find(int(p.o))
	var progress := clampf(float(week - 1) / 17.0, 0.0, 1.0) if phase == "REGULAR" else 1.0
	return (r - 1) * 32 + int(round(lerpf(16.5, idx + 1, progress)))


## Trade value of a pick: what the player taken there is expected to be worth (the class
## runs from ~80 OVR at the top to ~57 at the end), plus a premium for cheap rookie deals
## and the top picks. Future years count a little less.
func pick_value(p: Dictionary) -> float:
	var n := pick_slot(p)
	var ovr := 80.0 - 28.0 * pow(float(n - 1) / 272.0, 0.7)
	var v := pow(maxf(1.0, ovr - 50.0), 2.2) / 40.0 * 1.275 * (1.0 + 0.8 * exp(-float(n - 1) / 10.0))
	if int(p.y) > year + 1:
		v *= 0.85
	return maxf(0.5, v)


func _refresh_draft_owners() -> void:
	draft_order = []
	var owner := {}
	for p in picks:
		if int(p.y) == year + 1:
			owner["%d-%d" % [int(p.r), int(p.o)]] = int(p.own)
	for i in draft_orig.size():
		var o := int(draft_orig[i])
		draft_order.append(owner.get("%d-%d" % [i / 32 + 1, o], o))


# ================================================================ supersim

## Sims ahead (the user's games too): "week" (to week `to_week`), "regular" (end of the
## regular season), "playoffs" (through the Pigskin Bowl) or "next_season" (and the whole
## offseason, with the user's moves made automatically).
func supersim(target: String, to_week: int = 0) -> String:
	var start := "%s, %s" % [week_label(), record_str(user_team)]
	match target:
		"week":
			while phase == "REGULAR" and week < to_week:
				sim_week(false)
		"regular":
			while phase == "REGULAR":
				sim_week(false)
		"playoffs":
			while phase in ["REGULAR", "PLAYOFFS"]:
				sim_week(false)
		"next_season":
			while phase in ["REGULAR", "PLAYOFFS"]:
				sim_week(false)
			auto_offseason()
	save()
	if target == "next_season" and phase == "REGULAR":
		return "Supersim done: welcome to the %d season." % year
	match phase:
		"REGULAR": return "Supersim done: %s, you're %s." % [week_label(), record_str(user_team)]
		"PLAYOFFS": return "Supersim done: %s. You finished %s." % [week_label(), record_str(user_team)]
	if not history.is_empty() and target == "playoffs":
		return "%s won the Pigskin Bowl." % Teams.get_team(int(history[0].champion)).name
	return "Supersim done: %s." % week_label()


## The offseason on autopilot for the user: re-sign good players who fit, fill holes in free
## agency, best-available draft picks, cut down to the limit.
func auto_offseason() -> String:
	if phase == "RESIGN":
		var exp := expiring(user_team)
		exp.sort_custom(func(a, b): return trade_value(a) > trade_value(b))
		for d in exp:
			if int(d.ovr) >= 70 and int(d.age) <= 31 and cap_space(user_team) + float(d.sal) >= resign_ask(d) + 5.0:
				var age := int(d.age)
				resign(d, 4 if age <= 26 else (3 if age <= 29 else 2))
		advance_from_resign()
	if phase == "FREE_AGENCY":
		_cpu_free_agency(53, true)
		advance_from_free_agency()
	if phase == "DRAFT":
		advance_from_draft()
	if phase == "PRESEASON":
		return advance_to_season()
	return ""


# ================================================================ stats

## A player's stats for the season on screen (`year`): this season's while it's being played,
## then the archived line in the offseason.
func season_stats(d: Dictionary, po: bool) -> Dictionary:
	if phase in ["REGULAR", "PLAYOFFS"]:
		return d.get("ps" if po else "s", {})
	for c in d.get("car", []):
		if int(c.y) == year:
			return c.get("ps" if po else "s", {})
	return {}


## Everyone with a team (and free agents in the offseason): [[player, team abbr]].
func league_players() -> Array:
	var out := []
	for i in range(1, Teams.COUNT + 1):
		var ab := Teams.get_team(i).abbr
		for d in players_of(i):
			out.append([d, ab])
	if not phase in ["REGULAR", "PLAYOFFS"]:
		for d in free_agents:
			out.append([d, "FA"])
	return out


static func career_totals(d: Dictionary, po: bool = false) -> Dictionary:
	var t := {}
	for c in d.get("car", []):
		LeagueStats.add(t, c.get("ps" if po else "s", {}))
	return t


# ================================================================ awards

func _season_awards() -> Dictionary:
	var k := str(year)
	if not awards.has(k):
		awards[k] = {}
	return awards[k]


func _honor(d: Dictionary, code: String) -> void:
	if not d.has("aw"):
		d.aw = []
	d.aw.append("%d %s" % [year, code])


func _award_entry(d: Dictionary, idx: int, s: Dictionary) -> Dictionary:
	return {n = d.n, m = d.m, p = d.p, t = Teams.get_team(idx).abbr, line = LeagueStats.line(d, s)}


## MVP, Offensive / Defensive Player of the Year, the rookie awards and the All-League team,
## from the regular season's stats (and the team's record for MVP).
func _give_awards() -> void:
	var st := standings()
	var pool := []
	for i in range(1, Teams.COUNT + 1):
		for d in players_of(i):
			var s: Dictionary = d.get("s", {})
			if int(s.get("gp", 0)) >= 8:
				pool.append([d, i, s])
	if pool.is_empty():
		return
	var aw := _season_awards()
	var taken := {}
	var best := func(score: Callable, rookies: bool) -> Array:
		var top := []
		var ts := -INF
		for e in pool:
			if rookies and int(e[0].yp) != 0:
				continue
			if taken.has(e[0].n + str(e[0].no)):
				continue
			var v: float = score.call(e)
			if v > ts:
				ts = v
				top = e
		return top
	var mvp_score := func(e: Array) -> float:
		var d: Dictionary = e[0]
		var k := 1.25 if d.p == "QB" else (0.8 if d.p in ["RB", "WR", "TE"] else 0.0)
		return LeagueStats.off_score(e[2]) * k * (0.55 + win_pct(st[e[1]]))
	var off_score := func(e: Array) -> float:
		var d: Dictionary = e[0]
		return LeagueStats.off_score(e[2]) * (0.8 if d.p == "QB" else 1.0) if d.p in OFF_SKILL else -INF
	var def_score := func(e: Array) -> float:
		var d: Dictionary = e[0]
		return LeagueStats.def_score(e[2]) + float(d.ovr) * 0.2 if d.p in LeagueStats.DEFENSE else -INF
	for spec in [["MVP", mvp_score, false], ["OPOY", off_score, false], ["DPOY", def_score, false],
			["OROY", off_score, true], ["DROY", def_score, true]]:
		var e: Array = best.call(spec[1], spec[2])
		if e.is_empty():
			continue
		var d: Dictionary = e[0]
		aw[spec[0]] = _award_entry(d, e[1], e[2])
		_honor(d, spec[0])
		if spec[0] in ["MVP", "OPOY", "DPOY"]:
			taken[d.n + str(d.no)] = true
		news.push_front("%d %s: %s (%s, %s) - %s" % [year, spec[0], d.n, d.m, Teams.get_team(e[1]).abbr, aw[spec[0]].line])
	# All-League: production plus how good he is.
	var team := []
	var slots := []
	for grp in LeagueStats.ALL_PRO:
		if grp == "OL":
			slots.append(["OL", ["LT", "RT"], 2])
			slots.append(["OL", ["LG", "RG"], 2])
			slots.append(["OL", ["C"], 1])
		else:
			slots.append([grp, [], LeagueStats.ALL_PRO[grp]])
	for slot in slots:
		var list := pool.filter(func(e): return e[0].p == slot[0] and (slot[1].is_empty() or e[0].m in slot[1]))
		list.sort_custom(func(a, b): return _all_pro_score(a) > _all_pro_score(b))
		for e in list.slice(0, slot[2]):
			team.append(_award_entry(e[0], e[1], e[2]))
			_honor(e[0], "All-League")
	aw["All-League"] = team
	# All-Star Game: the best of each conference at every position.
	var pb := {AC = [], NC = []}
	for conf in ["AC", "NC"]:
		for slot in LeagueStats.PRO_BOWL_SLOTS:
			var list := pool.filter(func(e): return conference_of(e[1]) == conf and e[0].p == slot[0] \
					and (slot[1].is_empty() or e[0].m in slot[1]))
			list.sort_custom(func(a, b): return _all_pro_score(a) > _all_pro_score(b))
			for e in list.slice(0, slot[2]):
				var ent := _award_entry(e[0], e[1], e[2])
				ent.key = _pkey(e[0])
				ent.ti = e[1]
				pb[conf].append(ent)
				_honor(e[0], "All-Star")
	aw["ProBowl"] = pb
	var mine: Array = pb.AC.filter(func(x): return int(x.ti) == user_team) + pb.NC.filter(func(x): return int(x.ti) == user_team)
	news.push_front("%d All-Star Game: %d of your players were picked%s." % [year, mine.size(),
			(" (" + ", ".join(mine.slice(0, 4).map(func(x): return x.n)) + ("..." if mine.size() > 4 else "") + ")") if not mine.is_empty() else ""])


const OFF_SKILL := ["QB", "RB", "FB", "WR", "TE"]


static func _pkey(d: Dictionary) -> String:
	return d.n + "|" + str(d.no) + "|" + d.m


## The All-Star Game players of a conference (player dictionaries, from this season's picks).
func pro_bowlers(conf: String) -> Array:
	var pb: Dictionary = awards.get(str(year), {}).get("ProBowl", {})
	var out := []
	for ent in pb.get(conf, []):
		var ti := int(ent.ti)
		for d in players_of(ti):
			if _pkey(d) == ent.key:
				out.append(d)
				break
	return out


## The All-Star Game is played the week before the Pigskin Bowl.
func pro_bowl_pending() -> bool:
	return phase == "PLAYOFFS" and int(playoffs.get("round", 0)) == 4 and not playoffs.has("pro_bowl") \
			and awards.get(str(year), {}).has("ProBowl")


func sim_pro_bowl() -> void:
	var afc := pro_bowlers("AC")
	var nfc := pro_bowlers("NC")
	var was := in_use
	in_use = true
	var ra := roster("AC").team_ratings()
	var rn := roster("NC").team_ratings()
	in_use = was
	# All-star games are high scoring.
	var a := _score(30.0 + (float(ra.off) - float(rn.def)) * 0.6)
	var n := _score(30.0 + (float(rn.off) - float(ra.def)) * 0.6)
	if a.pts == n.pts:
		a.pts += 3
		a.fg += 1
	var box := {}
	LeagueStats.sim_offense(box, afc, nfc, a.pts, a.td, a.fg, n.pts, _rng)
	LeagueStats.sim_offense(box, nfc, afc, n.pts, n.td, n.fg, a.pts, _rng)
	_finish_pro_bowl(a.pts, n.pts, box)


## The user played the All-Star Game: `rosters` = [[conf, Roster], ...] for its stats.
func record_pro_bowl(afc_pts: int, nfc_pts: int, rosters: Array) -> void:
	if afc_pts == nfc_pts:
		afc_pts += 3 if _rng.randf() < 0.5 else 0
		nfc_pts += 3 if afc_pts == nfc_pts else 0
	var box := {}
	for pair in rosters:
		var by_key := {}
		for d in pro_bowlers(pair[0]):
			by_key[_pkey(d)] = d
		for pl in (pair[1] as Roster).all_players:
			var d: Dictionary = by_key.get(pl.name + "|" + str(pl.number) + "|" + pl.mpos, {})
			var st := LeagueStats.from_player(pl)
			if d.is_empty() or st.is_empty():
				continue
			for k in st:
				LeagueStats._put(box, d, k, st[k])
	_finish_pro_bowl(afc_pts, nfc_pts, box)
	save()


func _finish_pro_bowl(afc_pts: int, nfc_pts: int, box: Dictionary) -> void:
	var winner := "AC" if afc_pts > nfc_pts else "NC"
	var team := pro_bowlers(winner)
	var best: Dictionary = {}
	var bst := {}
	var bs := -INF
	for id in box:
		var d: Dictionary = box[id][0]
		var st: Dictionary = box[id][1]
		if not team.has(d):
			continue
		var v := maxf(LeagueStats.off_score(st), LeagueStats.def_score(st) * 1.3)
		if v > bs:
			bs = v
			best = d
			bst = st
	playoffs.pro_bowl = {afc = afc_pts, nfc = nfc_pts}
	var game := {afc = afc_pts, nfc = nfc_pts}
	if not best.is_empty():
		var ti := 0
		for ent in awards[str(year)].ProBowl[winner]:
			if ent.key == _pkey(best):
				ti = int(ent.ti)
		game.mvp = _award_entry(best, ti, bst)
		_honor(best, "PBMVP")
	_season_awards().ProBowlGame = game
	news.push_front("All-Star Game: AC %d, NC %d%s" % [afc_pts, nfc_pts, (" - MVP %s (%s, %s)" % [game.mvp.n, game.mvp.m, game.mvp.t]) if game.has("mvp") else ""])


static func _all_pro_score(e: Array) -> float:
	var d: Dictionary = e[0]
	var s: Dictionary = e[2]
	match d.p:
		"QB", "RB", "FB", "WR", "TE": return LeagueStats.off_score(s) + float(d.ovr)
		"OL", "P": return float(d.ovr)
		"K": return LeagueStats.g(s, "fgm") * 2.0 + float(d.ovr) * 0.5
	return LeagueStats.def_score(s) + float(d.ovr) * 0.8


func _super_bowl_mvp(gm: Dictionary, box: Dictionary) -> void:
	var winner: int = int(gm.home) if int(gm.hs) > int(gm.aw) else int(gm.away)
	var roster := players_of(winner)
	var best: Dictionary = {}
	var bs := -INF
	var bst := {}
	for id in box:
		var d: Dictionary = box[id][0]
		var s: Dictionary = box[id][1]
		if not roster.has(d):
			continue
		var v := maxf(LeagueStats.off_score(s) * (1.1 if d.p == "QB" else 1.0), LeagueStats.def_score(s) * 1.3)
		if v > bs:
			bs = v
			best = d
			bst = s
	if best.is_empty():
		return
	_season_awards().SBMVP = _award_entry(best, winner, bst)
	_honor(best, "SBMVP")
	news.push_front("Pigskin Bowl MVP: %s (%s) - %s" % [best.n, best.m, LeagueStats.line(best, bst)])


# ================================================================ careers and the Hall of Fame

## End of the season: stats go into each player's career, with Hall of Fame points.
func _archive_season() -> void:
	var all := []
	for i in range(1, Teams.COUNT + 1):
		for d in players_of(i):
			all.append([d, Teams.get_team(i).abbr])
	for d in free_agents:
		all.append([d, "FA"])
	for e in all:
		var d: Dictionary = e[0]
		var s: Dictionary = d.get("s", {})
		var ps: Dictionary = d.get("ps", {})
		if s.is_empty() and ps.is_empty():
			continue
		if not d.has("car"):
			d.car = []
		d.car.append({y = year, t = e[1], s = s, ps = ps, o = int(d.ovr), a = int(d.age)})
		var honors := []
		for a in d.get("aw", []):
			if str(a).begins_with(str(year) + " "):
				honors.append(str(a).substr(5))
		if int(s.get("gp", 0)) + int(ps.get("gp", 0)) > 0:
			d.hof = snappedf(float(d.get("hof", 0.0)) + LeagueStats.season_hof_points(d, s, honors), 0.1)
		d.s = {}
		d.ps = {}


func _retire(d: Dictionary, team_abbr: String) -> void:
	if float(d.get("hof", 0.0)) < 40.0:
		return
	retired.append({n = d.n, m = d.m, p = d.p, t = team_abbr, ret = year, hof = float(d.hof), aw = d.get("aw", []),
			tot = career_totals(d), seasons = d.get("car", []).size(), yp = int(d.yp), ovr = int(d.ovr), ind = 0})


## Retired players become eligible after HOF_WAIT seasons; the voters take the deserving.
func _hall_of_fame_vote() -> void:
	var cls := []
	var ballot := retired.filter(func(r): return int(r.ind) == 0 and year - int(r.ret) >= LeagueStats.HOF_WAIT)
	for r in ballot:
		r.vote = float(r.hof) * _rng.randf_range(0.9, 1.1)
	ballot.sort_custom(func(a, b): return float(a.vote) > float(b.vote))
	for r in ballot:
		if float(r.vote) >= LeagueStats.HOF_SCORE and cls.size() < LeagueStats.HOF_CLASS_MAX:
			r.ind = year + 1
			cls.append(r)
		elif year - int(r.ret) >= LeagueStats.HOF_WAIT + 20:
			r.ind = -1      # off the ballot
		r.erase("vote")
	if not cls.is_empty():
		news.push_front("Hall of Fame Class of %d: %s" % [year + 1, ", ".join(cls.map(func(r): return "%s (%s)" % [r.n, r.m]))])


func hall_of_fame() -> Array:
	var l := retired.filter(func(r): return int(r.ind) > 0)
	l.sort_custom(func(a, b): return int(a.ind) > int(b.ind) or (int(a.ind) == int(b.ind) and float(a.hof) > float(b.hof)))
	return l


func hof_waiting() -> Array:
	var l := retired.filter(func(r): return int(r.ind) == 0)
	l.sort_custom(func(a, b): return float(a.hof) > float(b.hof))
	return l
