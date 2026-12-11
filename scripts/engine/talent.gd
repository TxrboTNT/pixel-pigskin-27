class_name Talent
extends RefCounted
## Turns player ratings into play odds. Every snap, the players actually on the field
## (from the offense's personnel and the defense's package, read off each depth chart)
## are compared unit against unit: offensive line vs front, ball carrier vs tacklers,
## quarterback and receivers vs coverage, pass protection vs pass rush.
##
## Each comparison is measured against the league average (all 32 default depth charts),
## so two average units cancel out and the tuned play tables stay balanced. The result
## is an offense-positive "talent edge" in the same units as Matchup.edge (each point
## moves ~6% of run outcomes / 5% of pass outcomes), plus sack and interception shifts
## in percentage points.

const MAX_EDGE := 3.0
## Rating points per point of edge (bigger = ratings matter less). Tuned with
## tests/talent_test.gd so the best team beats the worst ~80% of the time.
const LINE_SCALE := 12.0
## Overall strength of all talent effects (1 = full).
const WEIGHT := 0.55
const BACK_SCALE := 16.0
const QB_SCALE := 13.0
const RECV_SCALE := 16.0
const PROTECT_SCALE := 7.0
const INT_SCALE := 14.0
const YAC_SCALE := 14.0

var g  # Game

## League averages of every unit metric (computed once).
static var _base := {}


func _init(game) -> void:
	g = game


# ---------------------------------------------------------------- who is on the field

static func _first(list: Array, n: int) -> Array:
	return list.slice(0, mini(n, list.size()))


static func offense_unit(ro: Roster, pers: Personnel) -> Dictionary:
	if pers == null:
		pers = Personnel.of("P11")
	var backs := _first(ro.rbs, 1)
	if pers.backs >= 2:
		backs.append(ro.fb if ro.fb != null else ro.rb(2))
	var tes := _first(ro.tes, pers.tight_ends)
	var wrs := _first(ro.wrs, pers.receivers() + (pers.tight_ends - tes.size()))
	return {qb = ro.qb(1), backs = backs, tes = tes, wrs = wrs, ol = _first(ro.ols, 5)}


static func defense_unit(ro: Roster, pkg: DefPackage) -> Dictionary:
	if pkg == null or pkg.dl + pkg.lb + pkg.db == 0:
		pkg = DefPackage.of("NICKEL")
	var dl := _first(ro.des, 2)
	dl.append_array(_first(ro.dts, maxi(0, pkg.dl - dl.size())))
	if dl.size() < pkg.dl:
		dl.append_array(ro.des.slice(2, 2 + pkg.dl - dl.size()))
	var safeties := _first(ro.fs_list, 1) + _first(ro.ss_list, 1)
	var cbs := _first(ro.cbs, maxi(0, pkg.db - safeties.size()))
	return {dl = dl, lb = _first(ro.lbs, pkg.lb), cb = cbs, s = safeties}


static func _avg(list: Array, f: Callable) -> float:
	if list.is_empty():
		return 50.0
	var t := 0.0
	for pl in list:
		t += f.call(pl)
	return t / list.size()


## All unit metrics for an offense vs a defense (rating points, 0-99 scale).
static func metrics(o: Dictionary, d: Dictionary) -> Dictionary:
	var qb: Player = o.qb
	var receivers: Array = o.wrs + o.tes
	var blockers_run: float = _avg(o.ol, func(p: Player) -> float: return p.run_block()) * 5.0
	var weight := 5.0
	for te in o.tes:
		blockers_run += te.run_block() * 0.6
		weight += 0.6
	for i in range(1, o.backs.size()):
		blockers_run += o.backs[i].lead_block() * 0.6
		weight += 0.6
	var second_level: Array = d.lb + d.s
	var cover: Array = d.cb + d.s
	var cover_lb := _avg(d.lb, func(p: Player) -> float: return p.coverage())
	var m := {
		ol_run = blockers_run / weight,
		ol_pass = _avg(o.ol, func(p: Player) -> float: return p.pass_block()),
		front = _avg(d.dl, func(p: Player) -> float: return p.run_stop()) * 0.6
				+ _avg(d.lb, func(p: Player) -> float: return p.run_stop()) * 0.4,
		rush = _avg(d.dl, func(p: Player) -> float: return p.pass_rush()),
		tackle = _avg(second_level, func(p: Player) -> float: return p.tackling()),
		range = _avg(second_level, func(p: Player) -> float: return p.range_rating()),
		cov = (_avg(cover, func(p: Player) -> float: return p.coverage()) * cover.size() + cover_lb * 0.5 * d.lb.size())
				/ maxf(1.0, cover.size() + 0.5 * d.lb.size()),
		hawk = _avg(cover, func(p: Player) -> float: return p.ball_skills()),
		qb_dec = qb.qb_decision() if qb != null else 50.0,
		qb_bsk = float(qb.r("BSK")) if qb != null else 50.0,
		qb_pac = float(qb.r("PAC")) if qb != null else 50.0,
		yac = _avg(receivers + _first(o.backs, 1), func(p: Player) -> float: return p.yac()),
		rb_in = o.backs[0].rush_inside() if not o.backs.is_empty() else 50.0,
		rb_out = o.backs[0].rush_outside() if not o.backs.is_empty() else 50.0,
	}
	for depth in 3:
		m["qb_acc%d" % depth] = qb.qb_accuracy(depth) if qb != null else 50.0
		# Wide receivers count fully, tight ends a bit less (they run fewer routes).
		var t := 0.0
		var w := 0.0
		for p in o.wrs:
			t += p.route(depth)
			w += 1.0
		for p in o.tes:
			t += p.route(depth) * 0.7
			w += 0.7
		m["recv%d" % depth] = t / w if w > 0 else 50.0
	return m


## League averages: every team's default starters, 11 personnel vs nickel.
static func baseline() -> Dictionary:
	if not _base.is_empty():
		return _base
	var sums := {}
	for i in range(1, Teams.COUNT + 1):
		var ro := Roster.load_team(Teams.get_team(i).name, false)
		var m := metrics(offense_unit(ro, Personnel.of("P11")), defense_unit(ro, DefPackage.of("NICKEL")))
		for key in m:
			sums[key] = sums.get(key, 0.0) + m[key]
	for key in sums:
		_base[key] = sums[key] / Teams.COUNT
	return _base


# ---------------------------------------------------------------- this snap

func _snap_metrics() -> Dictionary:
	var pers: Personnel = null
	if g.current_off_play != null:
		pers = g.current_off_play.formation.personnel
	var pkg: DefPackage = null
	if g.current_def_play != null:
		pkg = g.current_def_play.formation.pkg
	return metrics(offense_unit(g.offense_roster(), pers), defense_unit(g.defense_roster(), pkg))


## Relative to league average: (offense value - avg) - (defense value - avg).
static func _vs(m: Dictionary, off_key: String, def_key: String) -> float:
	var b := baseline()
	return (m[off_key] - b[off_key]) - (m[def_key] - b[def_key])


static func _rel(m: Dictionary, key: String) -> float:
	return m[key] - baseline()[key]


## Offense-positive edge for a run, given who is carrying it.
func run_edge(t: Matchup.Type, carrier: Player) -> float:
	var m := _snap_metrics()
	var line := _vs(m, "ol_run", "front")
	var b := baseline()
	var back := 0.0
	if t == Matchup.Type.OUTSIDE_RUN:
		back = (carrier.rush_outside() - b.rb_out) - _rel(m, "range")
	elif t == Matchup.Type.INSIDE_RUN:
		back = (carrier.rush_inside() - b.rb_in) - _rel(m, "tackle")
	else:
		# QB sneak: all about the push up front.
		line *= 1.3
	return clampf((line / LINE_SCALE + back / BACK_SCALE) * WEIGHT, -MAX_EDGE, MAX_EDGE)


## Offense-positive: how much better the offense's run game matches up than its passing
## game against this defense (edge points; base personnel). The CPU coach uses it.
func run_pass_lean() -> float:
	var m := metrics(offense_unit(g.offense_roster(), Personnel.of("P11")), defense_unit(g.defense_roster(), DefPackage.of("NICKEL")))
	var b := baseline()
	var run: float = _vs(m, "ol_run", "front") / LINE_SCALE + ((m.rb_in - b.rb_in) - _rel(m, "tackle")) / BACK_SCALE
	var pass_game: float = _rel(m, "qb_acc1") / QB_SCALE + _vs(m, "recv1", "cov") / RECV_SCALE \
			+ 0.3 * _vs(m, "ol_pass", "rush") / PROTECT_SCALE
	return (run - pass_game) * WEIGHT


## How deep a pass concept throws (0 short, 1 intermediate, 2 deep).
static func pass_depth(t: Matchup.Type) -> int:
	match t:
		Matchup.Type.INTERMEDIATE: return 1
		Matchup.Type.DEEP, Matchup.Type.HAIL_MARY, Matchup.Type.PLAY_ACTION: return 2
	return 0


## {edge (offense-positive), sack (extra sack %), ints (extra interception %)}.
func pass_effect(t: Matchup.Type) -> Dictionary:
	var m := _snap_metrics()
	var depth := pass_depth(t)
	var qb := _rel(m, "qb_acc%d" % depth)
	if t == Matchup.Type.PLAY_ACTION:
		qb = qb * 0.7 + _rel(m, "qb_pac") * 0.3
	var recv := _vs(m, "recv%d" % depth, "cov")
	if t == Matchup.Type.SCREEN:
		recv = _rel(m, "yac") - _rel(m, "range")
	var exposure := 1.0
	match t:
		Matchup.Type.SCREEN: exposure = 0.25
		Matchup.Type.QUICK: exposure = 0.6
		Matchup.Type.DEEP, Matchup.Type.PLAY_ACTION, Matchup.Type.HAIL_MARY: exposure = 1.35
	var protection := _vs(m, "ol_pass", "rush") + _rel(m, "qb_bsk") * 0.25
	return {
		edge = clampf((qb / QB_SCALE + recv / RECV_SCALE) * WEIGHT, -MAX_EDGE, MAX_EDGE),
		sack = clampf(-protection / PROTECT_SCALE * exposure * WEIGHT, -3.0, 5.0),
		ints = clampf((_rel(m, "hawk") - _rel(m, "qb_dec")) / INT_SCALE * WEIGHT, -1.5, 2.5),
	}


## Offense-positive edge for the run after the catch.
func yac_edge(receiver: Player) -> float:
	var m := _snap_metrics()
	return clampf(((receiver.yac() - baseline().yac) - _rel(m, "tackle")) / YAC_SCALE * WEIGHT, -2.5, 2.5)


## Chance (percent) that this receiver drops a catchable ball.
static func drop_chance(receiver: Player) -> float:
	return clampf(4.0 + (80.0 - receiver.hands()) * 0.2, 1.0, 10.0)


## Chance (percent) the ball carrier loses a fumble on this touch.
func fumble_chance(carrier: Player) -> float:
	if g.fumble_changer > 0:
		return float(g.fumble_changer)
	if carrier == null:
		return 0.5
	var hit := _avg(_snap_metrics_def_hitters(), func(p: Player) -> float: return p.r("HPW"))
	return clampf((100 - carrier.r("CAR")) * 0.05 + (hit - 70.0) / 50.0, 0.15, 3.0)


func _snap_metrics_def_hitters() -> Array:
	var pkg: DefPackage = g.current_def_play.formation.pkg if g.current_def_play != null else null
	var d := defense_unit(g.defense_roster(), pkg)
	return d.lb + d.s


## Short play-by-play explanation when talent swung the play ("" if it didn't much).
static func describe(e: float, off_label: String, def_label: String) -> String:
	if absf(e) < 0.75:
		return ""
	var size := "Big talent edge" if absf(e) >= 2.0 else "Talent edge"
	return "%s %s (%s)" % [size, "OFFENSE" if e > 0 else "DEFENSE", off_label if e > 0 else def_label]
