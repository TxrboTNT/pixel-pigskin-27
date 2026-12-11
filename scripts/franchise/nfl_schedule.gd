class_name NflSchedule
extends RefCounted
## NFL regular-season schedules: 18 weeks, 17 games and one bye per team.
##
## The 2026 season uses the real NFL schedule (data/nfl_schedules.txt, from nflverse). Later
## seasons follow the NFL's scheduling formula, worked out from the 2021-2026 schedules:
##   6  division games (home and away vs each rival)
##   4  vs a division in the same conference (3-year rotation)
##   4  vs a division in the other conference (4-year rotation)
##   2  vs the same-place finishers of the other two same-conference divisions
##   1  "17th game" vs the same-place finisher of the other-conference division it will play
##      in full two years later (the AC hosts it in odd years, the NC in even years)
## Home and away flip every time two divisions meet again. Weeks: byes in weeks 5-14 (2-6
## teams a week), and week 18 is all division games.
##
## Team numbers are 1..32 in division order (teams.gd); division d = (team - 1) / 4:
## 0 AC North, 1 AC East, 2 AC South, 3 AC West, 4 NC East, 5 NC North, 6 NC South, 7 NC West.

const WEEKS := 18
const DATA := "res://data/nfl_schedules.txt"
const COMPASS := {"AC": {"E": 1, "N": 0, "S": 2, "W": 3}, "NC": {"E": 4, "N": 5, "S": 6, "W": 7}}
## Same-conference rotation, indexed by (year - 2021) % 3.
const INTRA := [[["E", "S"], ["N", "W"]], [["E", "N"], ["S", "W"]], [["E", "W"], ["N", "S"]]]
## AC division -> NC division, indexed by (year - 2021) % 4.
const INTER := [{"E": "S", "N": "N", "S": "W", "W": "E"}, {"E": "N", "N": "S", "S": "E", "W": "W"},
		{"E": "E", "N": "W", "S": "S", "W": "N"}, {"E": "W", "N": "E", "S": "N", "W": "S"}]
const BYE_FIRST := 5
const BYE_LAST := 14
const MAX_BYES := 6

static var _real := {}      # year -> [[week, away, home]]


static func _load() -> void:
	if not _real.is_empty():
		return
	for line in FileAccess.get_file_as_string(DATA).split("\n"):
		var l := line.strip_edges()
		if l == "" or l.begins_with("#"):
			continue
		var p := l.split(" ")
		var y := int(p[0])
		if not _real.has(y):
			_real[y] = []
		var e := [int(p[1]), int(p[2]), int(p[3])]
		if p.size() >= 7:
			e.append_array([p[4], p[5], p[6]])     # day, kickoff, network (2026)
		_real[y].append(e)


static func has_real(year: int) -> bool:
	_load()
	return _real.has(year)


## The real schedule's weeks: WEEKS arrays of [away, home] (+ day, kickoff, network if known).
static func real_weeks(year: int) -> Array:
	_load()
	var weeks := []
	for w in WEEKS:
		weeks.append([])
	for g in _real.get(year, []):
		weeks[int(g[0]) - 1].append([int(g[1]), int(g[2])] + g.slice(3))
	return weeks


## Matchups of the real seasons ({"2023": [[away, home], ...], ...}) to seed the rotation.
static func real_history() -> Dictionary:
	_load()
	var out := {}
	for y in _real:
		out[str(y)] = _real[y].map(func(g): return [int(g[1]), int(g[2])])
	return out


static func _teams(div: int) -> Array:
	return range(div * 4 + 1, div * 4 + 5)


static func _at_place(div: int, k: int, place: Dictionary) -> int:
	for t in _teams(div):
		if int(place.get(t, 0)) == k:
			return t
	return _teams(div)[k]


# ================================================================ the formula

## All 272 games of a season as [away, home]. `place`: team -> 0..3 (finish in its division
## last season); `hist`: earlier seasons' matchups ({"year": [[away, home]]}).
static func formula_games(year: int, place: Dictionary, hist: Dictionary) -> Array:
	var games := []
	for div in 8:
		var ts := _teams(div)
		for i in ts:
			for j in ts:
				if i != j:
					games.append([j, i])
	var c3 := posmod(year - 2021, 3)
	var old3: Array = hist.get(str(year - 3), [])
	for conf in ["AC", "NC"]:
		for pr in INTRA[c3]:
			_rotation(games, COMPASS[conf][pr[0]], COMPASS[conf][pr[1]], old3, year)
	var c4 := posmod(year - 2021, 4)
	var old4: Array = hist.get(str(year - 4), [])
	for a in INTER[c4]:
		_rotation(games, COMPASS.AC[a], COMPASS.NC[INTER[c4][a]], old4, year)
	# Same-place games vs the two other divisions in the conference.
	for conf in ["AC", "NC"]:
		var p0: Array = INTRA[c3][0]
		var p1: Array = INTRA[c3][1]
		for i in 2:
			for j in 2:
				var da: int = COMPASS[conf][p0[i]]
				var db: int = COMPASS[conf][p1[j]]
				var host := _place_host(da, db, old3, (i == j) != (year % 2 == 1))
				var guest := db if host == da else da
				for k in 4:
					games.append([_at_place(guest, k, place), _at_place(host, k, place)])
	# The 17th game.
	var c17 := posmod(year + 2 - 2021, 4)
	for a in INTER[c17]:
		var da: int = COMPASS.AC[a]
		var dn: int = COMPASS.NC[INTER[c17][a]]
		for k in 4:
			var ta := _at_place(da, k, place)
			var tn := _at_place(dn, k, place)
			games.append([tn, ta] if year % 2 == 1 else [ta, tn])
	return games


## Every team of division x plays every team of division y, home/away flipped from last time.
static func _rotation(games: Array, x: int, y: int, old: Array, year: int) -> void:
	var seen := {}
	for g in old:
		seen["%d-%d" % [int(g[0]), int(g[1])]] = true
	var tx := _teams(x)
	var ty := _teams(y)
	for i in 4:
		for j in 4:
			var t: int = tx[i]
			var u: int = ty[j]
			if seen.has("%d-%d" % [t, u]):
				games.append([u, t])          # t was away then, so t hosts now
			elif seen.has("%d-%d" % [u, t]):
				games.append([t, u])
			elif (i + j + year) % 2 == 0:
				games.append([u, t])
			else:
				games.append([t, u])


## Which division hosts the same-place games between da and db (flipped from 3 years ago).
static func _place_host(da: int, db: int, old: Array, fallback_a: bool) -> int:
	for g in old:
		var a := (int(g[0]) - 1) / 4
		var h := (int(g[1]) - 1) / 4
		if a == da and h == db:
			return da
		if a == db and h == da:
			return db
	return da if fallback_a else db


# ================================================================ weeks

## Spreads the games over 18 weeks: WEEKS arrays of [away, home].
static func assign_weeks(games: Array, rng: RandomNumberGenerator) -> Array:
	for attempt in 30:
		var weeks := _try_assign(games, rng, attempt == 29)
		if not weeks.is_empty():
			return weeks
	return []


static func _try_assign(all_games: Array, rng: RandomNumberGenerator, accept_any: bool) -> Array:
	# Week 18: two division games in every division.
	var rest := all_games.duplicate()
	var last := []
	for div in 8:
		var t := _teams(div)
		var opts := [[[t[0], t[1]], [t[2], t[3]]], [[t[0], t[2]], [t[1], t[3]]], [[t[0], t[3]], [t[1], t[2]]]]
		for pr in opts[rng.randi_range(0, 2)]:
			var cands := []
			for g in rest:
				if (g[0] == pr[0] and g[1] == pr[1]) or (g[0] == pr[1] and g[1] == pr[0]):
					cands.append(g)
			var pick = cands[rng.randi_range(0, cands.size() - 1)]
			rest.erase(pick)
			last.append(pick)
	# The other 256 games: an edge coloring with 17 colors (each team misses one = its bye).
	var k := WEEKS - 1
	var col := _color(rest, k, rng)
	if col.is_empty():
		return []
	var at: PackedInt32Array = col.at
	var colors: PackedInt32Array = col.col
	var full := []
	var byes := []
	var cnt := _miss_counts(at, k)
	var order := range(k)
	order.sort_custom(func(a, b): return cnt[a] < cnt[b])
	full = order.slice(0, k - (BYE_LAST - BYE_FIRST + 1))
	byes = order.slice(full.size())
	for it in 20000:
		cnt = _miss_counts(at, k)
		var bad := []
		var empty_bye := -1
		for c in byes:
			if cnt[c] == 0:
				empty_bye = c
		for t in range(1, 33):
			var m := _missing(at, t, k)
			if m in full or cnt[m] > MAX_BYES or (empty_bye >= 0 and cnt[m] >= 4):
				bad.append(t)
		if bad.is_empty():
			break
		var v: int = bad[rng.randi_range(0, bad.size() - 1)]
		var a := _missing(at, v, k)
		var targets := byes.filter(func(c): return c != a and cnt[c] < MAX_BYES)
		if empty_bye >= 0 and empty_bye != a:
			targets = [empty_bye]
		if targets.is_empty():
			continue
		var b: int = targets[rng.randi_range(0, targets.size() - 1)]
		var path := _chain(rest, colors, at, k, v, b, a)
		var w := v
		for e in path:
			w = int(rest[e][1]) if int(rest[e][0]) == w else int(rest[e][0])
		if _missing(at, w, k) == a or rng.randf() < 0.3:
			_swap(rest, colors, at, k, path, b, a)
	cnt = _miss_counts(at, k)
	var ok := true
	for c in full:
		if cnt[c] > 0:
			ok = false
	for c in byes:
		if cnt[c] > MAX_BYES or cnt[c] == 0:
			ok = false
	if not ok and not accept_any:
		return []
	# Which color is which week: avoid the same matchup in back-to-back weeks.
	var best := []
	var best_cost := INF
	var full_weeks := [1, 2, 3, 4, 15, 16, 17]
	for trial in 300:
		var f2 := full.duplicate()
		var b2 := byes.duplicate()
		_shuffle(f2, rng)
		_shuffle(b2, rng)
		var weeks := []
		for w in WEEKS:
			weeks.append([])
		for i in f2.size():
			weeks[full_weeks[i] - 1] = _games_of(rest, colors, f2[i])
		for i in b2.size():
			weeks[BYE_FIRST - 1 + i] = _games_of(rest, colors, b2[i])
		weeks[WEEKS - 1] = last
		var cost := _rematch_cost(weeks)
		if cost < best_cost:
			best_cost = cost
			best = weeks
			if cost == 0:
				break
	return best


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


static func _games_of(games: Array, colors: PackedInt32Array, c: int) -> Array:
	var out := []
	for e in games.size():
		if colors[e] == c:
			out.append(games[e])
	return out


static func _rematch_cost(weeks: Array) -> int:
	var cost := 0
	for w in range(1, weeks.size()):
		var prev := {}
		for g in weeks[w - 1]:
			prev[int(g[0])] = int(g[1])
			prev[int(g[1])] = int(g[0])
		for g in weeks[w]:
			if prev.get(int(g[0]), -1) == int(g[1]):
				cost += 1
	return cost


## Proper edge coloring with k colors (greedy + Kempe-chain swaps). {col, at} or {}.
static func _color(games: Array, k: int, rng: RandomNumberGenerator) -> Dictionary:
	for attempt in 50:
		var at := PackedInt32Array()
		at.resize(33 * k)
		at.fill(-1)
		var colors := PackedInt32Array()
		colors.resize(games.size())
		colors.fill(-1)
		var order := range(games.size())
		_shuffle(order, rng)
		var ok := true
		for e in order:
			var u := int(games[e][0])
			var v := int(games[e][1])
			var fu := []
			var fv := []
			var both := []
			for c in k:
				var a_free := at[u * k + c] < 0
				var b_free := at[v * k + c] < 0
				if a_free: fu.append(c)
				if b_free: fv.append(c)
				if a_free and b_free: both.append(c)
			if not both.is_empty():
				var c: int = both[rng.randi_range(0, both.size() - 1)]
				colors[e] = c
				at[u * k + c] = e
				at[v * k + c] = e
				continue
			_shuffle(fu, rng)
			_shuffle(fv, rng)
			var done := false
			for a in fu:
				for b in fv:
					var path := _chain(games, colors, at, k, v, a, b)
					var hits_u := false
					for pe in path:
						if int(games[pe][0]) == u or int(games[pe][1]) == u:
							hits_u = true
							break
					if hits_u:
						continue
					_swap(games, colors, at, k, path, a, b)
					colors[e] = a
					at[u * k + a] = e
					at[v * k + a] = e
					done = true
					break
				if done:
					break
			if not done:
				ok = false
				break
		if ok:
			return {col = colors, at = at}
	return {}


## The alternating first/second path starting at v with its `first`-colored game.
static func _chain(games: Array, colors: PackedInt32Array, at: PackedInt32Array, k: int, v: int, first: int, second: int) -> Array:
	var path := []
	var x := v
	var c := first
	var guard := 0
	while at[x * k + c] >= 0 and guard < 300:
		var e := at[x * k + c]
		path.append(e)
		x = int(games[e][1]) if int(games[e][0]) == x else int(games[e][0])
		c = second if c == first else first
		guard += 1
	return path


static func _swap(games: Array, colors: PackedInt32Array, at: PackedInt32Array, k: int, path: Array, a: int, b: int) -> void:
	for e in path:
		at[int(games[e][0]) * k + colors[e]] = -1
		at[int(games[e][1]) * k + colors[e]] = -1
	for e in path:
		colors[e] = b if colors[e] == a else a
	for e in path:
		at[int(games[e][0]) * k + colors[e]] = e
		at[int(games[e][1]) * k + colors[e]] = e


static func _missing(at: PackedInt32Array, t: int, k: int) -> int:
	for c in k:
		if at[t * k + c] < 0:
			return c
	return -1


static func _miss_counts(at: PackedInt32Array, k: int) -> Array:
	var cnt := []
	cnt.resize(k)
	cnt.fill(0)
	for t in range(1, 33):
		var m := _missing(at, t, k)
		if m >= 0:
			cnt[m] += 1
	return cnt
