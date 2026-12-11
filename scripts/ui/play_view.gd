class_name PlayView
extends RefCounted
## Live "tracking data" view of the field, drawn over it: every player is a dot with his
## jersey number (offense filled in team colors, defense dark with a colored ring), the
## ball is a brown dot, and the ball carrier leaves a trail with his speed shown.
##
## One PlayView per snap, in phases:
##   LINEUP   both calls are in: players break the huddle (or sprint, no-huddle) to their
##            spots; substitutes run on from their sideline, players coming off run off.
##   PRESNAP  set: motion and the defense's adjustments (scrimmage plays).
##   PLAY     the snap: playback of the play simulation (PlaySim), tick by tick.
##   AFTER    players walk back to their huddles, or celebrate a touchdown / sack / pick.
## The next PlayView starts from wherever this one left everybody.
##
## Nothing here decides anything: during the play every dot is exactly where the
## simulation had that player.
##
## Play coordinates are yards: x across the field (negative = the offense's left), y
## downfield from the line of scrimmage. "World" coordinates (for handing players from one
## view to the next) are screen-based: x = yards from the left goal line, y = across.

enum Phase { LINEUP, PRESNAP, PLAY, AFTER }

const OL_X := [-4.0, -2.0, 0.0, 2.0, 4.0]
const FIELD_W := 53.3
const SIDELINE := 28.5
const DOT_R := 8.6
const MPH := 2.04545   # yards/second -> miles per hour
const WALK := 3.8
const JOG := 6.2
const SPRINT := 8.5


class Actor:
	var off: bool
	var team: Team
	var player: Player
	var role: String       # scrimmage: QB RB F X Y Z H A OL | DL LB CB NB S; kicks: K P H OL W G PP CV KR BL RU J
	var home := Vector2.ZERO
	var keys: Array = []   # [[t, Vector2]] after the snap
	var pos := Vector2.ZERO
	var goal := Vector2.ZERO
	var pace := 4.0
	var bounce := 0.0      # seconds of celebrating left
	var rusher := false
	var man_target: Actor
	var deep := false
	# Action mode drawing: where he's facing on screen, how fast, and his running stride.
	var shift := Vector2.ZERO       # action mode: where the user moved him before the snap
	var last := Vector2.INF
	var face := Vector2.ZERO
	var speed := 0.0
	var stride := 0.0
	var gait := 0.0                 # run-cycle frames (action mode)
	var vsec := -1                  # the sprite direction he was last drawn facing

	func pos_at(t: float, fallback: Vector2) -> Vector2:
		if keys.is_empty():
			return fallback
		if t <= keys[0][0]:
			return keys[0][1]
		for i in range(1, keys.size()):
			if t <= keys[i][0]:
				var a: Array = keys[i - 1]
				var b: Array = keys[i]
				var span: float = b[0] - a[0]
				var f: float = 0.0 if span <= 0.0 else (t - a[0]) / span
				return (a[1] as Vector2).lerp(b[1], f)
		return keys[-1][1]

	func last_t() -> float:
		return keys[-1][0] if not keys.is_empty() else 0.0

	func add(t: float, p: Vector2) -> void:
		if not keys.is_empty() and t < keys[-1][0]:
			t = keys[-1][0]
		keys.append([t, p])


var g  # Game
var kind := "SCRIMMAGE"   # SCRIMMAGE KICKOFF PUNT FG XP KNEEL SPIKE
var phase := Phase.LINEUP
var ps: Presnap
var actors: Array = []
var leavers: Array = []   # players jogging off to their sideline
var off_team: Team
var def_team: Team
var dir := 1.0            # +1: the offense / kicking team goes toward the right of the screen
var start_yl := 0
var quarter := 0
var no_huddle := false
## Kickoff: an onside kick lines up the traditional way.
var onside_kick := false
var lineup_t := 0.0
var lineup_max := 2.6
var t := 0.0              # seconds since the snap
var end_t := 0.0
var after_t := 0.0
var duration := 0.0       # ms of the play animation
var ball := Actor.new()
var ball_pos := Vector2.ZERO
var carrier: Actor        # who has the ball at the end (trail + speed readout)
var carry_from := 0.0
var motion_actor: Actor
var result_kind := ""
var _off_play: OffPlay
var _def_play: DefPlay
var _formation: OffFormation
var _pkg: DefPackage
var _spot_after := Vector2.ZERO
var _rng := RandomNumberGenerator.new()


func _init(game) -> void:
	g = game


# ================================================================ setup

func _common(prev: PlayView, start: int) -> void:
	off_team = g.offense_team()
	def_team = g.defense_team()
	start_yl = start
	quarter = g.clock.quarter
	var driving_left: bool = (Session.player_right and g.player_ball) or (Session.player_left and g.cpu_ball)
	dir = -1.0 if driving_left else 1.0
	_rng.seed = hash(str(g.snap_count) + off_team.abbr + str(start_yl) + str(Time.get_ticks_usec()))
	for a in actors:
		a.team = off_team if a.off else def_team
	_place_from(prev)


## Scrimmage play from the two locked calls.
func setup_scrimmage(off: Option, def: Option, prev: PlayView, hurry: bool) -> void:
	kind = "SCRIMMAGE"
	no_huddle = hurry
	_off_play = off.off_play
	_def_play = def.def_play if def != null else null
	_formation = _off_play.formation
	_pkg = _def_play.formation.pkg if _def_play != null else DefPackage.of("NICKEL")
	if _pkg.dl + _pkg.lb + _pkg.db == 0:
		_pkg = DefPackage.of("NICKEL")     # a real play against a special-teams unit
	_build_offense(g.offense_roster(), _formation)
	_build_defense(g.defense_roster(), _pkg)
	_common(prev, g.yardline)


## Kneel / spike out of an under-center set against a base defense.
func setup_clock_play(code: int, prev: PlayView) -> void:
	kind = "KNEEL" if code == Option.KNEEL else "SPIKE"
	for f in OffensivePlaybook.formations():
		if f.group == "UNDER_CENTER" and f.personnel.id == "P12":
			_formation = f
			break
	if _formation == null:
		_formation = OffensivePlaybook.formations()[0]
	_pkg = DefPackage.of("BASE_43")
	_build_offense(g.offense_roster(), _formation)
	_build_defense(g.defense_roster(), _pkg)
	_common(prev, g.yardline)


## Special-teams units: kickoffs (also squib, onside, safety kick), punts, field goals, PATs.
func setup_kick(k: String, prev: PlayView) -> void:
	kind = k
	var ko: Roster = g.offense_roster()
	var kd: Roster = g.defense_roster()
	var used := []
	match k:
		"KICKOFF":
			# 2025 dynamic kickoff: the kicker at his spot, the other 10 on the receiving
			# team's 40; at least 9 return players in the setup zone (their 30-35) and up to
			# 2 returners in the landing zone (goal line to the 20). Onside kicks use the
			# traditional alignment.
			var spot := 20 if g.safety_kickoff else 35
			var onside := onside_kick
			var kicker: Player = ko.p if g.safety_kickoff else ko.k
			actors.append(_actor(true, kicker, "K", Vector2(-2.0, -8.0)))
			used.append(kicker)
			var cov := _st_players(ko, 10, used, ["LB", "SS", "FS", "CB", "WR", "RB", "TE"])
			var cov_y := -1.0 if onside else 60.0 - spot      # B40
			for i in cov.size():
				var x := -22.0 + i * (44.0 / 9.0)
				if absf(x) < 2.0:
					x = 2.5 * signf(x if x != 0 else 1.0)
				actors.append(_actor(true, cov[i], "CV", Vector2(x, cov_y)))
			var used_r := []
			var krs: Array = [ko_kr(kd, 0), ko_kr(kd, 1)]
			var n_ret := 1 if onside else 2
			for i in n_ret:
				if krs[i] != null and not used_r.has(krs[i]):
					var ry := 93.0 - spot if not onside else 30.0 - spot + 35.0
					actors.append(_actor(false, krs[i], "KR", Vector2(-6.0 + 12.0 * i if n_ret > 1 else 0.0, ry)))
					used_r.append(krs[i])
			var blk := _st_players(kd, 11 - used_r.size(), used_r, ["TE", "LB", "FB", "RB", "WR", "SS", "FS", "OL"])
			for i in blk.size():
				var x2 := -21.0 + i * (42.0 / maxf(1.0, blk.size() - 1.0))
				var by := (66.0 + (i % 2) * 2.5) - spot if not onside else 12.0
				actors.append(_actor(false, blk[i], "BL", Vector2(x2, by)))
			_common(prev, spot)
		"PUNT":
			for i in 5:
				if i < ko.ols.size():
					actors.append(_actor(true, ko.ols[i], "OL", Vector2(OL_X[i], -0.6)))
					used.append(ko.ols[i])
			actors.append(_actor(true, ko.p, "P", Vector2(0, -11)))
			used.append(ko.p)
			var pp := _st_players(ko, 1, used, ["SS", "FS", "LB"])
			for p in pp:
				actors.append(_actor(true, p, "PP", Vector2(0.8, -5.5)))
				used.append(p)
			var wings := _st_players(ko, 2, used, ["TE", "LB"])
			for i in wings.size():
				actors.append(_actor(true, wings[i], "W", Vector2(-5.5 if i == 0 else 5.5, -1.2)))
				used.append(wings[i])
			var gun := _st_players(ko, 2, used, ["CB", "WR", "SS"])
			for i in gun.size():
				actors.append(_actor(true, gun[i], "G", Vector2(-22.0 if i == 0 else 22.0, -0.5)))
			var pr: Player = kd.pr if kd.pr != null else kd.wr(1)
			actors.append(_actor(false, pr, "PR", Vector2(0, 40.0)))
			var used_d := [pr]
			var jam := _st_players(kd, 2, used_d, ["CB", "SS", "FS"])
			for i in jam.size():
				actors.append(_actor(false, jam[i], "J", Vector2(-21.0 if i == 0 else 21.0, 1.0)))
				used_d.append(jam[i])
			var rush := _st_players(kd, 8, used_d, ["LB", "DE", "DT", "SS", "TE", "CB"])
			for i in rush.size():
				actors.append(_actor(false, rush[i], "RU", Vector2(-7.0 + i * 2.0, 1.0)))
			_common(prev, g.yardline)
		"FG", "XP":
			var line := []
			for i in 7:
				if i < ko.ols.size():
					line.append(ko.ols[i])
			var tes := _st_players(ko, 9 - line.size(), line, ["TE", "LB", "DE"])
			line.append_array(tes)
			for i in line.size():
				var x := -8.0 + i * 2.0
				actors.append(_actor(true, line[i], "OL" if absf(x) <= 6.0 else "W", Vector2(x, -0.6 if absf(x) <= 6.0 else -1.2)))
			var holder: Player = ko.p if ko.p != ko.k else ko.qb(2)
			actors.append(_actor(true, holder, "H", Vector2(0, -7)))
			actors.append(_actor(true, ko.k, "K", Vector2(-2.0, -9.8)))
			var blk2 := _st_players(kd, 11, [], ["DT", "DE", "LB", "CB", "SS", "FS"])
			for i in blk2.size():
				var deep := i >= 9
				actors.append(_actor(false, blk2[i], "RU", Vector2(-8.0 + i * 2.0 if not deep else (-6.0 if i == 9 else 6.0), 1.0 if not deep else 9.0)))
			_common(prev, 85 if k == "XP" else g.yardline)


static func ko_kr(ro: Roster, i: int) -> Player:
	return ro.krs[i] if i < ro.krs.size() else ro.rb(1)


## Special-teams players: backups first, the fastest tacklers among them.
static func _st_players(ro: Roster, n: int, exclude: Array, groups: Array) -> Array:
	var cands := []
	for depth_first in [true, false]:
		for grp in groups:
			var list := ro.group(grp)
			for i in list.size():
				var pl: Player = list[i]
				var starter: bool = i < Roster.STARTERS.get(grp, 1)
				if starter == depth_first or exclude.has(pl) or cands.has(pl):
					continue
				cands.append(pl)
	# Backups were added first; keep that preference but sort each half by speed + tackling.
	cands.sort_custom(func(a: Player, b: Player) -> bool:
		return (a.r("SPD") + a.r("TAK")) > (b.r("SPD") + b.r("TAK")))
	var backups := cands.filter(func(p): return not _is_starter(ro, p))
	var starters := cands.filter(func(p): return _is_starter(ro, p))
	return (backups + starters).slice(0, n)


static func _is_starter(ro: Roster, pl: Player) -> bool:
	var list := ro.group(pl.position)
	var i := list.find(pl)
	return i >= 0 and i < Roster.STARTERS.get(pl.position, 1)


func _build_offense(ro: Roster, f: OffFormation) -> void:
	for i in 5:
		actors.append(_actor(true, ro.ols[i] if i < ro.ols.size() else null, "OL", Vector2(OL_X[i], -0.6)))
	# Tight ends are the first Y / H / A roles the personnel calls for; the rest are receivers.
	var te_roles := []
	for r in ["Y", "H", "A"]:
		if f.spots.has(r) and te_roles.size() < f.personnel.tight_ends:
			te_roles.append(r)
	var wr_i := 1
	var te_i := 1
	for role in f.spots:
		var pl: Player = null
		match role:
			"QB": pl = ro.qb(1)
			"RB": pl = ro.rb(1)
			"F": pl = ro.fb
			_:
				if role in te_roles:
					pl = ro.te(te_i)
					te_i += 1
				else:
					pl = ro.wr(wr_i)
					wr_i += 1
		actors.append(_actor(true, pl, role, f.spots[role]))


func _build_defense(ro: Roster, pkg: DefPackage) -> void:
	var unit := Talent.defense_unit(ro, pkg)
	var spots := PlayArt._alignment(pkg)
	var dl := spots.filter(func(s): return s.z == 0)
	dl.sort_custom(func(a, b): return a.x < b.x)
	# Edge rushers on the ends, tackles inside.
	var dl_players: Array = unit.dl.duplicate()
	var ends := dl_players.filter(func(p): return p.position == "DE")
	var inside := dl_players.filter(func(p): return p.position != "DE")
	var order := []
	for i in dl.size():
		var is_end := i == 0 or i == dl.size() - 1
		var src: Array = ends if (is_end and not ends.is_empty()) or inside.is_empty() else inside
		order.append(src.pop_front())
	for i in dl.size():
		actors.append(_actor(false, order[i], "DL", Vector2(dl[i].x, dl[i].y)))
	var lbs := spots.filter(func(s): return s.z == 1)
	lbs.sort_custom(func(a, b): return absf(a.x) < absf(b.x))
	for i in lbs.size():
		actors.append(_actor(false, unit.lb[i] if i < unit.lb.size() else ro.lb(i + 1), "LB", Vector2(lbs[i].x, lbs[i].y)))
	var cbs: Array = unit.cb.duplicate()
	var safeties: Array = unit.s.duplicate()
	for s in spots:
		match int(s.z):
			2: actors.append(_actor(false, cbs.pop_front() if not cbs.is_empty() else ro.cb(1), "CB", Vector2(s.x, s.y)))
			4: actors.append(_actor(false, cbs.pop_front() if not cbs.is_empty() else ro.cb(3), "NB", Vector2(s.x, s.y)))
			3:
				var pl: Player = safeties.pop_front() if not safeties.is_empty() else (cbs.pop_front() if not cbs.is_empty() else ro.ss(1))
				actors.append(_actor(false, pl, "S", Vector2(s.x, s.y)))
	# Corners line up over the outside receivers, the nickel over the slot.
	var recv := actors.filter(func(a): return a.off and a.role in ["X", "Y", "Z", "H", "A"])
	var left := recv.filter(func(a): return a.home.x < 0)
	var right := recv.filter(func(a): return a.home.x >= 0)
	left.sort_custom(func(a, b): return a.home.x < b.home.x)
	right.sort_custom(func(a, b): return a.home.x > b.home.x)
	for a in actors:
		if a.off:
			continue
		if a.role == "CB":
			var side: Array = left if a.home.x < 0 else right
			if not side.is_empty():
				a.home.x = side[0].home.x + (1.0 if a.home.x < 0 else -1.0)
		elif a.role == "NB":
			var side2: Array = left if a.home.x < 0 else right
			if side2.size() >= 2:
				a.home.x = side2[1].home.x + (1.0 if a.home.x < 0 else -1.0)
	# A slot receiver with nobody over him: the nearest linebacker / safety walks out to
	# an apex position between him and the box.
	for side_list in [left, right]:
		if side_list.size() < 2:
			continue
		var slot = side_list[1]
		if absf(slot.home.x) < 7.0:
			continue
		var covered := false
		for d in actors:
			if not d.off and d.role in ["NB", "CB"] and absf(d.home.x - slot.home.x) < 3.0:
				covered = true
		if covered:
			continue
		var best = null
		var bd := INF
		for d in actors:
			if not d.off and d.role in ["LB", "S"] and signf(d.home.x) == signf(slot.home.x):
				var dist: float = d.home.distance_to(slot.home)
				if dist < bd:
					bd = dist
					best = d
		if best != null:
			best.home = Vector2(slot.home.x * 0.75, 5.0)


func _actor(off: bool, pl: Player, role: String, home: Vector2) -> Actor:
	var a := Actor.new()
	a.off = off
	a.player = pl
	a.role = role
	a.home = home
	return a


## Everyone starts where the last view left them; new players run on from their sideline
## and players who aren't in this unit run off.
func _place_from(prev: PlayView) -> void:
	var have := {}
	var carry: bool = prev != null and prev.quarter == quarter
	if carry:
		for a in prev.actors:
			if a.player != null:
				have[a.player] = a
	for a in actors:
		var target := presnap_pos(a)
		a.goal = target
		a.pace = SPRINT if no_huddle else JOG
		var old: Actor = have.get(a.player, null) if a.player != null else null
		if old != null:
			a.pos = from_world(prev.to_world(old.pos))
			have.erase(a.player)
		else:
			# Running on from the sideline nearest his spot.
			var tw := to_world(target)
			var side := signf(tw.y) if absf(tw.y) > 0.5 else (-1.0 if a.team == Session.home_team else 1.0)
			a.pos = from_world(Vector2(tw.x + _rng.randf_range(-6.0, 6.0), side * SIDELINE))
			a.pace = SPRINT
	if carry:
		for pl in have:
			var old2: Actor = have[pl]
			var l := Actor.new()
			l.off = old2.off
			l.team = old2.team
			l.player = pl
			l.pos = from_world(prev.to_world(old2.pos))
			var side2 := -1.0 if old2.team == Session.home_team else 1.0
			l.goal = from_world(Vector2(prev.to_world(old2.pos).x, side2 * (SIDELINE + 1.5)))
			l.pace = SPRINT
			leavers.append(l)
	# The official has spotted the ball (on the tee for a kickoff).
	ball_pos = Vector2(0, 0.0 if kind == "KICKOFF" else 0.25)
	# Wait for everyone to get to his spot (subs may be coming from the sideline).
	var need := 0.0
	for a in actors:
		need = maxf(need, a.pos.distance_to(a.goal) / a.pace)
	lineup_max = clampf(need + 0.3, 0.8 if no_huddle else 1.2, 4.5)


## Lined up (everyone at his spot, or the time ran out).
func is_set() -> bool:
	if lineup_t >= lineup_max:
		return true
	if lineup_t < 0.3:
		return false
	for a in actors:
		if a.pos.distance_to(a.goal) > 0.35:
			return false
	return true


## Everyone at his spot when the lineup is over (nobody is still jogging out at the snap).
func settle_lineup() -> void:
	for a in actors:
		if a.pos.distance_to(a.goal) > 0.4:
			a.pos = a.goal
	leavers.clear()


func attach_presnap(presnap: Presnap) -> void:
	ps = presnap
	phase = Phase.PRESNAP
	leavers.clear()     # off the field before the snap


# ---------------------------------------------------------------- coordinate frames

func _abs_x(yl: float) -> float:
	return yl if dir > 0 else 100.0 - yl


func to_world(p: Vector2) -> Vector2:
	return Vector2(_abs_x(start_yl + p.y), p.x * dir)


func from_world(w: Vector2) -> Vector2:
	var yl := w.x if dir > 0 else 100.0 - w.x
	return Vector2(w.y * dir, yl - start_yl)


# ---------------------------------------------------------------- alignment

func _off_play_now() -> OffPlay:
	return ps.off_play() if ps != null else _off_play


func _def_call() -> DefensiveCall:
	if ps != null:
		return ps.def_call()
	return _def_play.call if _def_play != null else null


func _adj(which: String) -> String:
	if ps == null:
		return "NONE" if which == "motion" else "NORMAL"
	match which:
		"motion": return ps.motion
		"dl": return ps.dl
		"lb": return ps.lb
	return ps.db


## Where an actor stands before the snap, with the defense's adjustments and the motion.
func presnap_pos(a: Actor) -> Vector2:
	if a.shift != Vector2.ZERO:
		return a.home + a.shift
	var p := a.home
	if kind != "SCRIMMAGE":
		return p
	if a.off:
		if a == motion_actor:
			p = _motion_pos(a)
		return p
	match a.role:
		"DL":
			match _adj("dl"):
				"PINCH": p.x *= 0.72
				"SPREAD": p.x *= 1.45
				"SLANT": p.x += 0.9 * _strong_side()
		"LB":
			match _adj("lb"):
				"WALK_UP": p.y = 2.4
				"DROP": p.y = 7.5
				"SPY":
					if absf(p.x) < 0.1:
						p.y = 6.5
		"CB", "NB":
			match _adj("db"):
				"PRESS": p.y = 1.1
				"BAIL": p.y = 8.5
		"S":
			if _adj("db") == "SAFETY_DOWN" and p.x * _strong_side() >= 0:
				p = Vector2(6.0 * _strong_side(), 6.0)
	# Defenders react to the motion: in man coverage his defender runs with him,
	# in zone the linebackers bump over.
	if motion_actor != null and ps != null and ps.motion_ms > 0:
		var mp := _motion_pos(motion_actor)
		var shift := mp.x - motion_actor.home.x
		var c: DefensiveCall = _def_call()
		if c != null and c.man and a == _motion_defender():
			p.x = lerpf(p.x, mp.x + signf(p.x) * 0.8, minf(1.0, ps.motion_ms / 500.0))
		elif a.role == "LB":
			p.x += clampf(shift * 0.12, -2.0, 2.0)
	return p


## +1 when the strength of the formation (more receivers) is to the offense's right.
func _strong_side() -> float:
	var s := 0.0
	for a in actors:
		if a.off and a.role in ["X", "Y", "Z", "H", "A"]:
			s += signf(a.home.x)
	return 1.0 if s >= 0 else -1.0


func _pick_motion_actor() -> Actor:
	var want: Array
	match _adj("motion"):
		"JET": want = ["H", "Z", "A", "X"]
		"SHORT": want = ["X", "Z"]
		"ORBIT": want = ["H", "Z", "RB"]
		_: return null
	var play := _off_play_now()
	# A jet sweep is run by its motion man.
	for role in play.routes:
		if play.routes[role] == "jet":
			want = [role] + want
	for r in want:
		for a in actors:
			if a.off and a.role == r:
				return a
	return null


func _motion_pos(a: Actor) -> Vector2:
	if ps == null:
		return a.home
	if ps.motion == "MANUAL":
		return a.home + a.shift                 # wherever the user has run him
	var m := clampf(ps.motion_ms / Presnap.MOTION_MS, 0.0, 1.0)
	var s := signf(a.home.x) if a.home.x != 0 else 1.0
	match ps.motion:
		"JET":
			var y := lerpf(a.home.y, -1.2, minf(1.0, m * 3.0))
			return Vector2(lerpf(a.home.x, -s * 2.5, m), y)
		"SHORT":
			return Vector2(lerpf(a.home.x, s * 7.0, m), a.home.y)
		"ORBIT":
			var back := Vector2(-s * 2.0, -6.0)
			if m < 0.6:
				return a.home.lerp(back, m / 0.6)
			return back.lerp(Vector2(a.home.x * 0.55, -2.0), (m - 0.6) / 0.4)
	return a.home


func _motion_defender() -> Actor:
	if motion_actor == null:
		return null
	var best: Actor = null
	var bd := INF
	for a in actors:
		if not a.off and a.role in ["CB", "NB", "S", "LB"]:
			var d: float = a.home.distance_to(motion_actor.home)
			if d < bd:
				bd = d
				best = a
	return best


# ================================================================ time

func advance(delta_ms: float) -> void:
	var dt := delta_ms / 1000.0
	match phase:
		Phase.LINEUP:
			lineup_t += dt
			_steer(dt)
		Phase.PRESNAP:
			if ps != null:
				if motion_actor == null and ps.motion != "NONE":
					motion_actor = _pick_motion_actor()
				elif motion_actor != null and ps.motion == "NONE":
					motion_actor = null
			for a in actors:
				a.pos = presnap_pos(a)
			_steer_leavers(dt)
		Phase.PLAY:
			t = minf(end_t + 0.7, t + dt)
			_apply_frame(t)
			_steer_leavers(dt)
		Phase.AFTER:
			after_t += dt
			if after_t > 1.3:
				ball_pos = ball_pos.move_toward(_spot_after, 12.0 * dt)
			_steer(dt)
	for a in actors:
		a.bounce = maxf(0.0, a.bounce - dt)
	_motion(dt)


## Facing, speed and stride for the action-mode figures (from how far each player moved).
func _motion(dt: float) -> void:
	if dt <= 0.0:
		return
	for a in actors + leavers:
		if a.last == Vector2.INF:
			a.last = a.pos
		var d: Vector2 = a.pos - a.last
		a.last = a.pos
		var sv := Vector2(dir * d.y, dir * d.x)        # field -> screen direction
		var sp := d.length() / dt
		a.speed = lerpf(a.speed, sp, 1.0 - exp(-dt * 14.0))
		var rest := Vector2(dir if a.off else -dir, 0)
		if a.face == Vector2.ZERO:
			a.face = rest
		# Turn toward where he's running (or, standing still in a play, back to facing the
		# other team) at a human rate, through the in-between directions.
		var want: Vector2 = a.face
		if sp > 0.8:
			want = sv.normalized()
		elif phase != Phase.AFTER:
			want = rest
		var turn: float = a.face.angle_to(want)
		var rate := (10.0 if sp > 0.8 else 4.0) * dt
		a.face = a.face.rotated(clampf(turn, -rate, rate))
		a.stride += sp * dt * 2.2
		# Run cycle: about 2 strides a second jogging, 3+ at full speed (4 frames a stride).
		if sp > 0.8:
			a.gait += dt * 4.0 * (1.5 + 0.2 * minf(sp, 10.0))


## Action mode: show a play that is happening right now (the simulation is still running).
var _live_sim: PlaySim
var _live_t := 0.0


func follow_live(sim: PlaySim) -> void:
	if not is_same(_live_sim, sim):
		_live_sim = sim
		phase = Phase.PLAY
		leavers.clear()
		carrier = null
		carry_from = 0.0
		result_kind = ""
		_live_t = sim.t
		t = 0.0
	_frames = sim.frames
	end_t = sim.t
	# Draw one tick behind the simulation, blending between its 30 Hz steps so everyone moves
	# smoothly at the screen's frame rate (instead of hopping every other frame).
	var tt := sim.t if sim.dead else maxf(0.0, sim.t - PlaySim.DT + minf(sim._live_acc, PlaySim.DT))
	t = maxf(tt, t)
	duration = (end_t + 0.15) * 1000.0
	_apply_frame(t)
	_motion(t - _live_t)
	_live_t = t


func _steer(dt: float) -> void:
	for a in actors:
		a.pos = a.pos.move_toward(a.goal, a.pace * dt)
	_steer_leavers(dt)


func _steer_leavers(dt: float) -> void:
	for l in leavers:
		l.pos = l.pos.move_toward(l.goal, l.pace * dt)
	leavers = leavers.filter(func(l): return l.pos.distance_to(l.goal) > 0.3)


func finish() -> void:
	if phase == Phase.PLAY:
		t = end_t + 0.7
		_apply_frame(t)


# ================================================================ the play (from the simulation)

var _frames: Array = []
var _ball_h := 0.0
var _holder_i := -1


func _find(pl: Player, off: bool) -> Actor:
	if pl == null:
		return null
	for a in actors:
		if a.off == off and a.player == pl:
			return a
	return null


func _role(r: String) -> Actor:
	for a in actors:
		if a.off and a.role == r:
			return a
	return null


## Plays back a simulated snap tick by tick.
func play_sim(sim: PlaySim, r: Dictionary) -> void:
	phase = Phase.PLAY
	leavers.clear()
	_frames = sim.frames
	t = 0.0
	end_t = sim.t
	duration = (end_t + 0.15) * 1000.0
	result_kind = r.get("kind", "")
	carrier = null
	carry_from = 0.0
	# The players' names can change on a fake (the holder plays quarterback).
	var ca = sim.result.get("carrier_agent")
	if ca != null and ca.idx < actors.size():
		carrier = actors[ca.idx]
		for i in _frames.size():
			if _frames[i].holder == ca.idx:
				carry_from = _frames[i].t
				break
	_apply_frame(0.0)


func _frame_at(tt: float) -> Array:
	var x := clampf(tt / PlaySim.DT, 0.0, float(_frames.size() - 1))
	var k := int(x)
	return [k, x - k]


func _apply_frame(tt: float) -> void:
	if _frames.is_empty():
		return
	var kf := _frame_at(tt)
	var a0: Dictionary = _frames[kf[0]]
	var a1: Dictionary = _frames[mini(kf[0] + 1, _frames.size() - 1)]
	var f: float = kf[1]
	for i in actors.size():
		actors[i].pos = (a0.pos[i] as Vector2).lerp(a1.pos[i], f)
	ball_pos = (a0.ball as Vector2).lerp(a1.ball, f)
	_ball_h = lerpf(a0.h, a1.h, f)
	_holder_i = a0.holder


func _actor_pos_at(i: int, tt: float) -> Vector2:
	var kf := _frame_at(tt)
	var a0: Dictionary = _frames[kf[0]]
	var a1: Dictionary = _frames[mini(kf[0] + 1, _frames.size() - 1)]
	return (a0.pos[i] as Vector2).lerp(a1.pos[i], kf[1])


static func _clamp_field(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, -25.5, 25.5), p.y)


## A path for a route / run code, starting at (x, y). Mirrors PlayArt's diagrams; the
## play simulation uses it for routes and run paths.
static func route_path(code: String, role: String, x: float, y: float, side: int) -> Array:
	var s := -1.0 if x < 0 else 1.0
	var sd := float(side)
	var pts := []
	match code:
		"go": pts = [x, y, x, 30]
		"fade": pts = [x, y, x + 1.5 * s, 30]
		"seam": pts = [x, y, x, 28]
		"slant": pts = [x, y, x, 2, x - 6 * s, 8, x - 10 * s, 12]
		"quick_out": pts = [x, y, x, 4, x + 4 * s, 4, x + 6 * s, 3.5]
		"out": pts = [x, y, x, 10, x + 6 * s, 10, x + 8 * s, 9.5]
		"dig": pts = [x, y, x, 11, x - 11 * s, 11, x - 16 * s, 11.5]
		"curl": pts = [x, y, x, 9, x - 1.5 * s, 7.5]
		"hitch": pts = [x, y, x, 6, x - 0.8 * s, 5]
		"comeback": pts = [x, y, x, 14, x + 2 * s, 12]
		"post": pts = [x, y, x, 10, x - 7 * s, 19, x - 10 * s, 28]
		"corner": pts = [x, y, x, 9, x + 7 * s, 17, x + 9 * s, 22]
		"flat": pts = [x, y, x + 2 * s, 1.5, x + 9 * s, 3, x + 13 * s, 4]
		"wheel": pts = [x, y, x + 5 * s, 1, x + 8 * s, 4, x + 8 * s, 28]
		"drag": pts = [x, y, x, 1.5, x - 16 * s, 2.5, x - 22 * s, 3]
		"shallow": pts = [x, y, x, 3, x - 14 * s, 4.5, x - 20 * s, 5]
		"cross": pts = [x, y, x, 7, x - 18 * s, 13, x - 24 * s, 15]
		"sit": pts = [x, y, x, 6, x - 0.6 * s, 5.4]
		"swing":
			var d := (-1.0 if x <= 0 else 1.0) if role == "RB" else s
			pts = [x, y, x + 3 * d, y - 0.3, x + 9 * d, 0.5, x + 13 * d, 3]
		"texas":
			var d2 := -1.0 if x <= 0 else 1.0
			pts = [x, y, x + 3 * d2, 0.5, x + 1.5 * d2, 6, x - 2 * d2, 10]
		"screen":
			if role == "RB":
				var d3 := -1.0 if x <= 0 else 1.0
				pts = [x, y, x + 2 * d3, y + 1, x + 7 * d3, -1.5]
			else:
				pts = [x, y, x - s, y - 1.6, x - 4.5 * s, y - 1.3]
		"bubble": pts = [x, y, x + 1.2 * s, y - 1.6, x + 4.5 * s, y - 1.1]
		"dive": pts = [x, y, sd, -0.5, sd, 6]
		"iz": pts = [x, y, 3 * sd, 0, 3 * sd, 7]
		"oz": pts = [x, y, 6 * sd, -1.2, 10 * sd, 1, 11 * sd, 7]
		"power": pts = [x, y, sd, y + 1.5, 4.5 * sd, 0, 5 * sd, 7]
		"counter": pts = [x, y, x - 1.2 * sd, y + 0.4, 4.5 * sd, 0, 5 * sd, 7]
		"toss": pts = [x, y, 8 * sd, y + 1, 12 * sd, 0, 13 * sd, 6]
		"draw": pts = [x, y, x, y + 1.2, 0.5 * sd, 6]
		"iso": pts = [x, y, sd, 0, sd, 7]
		"trap": pts = [x, y, 1.5 * sd, 0, 1.5 * sd, 7]
		"jet": pts = [x, y, -12 * s, -2.2, -15 * s, 6]
		"read": pts = [x, y, x - sd * 4, -3, -sd * 9, 4]
		"qbdraw": pts = [x, y, x, y + 1, 0.5 * sd, 5]
		"sneak": pts = [x, y, 0, 3]
		"fake": pts = [x, y, x + 2 * sd, y + 2.2, x + 3 * sd, y + 4]
		"lead": pts = [x, y, 1.5 * sd, 0.8, 2 * sd, 2.5]
		"boot": pts = [x, y, 2 * sd, -4.6, 8 * sd, -3.8]
		"block": pts = [x, y, x, y + 1.5]
		_: pts = [x, y, x, y + 1.0]
	var out := []
	for i in range(0, pts.size(), 2):
		out.append(Vector2(pts[i], pts[i + 1]))
	return out



# ================================================================ after the whistle

## Players walk back to their huddles for the next snap, or celebrate a big play first.
func begin_after(rec: Dictionary) -> void:
	phase = Phase.AFTER
	after_t = 0.0
	finish()
	# Where the next snap is, in this view's frame, and which way that offense faces.
	var next_off: Team = g.offense_team()
	var same: bool = next_off == off_team
	var next_yl: float = 85.0 if g.pat and g.play_filter != "TWO POINT" else float(g.yardline)
	if g.trigger_kickoff:
		next_yl = 20.0 if g.safety_kickoff else 35.0
	var spot_abs := next_yl if same else 100.0 - next_yl
	var face := 1.0 if same else -1.0
	var spot := Vector2(0, spot_abs - start_yl)
	_spot_after = spot + Vector2(0, 0.25 * face)
	# Big plays: the hero's teammates run to him and everyone bounces.
	var hero: Actor = null
	var party_off := true
	var big := false
	if rec.get("td", false) or rec.get("fumble_td", false):
		big = true
		hero = carrier
		party_off = carrier.off if carrier != null else true
		if rec.get("fumble_td", false):
			party_off = not party_off
			hero = null
	elif rec.kind == "int" or rec.kind == "sack":
		hero = carrier if rec.kind == "int" else _find(rec.sacker, false)
		party_off = false
	elif (rec.kind == "fg" or rec.kind == "xp") and rec.get("good", false):
		hero = _role("K")
	var oi := 0
	var di := 0
	for a in actors:
		var on_next_off: bool = a.team == next_off
		var center := spot + Vector2(0, (-8.0 if on_next_off else 6.0) * face)
		var n := 11.0
		var i := oi if on_next_off else di
		var rad := 2.3 if on_next_off else 3.2
		var ang := TAU * i / n + (0.0 if on_next_off else 0.3)
		a.goal = _clamp_field(center + Vector2(cos(ang) * rad * 1.3, sin(ang) * rad))
		a.pace = WALK + _rng.randf_range(-0.3, 0.4)
		if on_next_off:
			oi += 1
		else:
			di += 1
		if hero != null and a == hero:
			a.bounce = 3.0 if big else 1.6
			a.goal = a.pos
		elif big and a.off == party_off and hero != null and a.pos.distance_to(hero.pos) < 30.0:
			# Run over and celebrate, then (handled by Game) the next unit comes on.
			a.goal = hero.pos + Vector2(_rng.randf_range(-2.5, 2.5), _rng.randf_range(-2.5, 2.5))
			a.pace = JOG + 1.5
			a.bounce = 3.0
	# After a score or a kick, the units head to their sidelines and the next ones come on.
	var kick_play := kind != "SCRIMMAGE" and kind != "KNEEL" and kind != "SPIKE"
	if big or g.trigger_kickoff or kick_play:
		for a in actors:
			if a.bounce <= 0.0 or a == hero:
				var side := -1.0 if a.team == Session.home_team else 1.0
				var w := to_world(a.pos)
				if a.bounce <= 0.0:
					a.goal = from_world(Vector2(w.x, side * (SIDELINE - 2.0)))
					a.pace = JOG


# ================================================================ drawing

## Field yards (x across, y downfield from the line of scrimmage) -> screen.
func screen_pos(p: Vector2) -> Vector2:
	var w := to_world(p)
	var lat := Layout.field_height / FIELD_W
	return Vector2(Layout.FIELD_X + w.x * Layout.YARD, Layout.FIELD_Y + Layout.field_height / 2.0 + clampf(w.y, -27.5, 27.5) * lat)


func render(gfx: Gfx, live: bool) -> void:
	var y0 := float(Layout.FIELD_Y)
	var h := float(Layout.field_height)
	if live:
		gfx.rect(Layout.CONTENT_X, y0, Layout.CONTENT_W, h, Color(0.02, 0.06, 0.04, 0.3))
	# Trail behind the ball carrier.
	var ci := actors.find(carrier) if carrier != null else -1
	if phase == Phase.PLAY and ci >= 0 and t > carry_from and not _frames.is_empty():
		var pts := PackedVector2Array()
		var tt := carry_from
		while tt <= minf(t, end_t):
			pts.append(screen_pos(_actor_pos_at(ci, tt)))
			tt += 0.04
		if pts.size() >= 2:
			gfx.ci.draw_polyline(pts, Color(1, 1, 1, 0.5), 3.0, true)
	var f := Fonts.safety
	var clock_s := Time.get_ticks_msec() / 1000.0
	for l in leavers:
		_draw_dot(gfx, f, l, screen_pos(l.pos), 0.6)
	for pass_off in [false, true]:
		for a in actors:
			if a.off == pass_off:
				var p := screen_pos(a.pos)
				if a.bounce > 0.0:
					p.y -= absf(sin(clock_s * 11.0 + a.home.x)) * 5.0
				_draw_dot(gfx, f, a, p, 1.0)
				if phase == Phase.PLAY and _holder_i >= 0 and _holder_i < actors.size() and actors[_holder_i] == a:
					gfx.oval_outline(p.x - DOT_R - 2, p.y - DOT_R - 2, 2 * DOT_R + 4, 2 * DOT_R + 4, Color.BLACK, 2.2)
	# The ball (in the air: bigger, with its shadow on the ground).
	var b := screen_pos(ball_pos)
	var lift := _ball_h if phase == Phase.PLAY else 0.0
	if lift > 0.3:
		gfx.oval(b.x - 4.0, b.y - 2.0, 8.0, 4.0, Color(0, 0, 0, 0.35))
	var br := 3.8 + clampf(lift * 0.18, 0.0, 3.0)
	if Session.action:
		if _holder_i < 0 or phase != Phase.PLAY:
			_draw_football(gfx, b.x, b.y - lift * 1.4, br, lift)
	else:
		gfx.circle(b.x, b.y - lift * 1.4, br + 1.4, Color.BLACK)
		gfx.circle(b.x, b.y - lift * 1.4, br, Color(0.55, 0.3, 0.13))
	# Ball carrier and his speed.
	if phase == Phase.PLAY and ci >= 0 and t >= carry_from and t <= end_t + 0.5 and carrier.player != null:
		var p1 := _actor_pos_at(ci, t)
		var p2 := _actor_pos_at(ci, maxf(carry_from, t - 0.15))
		var mph := p1.distance_to(p2) / 0.15 * MPH if t <= end_t else 0.0
		var label := "#%d %s" % [carrier.player.number, carrier.player.name]
		var sf := Fonts.playname
		var bx := Layout.CONTENT_X + 14.0
		var by := y0 + h - 34.0
		gfx.rrect(bx - 8, by - 6, sf.width(label) + 120, 30, 6, Color(0, 0, 0, 0.55))
		gfx.text(sf, label, bx, by, Color.WHITE)
		gfx.text(sf, "%.1f mph" % mph, bx + sf.width(label) + 14, by, Color(1, 0.85, 0.3))


func _draw_dot(gfx: Gfx, f: UiFont, a: Actor, p: Vector2, alpha: float) -> void:
	var tm: Team = a.team
	if tm == null:
		return
	if Session.action:
		_draw_figure(gfx, a, p, alpha)
		return
	# The team with the ball is filled in its colors, the other team dark with a ring.
	var filled := tm == off_team
	if filled:
		var ring := Gfx.readable_on(tm.primary, tm.secondary)
		gfx.circle(p.x, p.y + 1.2, DOT_R, Color(0, 0, 0, 0.35 * alpha))
		gfx.circle(p.x, p.y, DOT_R, Gfx.with_alpha(ring, alpha))
		gfx.circle(p.x, p.y, DOT_R - 1.8, Gfx.with_alpha(tm.primary, alpha))
	else:
		gfx.circle(p.x, p.y, DOT_R, Gfx.with_alpha(Gfx.lift_dark(tm.primary), alpha))
		gfx.circle(p.x, p.y, DOT_R - 1.8, Color(0.16, 0.12, 0.11, alpha))
	if a.player != null:
		var n := str(a.player.number)
		var c := Gfx.readable_on(tm.primary, Color.WHITE) if filled else Gfx.lift_dark(tm.primary)
		gfx.text(f, n, p.x - f.width(n) / 2.0, p.y - f.height() / 2.0 + 0.5, Gfx.with_alpha(c, alpha))


# ================================================================ action-mode figures

## A player seen from above and a little behind: shadow, running legs, jersey and shoulder pads
## (home team in its colors, the visitors in white), helmet with stripe and face mask.
func _draw_figure(gfx: Gfx, a: Actor, p: Vector2, alpha: float) -> void:
	var tm: Team = a.team
	var u := DOT_R / 8.6 * 1.3
	var kit := Session.kit_for(tm)
	var jersey: Color = Session.jersey_color(tm, kit)
	var trim: Color = Gfx.readable_on(tm.primary, tm.secondary) if kit == "COLOR" else \
			(tm.primary if kit == "WHITE" else Gfx.readable_on(jersey, Color.WHITE))
	var helmet: Color = tm.primary if Gfx.luminance(tm.primary) < 0.75 else tm.alt
	var face := a.face if a.face != Vector2.ZERO else Vector2(dir if a.off else -dir, 0)
	var ang := rad_to_deg(face.angle())
	var running := a.speed > 0.6
	var swing := sin(a.stride * 3.4) * 3.2 * u if running else 0.0
	gfx.oval(p.x - 8 * u, p.y + 4 * u, 16 * u, 6 * u, Color(0, 0, 0, 0.28 * alpha))
	gfx.push()
	gfx.rotate_about(p.x, p.y, ang)
	# Legs (cleats) swinging fore and aft.
	var pants := Color8(240, 240, 236) if kit != "COLOR" else tm.alt.lerp(Color8(230, 230, 228), 0.5)
	gfx.rrect(p.x - 2 * u + swing, p.y - 5.5 * u, 6 * u, 3.4 * u, 1.5 * u, Gfx.with_alpha(pants.darkened(0.15), alpha))
	gfx.rrect(p.x - 2 * u - swing, p.y + 2.1 * u, 6 * u, 3.4 * u, 1.5 * u, Gfx.with_alpha(pants.darkened(0.15), alpha))
	gfx.circle(p.x + 4 * u + swing, p.y - 3.8 * u, 1.6 * u, Gfx.with_alpha(Color8(20, 20, 22), alpha))
	gfx.circle(p.x + 4 * u - swing, p.y + 3.8 * u, 1.6 * u, Gfx.with_alpha(Color8(20, 20, 22), alpha))
	# Arms pumping, then the jersey and shoulder pads.
	gfx.circle(p.x + 1 * u - swing * 0.6, p.y - 7.6 * u, 2.2 * u, Gfx.with_alpha(jersey.darkened(0.12), alpha))
	gfx.circle(p.x + 1 * u + swing * 0.6, p.y + 7.6 * u, 2.2 * u, Gfx.with_alpha(jersey.darkened(0.12), alpha))
	gfx.rrect(p.x - 5 * u, p.y - 7.5 * u, 9 * u, 15 * u, 4 * u, Gfx.with_alpha(trim, alpha))
	gfx.rrect(p.x - 4.2 * u, p.y - 6.7 * u, 7.4 * u, 13.4 * u, 3.4 * u, Gfx.with_alpha(jersey, alpha))
	gfx.rect(p.x - 4.2 * u, p.y - 1 * u, 7.4 * u, 2 * u, Gfx.with_alpha(trim, alpha * 0.7))
	# Helmet: shell, stripe, face mask toward where he's facing.
	gfx.circle(p.x + 1.5 * u, p.y, 4.6 * u, Gfx.with_alpha(helmet.darkened(0.35), alpha))
	gfx.circle(p.x + 1.5 * u, p.y, 4.0 * u, Gfx.with_alpha(helmet, alpha))
	gfx.rect(p.x - 2.5 * u, p.y - 0.7 * u, 6.5 * u, 1.4 * u, Gfx.with_alpha(trim, alpha))
	gfx.rect(p.x + 5.2 * u, p.y - 3 * u, 1.4 * u, 6 * u, Gfx.with_alpha(Color8(70, 72, 78), alpha))
	gfx.circle(p.x + 0.5 * u, p.y - 1.8 * u, 1.1 * u, Color(1, 1, 1, 0.35 * alpha))
	gfx.pop()
	# The ball in his arms.
	var ci := actors.find(a)
	if phase == Phase.PLAY and ci >= 0 and ci == _holder_i:
		_draw_football(gfx, p.x + face.x * 5 * u - face.y * 4 * u, p.y + face.y * 5 * u + face.x * 4 * u, 3.6 * u, 0.0)


## A football: brown with white laces; spinning (its outline wobbles) in the air.
func _draw_football(gfx: Gfx, x: float, y: float, r: float, lift: float) -> void:
	var wob := 1.0
	if lift > 0.3:
		wob = 0.75 + 0.25 * absf(sin(Time.get_ticks_msec() * 0.03))
		gfx.oval(x - r, y + lift * 1.4 - r * 0.4, r * 2.0, r * 0.8, Color(0, 0, 0, 0.3))
	var w := r * 2.6
	var h := r * 1.6 * wob
	gfx.oval(x - w / 2.0 - 1, y - h / 2.0 - 1, w + 2, h + 2, Color8(40, 20, 8))
	gfx.oval(x - w / 2.0, y - h / 2.0, w, h, Color8(140, 74, 32))
	gfx.oval(x - w * 0.3, y - h * 0.38, w * 0.4, h * 0.25, Color(1, 1, 1, 0.18))
	gfx.rect(x - w * 0.2, y - 0.5, w * 0.4, 1.0, Color.WHITE)
	for i in 3:
		gfx.rect(x - w * 0.12 + i * w * 0.12, y - h * 0.18, 0.8, h * 0.36, Color.WHITE)
