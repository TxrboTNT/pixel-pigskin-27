class_name LeagueStats
extends RefCounted
## Player stats for franchise mode: box scores for simulated games (from the score, the
## teams' ratings and the depth at each position), stats from games the user plays, season
## awards and Hall of Fame scoring.
##
## Stat keys (a player's stats only hold the keys he has):
##   gp  games played
##   cmp att py ptd pi sck   passing (sck = sacks taken)
##   ra ry rtd               rushing
##   rec rcy rctd            receiving
##   tk sk di                defense: tackles, sacks, interceptions
##   fgm fga xpm xpa         kicking

const AWARDS := ["MVP", "OPOY", "DPOY", "OROY", "DROY"]
const AWARD_NAMES := {"MVP": "Most Valuable Player", "OPOY": "Offensive Player of the Year",
		"DPOY": "Defensive Player of the Year", "OROY": "Offensive Rookie of the Year",
		"DROY": "Defensive Rookie of the Year", "SBMVP": "Pigskin Bowl MVP", "PBMVP": "All-Star Game MVP"}
const ALL_PRO := {"QB": 1, "RB": 1, "WR": 3, "TE": 1, "OL": 5, "DE": 2, "DT": 2, "LB": 3, "CB": 2, "FS": 1, "SS": 1, "K": 1, "P": 1}
const OFFENSE := ["QB", "RB", "FB", "WR", "TE", "OL"]
const DEFENSE := ["DE", "DT", "LB", "CB", "FS", "SS"]
## Hall of Fame: retired players wait this many seasons, then need this score.
const HOF_WAIT := 5
const HOF_SCORE := 150.0
const HOF_CLASS_MAX := 7
const AWARD_POINTS := {"MVP": 40.0, "OPOY": 25.0, "DPOY": 25.0, "OROY": 8.0, "DROY": 8.0, "SBMVP": 10.0, "All-League": 12.0,
		"Champion": 4.0, "All-Star": 3.0, "PBMVP": 2.0}
## All-Star Game roster per conference: [group, detailed positions (empty = any), count].
const PRO_BOWL_SLOTS := [["QB", [], 3], ["RB", [], 3], ["FB", [], 1], ["WR", [], 4], ["TE", [], 2],
		["OL", ["LT", "RT"], 3], ["OL", ["LG", "RG"], 3], ["OL", ["C"], 2], ["DE", [], 3], ["DT", [], 3],
		["LB", [], 4], ["CB", [], 4], ["FS", [], 2], ["SS", [], 2], ["K", [], 1], ["P", [], 1]]


static func add(into: Dictionary, from: Dictionary) -> void:
	for k in from:
		into[k] = into.get(k, 0) + from[k]


static func g(s: Dictionary, k: String) -> float:
	return float(s.get(k, 0))


## A played game's stats for one player (from the game engine's Player).
static func from_player(pl: Player) -> Dictionary:
	var s := {}
	var pairs := [["cmp", pl.completions], ["att", pl.attempts], ["py", pl.pass_yds], ["ptd", pl.pass_tds],
			["pi", pl.ints_thrown], ["sck", pl.sacks_taken], ["ra", pl.rush_att], ["ry", pl.rush_yds],
			["rtd", pl.rush_tds], ["rec", pl.catches], ["rcy", pl.rec_yds], ["rctd", pl.rec_tds],
			["tk", pl.solo_tackles + pl.assist_tackles], ["sk", pl.sacks], ["di", pl.ints],
			["fgm", pl.fg_made], ["fga", pl.fg_att], ["xpm", pl.xp_made], ["xpa", pl.xp_att]]
	for p in pairs:
		if p[1] != 0:
			s[p[0]] = p[1]
	return s


# ================================================================ simulated box scores

## Players of a position group on a team, best first.
static func _depth(players: Array, group: String) -> Array:
	var l := players.filter(func(d): return d.p == group)
	l.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	return l


static func _put(box: Dictionary, d: Dictionary, k: String, v) -> void:
	if v == 0 or d.is_empty():
		return
	var id := hash(d.n + "|" + str(d.no) + "|" + d.m)
	if not box.has(id):
		box[id] = [d, {}]
	var s: Dictionary = box[id][1]
	s[k] = s.get(k, 0) + v


static func _pick_weighted(entries: Array, rng: RandomNumberGenerator) -> Dictionary:
	var total := 0.0
	for e in entries:
		total += float(e[1])
	var r := rng.randf() * total
	for e in entries:
		r -= float(e[1])
		if r <= 0.0:
			return e[0]
	return entries[entries.size() - 1][0] if not entries.is_empty() else {}


static func _poisson(lam: float, rng: RandomNumberGenerator) -> int:
	var l := exp(-lam)
	var k := 0
	var p := 1.0
	while k < 30:
		p *= rng.randf()
		if p <= l:
			return k
		k += 1
	return k


## One team's offense against the other's defense in a simulated game. Adds to `box`
## ({id: [player dict, stats]}): passing, rushing, receiving, kicking for the offense and
## tackles, sacks, interceptions for the defense.
static func sim_offense(box: Dictionary, off: Array, def: Array, pts: int, tds: int, fgs: int, opp_pts: int, rng: RandomNumberGenerator) -> void:
	var qbs := _depth(off, "QB")
	var rbs := _depth(off, "RB")
	var wrs := _depth(off, "WR")
	var tes := _depth(off, "TE")
	var qb: Dictionary = qbs[0] if not qbs.is_empty() else {}
	var qovr := float(qb.get("ovr", 70))
	var diff := float(opp_pts - pts)
	# Passing.
	var att := clampi(int(round(rng.randfn(34.0, 5.5) + diff * 0.3)), 18, 58)
	var pct := clampf(0.63 + (qovr - 80.0) * 0.005 + rng.randfn(0.0, 0.05), 0.42, 0.82)
	var cmp := int(round(att * pct))
	var py := maxi(0, int(round(cmp * rng.randfn(9.7 + (qovr - 80.0) * 0.05, 1.4) + pts * 0.6)))
	var sacks := _poisson(2.3, rng)
	var ints := _poisson(clampf(0.85 - (qovr - 80.0) * 0.03, 0.3, 1.6), rng)
	var ptd := 0
	var pass_share := clampf(0.6 + (qovr - 80.0) * 0.01, 0.42, 0.75)
	for i in tds:
		if rng.randf() < pass_share:
			ptd += 1
	var rtd := tds - ptd
	_put(box, qb, "cmp", cmp)
	_put(box, qb, "att", att)
	_put(box, qb, "py", py)
	_put(box, qb, "ptd", ptd)
	_put(box, qb, "pi", ints)
	_put(box, qb, "sck", sacks)
	# Receiving: share of the catches by role, scaled by rating.
	var targets := []
	var roles := [[wrs, 0, 0.23], [wrs, 1, 0.19], [wrs, 2, 0.13], [wrs, 3, 0.05], [tes, 0, 0.16], [tes, 1, 0.05], [rbs, 0, 0.11], [rbs, 1, 0.05]]
	for r in roles:
		var list: Array = r[0]
		if r[1] < list.size():
			var d: Dictionary = list[r[1]]
			targets.append([d, float(r[2]) * pow(float(d.ovr) / 80.0, 1.5)])
	if not targets.is_empty():
		var catches := {}
		for i in cmp:
			var d := _pick_weighted(targets, rng)
			var key := hash(d.n + "|" + str(d.no))
			catches[key] = [d, catches.get(key, [d, 0])[1] + 1]
		# Yards: per-catch average by position, then scaled to the passing total.
		var raw := {}
		var raw_total := 0.0
		for key in catches:
			var d: Dictionary = catches[key][0]
			var ypc := 13.0 if d.p == "WR" else (10.5 if d.p == "TE" else 7.5)
			var y: float = catches[key][1] * maxf(2.0, rng.randfn(ypc, 3.0))
			raw[key] = y
			raw_total += y
		for key in catches:
			var d: Dictionary = catches[key][0]
			_put(box, d, "rec", catches[key][1])
			_put(box, d, "rcy", int(round(raw[key] / maxf(1.0, raw_total) * py)))
		var td_targets := targets.map(func(e): return [e[0], float(e[1]) * pow(float(e[0].ovr) / 80.0, 2.0) * (1.3 if e[0].p == "TE" else 1.0)])
		for i in ptd:
			_put(box, _pick_weighted(td_targets, rng), "rctd", 1)
	# Rushing.
	var ra := clampi(int(round(rng.randfn(25.0, 4.5) - diff * 0.25)), 12, 45)
	var ry := int(round(ra * rng.randfn(4.3, 0.9)))
	var runners := []
	if rbs.size() > 0: runners.append([rbs[0], 0.64])
	if rbs.size() > 1: runners.append([rbs[1], 0.2])
	if not qb.is_empty(): runners.append([qb, 0.08 + maxf(0.0, float(qb.a.get("SPD", 70)) - 80.0) * 0.012])
	if wrs.size() > 0: runners.append([wrs[0], 0.03])
	if not runners.is_empty():
		var carries := {}
		for i in ra:
			var d := _pick_weighted(runners, rng)
			var key := hash(d.n + "|" + str(d.no))
			carries[key] = [d, carries.get(key, [d, 0])[1] + 1]
		var left := ry
		var keys := carries.keys()
		for i in keys.size():
			var d: Dictionary = carries[keys[i]][0]
			var n: int = carries[keys[i]][1]
			var y := left if i == keys.size() - 1 else int(round(float(ry) * n / ra * rng.randf_range(0.8, 1.2)))
			left -= y
			_put(box, d, "ra", n)
			_put(box, d, "ry", y)
		var td_runners := runners.map(func(e): return [e[0], float(e[1]) * (2.2 if e[0] == qb else 1.0)])
		for i in rtd:
			_put(box, _pick_weighted(td_runners, rng), "rtd", 1)
	# Kicking.
	var ks := _depth(off, "K")
	if not ks.is_empty():
		_put(box, ks[0], "fgm", fgs)
		_put(box, ks[0], "fga", fgs + _poisson(0.35, rng))
		var miss := 1 if tds > 0 and rng.randf() < 0.05 else 0
		_put(box, ks[0], "xpm", tds - miss)
		_put(box, ks[0], "xpa", tds)
	# Defense.
	var des := _depth(def, "DE")
	var dts := _depth(def, "DT")
	var lbs := _depth(def, "LB")
	var cbs := _depth(def, "CB")
	var fss := _depth(def, "FS")
	var sss := _depth(def, "SS")
	var tacklers := []
	for r in [[lbs, 0, 0.17], [lbs, 1, 0.13], [lbs, 2, 0.07], [sss, 0, 0.1], [fss, 0, 0.09], [cbs, 0, 0.08], [cbs, 1, 0.07],
			[cbs, 2, 0.03], [des, 0, 0.05], [des, 1, 0.05], [dts, 0, 0.04], [dts, 1, 0.04], [des, 2, 0.02], [dts, 2, 0.02]]:
		var list: Array = r[0]
		if r[1] < list.size():
			tacklers.append([list[r[1]], r[2]])
	if not tacklers.is_empty():
		for i in int(round((cmp + ra) * rng.randf_range(0.95, 1.15))):
			_put(box, _pick_weighted(tacklers, rng), "tk", 1)
	var rushers := []
	for r in [[des, 0, 0.24], [des, 1, 0.21], [dts, 0, 0.13], [dts, 1, 0.1], [lbs, 0, 0.08], [lbs, 1, 0.08], [des, 2, 0.08], [dts, 2, 0.04], [sss, 0, 0.04]]:
		var list: Array = r[0]
		if r[1] < list.size():
			var d: Dictionary = list[r[1]]
			rushers.append([d, float(r[2]) * pow(maxf(20.0, float(d.ovr) - 40.0) / 40.0, 1.5)])
	if not rushers.is_empty():
		for i in sacks:
			var d := _pick_weighted(rushers, rng)
			if rng.randf() < 0.15 and rushers.size() > 1:
				_put(box, d, "sk", 0.5)
				_put(box, _pick_weighted(rushers, rng), "sk", 0.5)
			else:
				_put(box, d, "sk", 1)
	var hawks := []
	for r in [[cbs, 0, 0.3], [cbs, 1, 0.24], [fss, 0, 0.2], [sss, 0, 0.12], [lbs, 0, 0.08], [cbs, 2, 0.06]]:
		var list: Array = r[0]
		if r[1] < list.size():
			hawks.append([list[r[1]], r[2]])
	if not hawks.is_empty():
		for i in ints:
			_put(box, _pick_weighted(hawks, rng), "di", 1)


## Games played: the ~46 players who dress for a game.
static func mark_played(box: Dictionary, players: Array) -> void:
	var l := players.duplicate()
	l.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	for d in l.slice(0, 46):
		_put(box, d, "gp", 1)


# ================================================================ awards

static func off_score(s: Dictionary) -> float:
	return g(s, "py") / 25.0 + g(s, "ptd") * 4.0 - g(s, "pi") * 2.5 + g(s, "ry") / 10.0 + g(s, "rtd") * 6.0 \
			+ g(s, "rcy") / 10.0 + g(s, "rctd") * 6.0


static func def_score(s: Dictionary) -> float:
	return g(s, "tk") * 0.6 + g(s, "sk") * 5.0 + g(s, "di") * 6.0


## A short stat line for a player's season.
static func line(d: Dictionary, s: Dictionary) -> String:
	match d.p:
		"QB":
			return "%s yds, %d TD, %d INT" % [_comma(g(s, "py")), int(g(s, "ptd")), int(g(s, "pi"))]
		"RB", "FB":
			return "%s rush yds, %d TD" % [_comma(g(s, "ry")), int(g(s, "rtd") + g(s, "rctd"))]
		"WR", "TE":
			return "%d rec, %s yds, %d TD" % [int(g(s, "rec")), _comma(g(s, "rcy")), int(g(s, "rctd"))]
		"K":
			return "%d/%d FG" % [int(g(s, "fgm")), int(g(s, "fga"))]
		"OL", "P":
			return "%d OVR" % int(d.ovr)
	var sk := g(s, "sk")
	return "%d tkl, %s sacks, %d INT" % [int(g(s, "tk")), str(sk) if fmod(sk, 1.0) != 0.0 else str(int(sk)), int(g(s, "di"))]


static func _comma(v: float) -> String:
	var n := int(v)
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Hall of Fame points for one season: being great (rating), production and honors.
static func season_hof_points(d: Dictionary, s: Dictionary, awards: Array) -> float:
	var v := maxf(0.0, float(d.ovr) - 78.0) * 1.2
	match d.p:
		"QB": v += g(s, "py") / 1000.0 * 1.5 + g(s, "ptd") * 0.3
		"RB", "FB": v += g(s, "ry") / 1000.0 * 4.0 + g(s, "rtd") * 0.5
		"WR", "TE": v += g(s, "rcy") / 1000.0 * 4.0 + g(s, "rctd") * 0.5
		"DE", "DT", "LB", "CB", "FS", "SS": v += g(s, "sk") * 0.8 + g(s, "di") * 1.5
		"K", "P": v *= 0.4
	for a in awards:
		v += float(AWARD_POINTS.get(a, 0.0))
	return v


## A starting estimate of what a veteran already did before the franchise began.
static func legacy_points(d: Dictionary) -> float:
	var age := int(d.age)
	var peak := float(d.ovr) + maxf(0.0, age - 31.0) * 1.5
	var k := 0.35 if d.p in ["K", "P"] else (0.8 if d.p == "OL" else 1.0)
	return float(d.yp) * maxf(0.0, peak - 80.0) * 1.1 * k


static func hof_label(score: float) -> String:
	if score >= HOF_SCORE * 1.7:
		return "First-ballot lock"
	if score >= HOF_SCORE * 1.15:
		return "Likely"
	if score >= HOF_SCORE * 0.85:
		return "Borderline"
	return "Long shot"
