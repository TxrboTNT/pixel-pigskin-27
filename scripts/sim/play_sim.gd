class_name PlaySim
extends RefCounted
## The play itself, simulated: 22 players moving at 30 ticks a second with speeds,
## acceleration, cutting, strength, hands and smarts from their ratings. Nothing is
## decided ahead of time:
##   * blockers and rushers engage; rushers win or lose by pass rush vs pass block, run
##     blockers drive defenders or get shed (run block vs block shedding)
##   * receivers run their routes; man defenders trail their man with a reaction lag
##     (route running vs coverage), zone defenders drop to landmarks and squeeze receivers
##     who come into their area; everybody breaks on the ball once it's thrown
##   * the quarterback goes through his reads, judging how open each receiver will be
##     when the ball gets there (and whether a defender is in the throwing lane); he
##     throws when one is open enough, steps up, scrambles or throws it away under pressure
##   * catches are contested (hands, catch in traffic, the defender's ball skills)
##   * ball carriers pick their way through defenders and behind blockers; tackles are
##     contested (tackling, hit power vs break tackle, trucking, jukes)
## Every tick is recorded for the play view, and the result (yards, who did what) goes
## back to the game.
##
## Live (action mode): the game steps the play in real time (live_advance) and the user drives
## one player: the QB (move, throw to a receiver), the ball carrier (move, sprint, juke) or a
## defender (move, sprint, dive at the ball carrier, switch). Everyone else plays it out.

const DT := 1.0 / 30.0
const SIDE := 26.65
const MAX_T := 15.0
const RUN_CODES := ["dive", "iz", "oz", "power", "counter", "toss", "draw", "iso", "trap", "jet", "read", "qbdraw", "sneak"]

var g  # Game
var view: PlayView
var agents: Array = []
var offense: Array = []
var defense: Array = []
var kind := "SCRIMMAGE"
var play: OffPlay
var call: DefensiveCall
var adj := {motion = "NONE", dl = "NORMAL", lb = "NORMAL", db = "NORMAL", stunt = "NONE"}
var start_yl := 0
var goal_y := 100.0
var own_goal_y := 0.0
var t := 0.0
var rng := RandomNumberGenerator.new()

# ---- ball ----
var ball_state := "snap"   # snap held air loose dead
var ball_pos := Vector2.ZERO
var ball_h := 0.0
var holder: SimAgent
var air := {}
var dead := false

# ---- play facts ----
var qb: SimAgent
var runner: SimAgent       # the designed ball carrier on a run
var is_run := false
var is_pa := false
var is_screen := false
var handoff_t := -1.0
var run_sig_t := -1.0      # when the defense can see it's a run
var pass_sig_t := -1.0     # ... or a pass
var reads: Array = []
var read_i := 0
var read_start := 0.0
var read_noise := 0.0
var drop_pt := Vector2.ZERO
var drop_t := 0.0
var scrambling := false
var option_kept := false
var is_hail := false

# ---- recording / result ----
var frames: Array = []     # {t, pos: PackedVector2Array, ball: Vector2, h: float, holder: int}
var events: Array = []
var result := {}
var _tackle_assists: Array = []


func _init(game) -> void:
	g = game
	rng.randomize()


# ================================================================ setup

func _from_view(v: PlayView) -> void:
	view = v
	start_yl = v.start_yl
	goal_y = 100.0 - start_yl
	own_goal_y = -float(start_yl)
	for i in v.actors.size():
		var a = v.actors[i]
		var s := SimAgent.new(i, a.off, a.team, a.player, a.role, a.pos)
		agents.append(s)
		if s.off:
			offense.append(s)
		else:
			defense.append(s)


## A scrimmage play from the view's alignment (motion man moving, adjustments applied).
func setup_scrimmage(v: PlayView, off_play: OffPlay, def_play: DefPlay, adjust: Dictionary) -> void:
	_from_view(v)
	kind = "SCRIMMAGE"
	play = off_play
	call = def_play.call if def_play != null and not def_play.call.is_special_teams() else DefensiveCall.of("COVER_3")
	if not adjust.is_empty():
		adj = adjust
	is_run = play.is_run()
	is_pa = play.kind == "PLAY_ACTION"
	is_screen = play.kind == "SCREEN"
	qb = _off_role("QB")
	ball_pos = Vector2(0, 0.3)
	# The motion man is moving at the snap.
	if v.motion_actor != null:
		var m: SimAgent = agents[v.actors.find(v.motion_actor)]
		var dirx := -signf(v.motion_actor.home.x) if v.motion_actor.home.x != 0 else 1.0
		if adj.motion == "JET":
			m.vel = Vector2(dirx * m.top * 0.85, 0)
		elif adj.motion == "SHORT":
			m.vel = Vector2(-dirx * 2.0, 0)
		elif adj.motion == "MANUAL":
			m.vel = Vector2(float(adj.get("motion_vx", 0.0)), 0)      # moving at the snap: a running start
	_assign_offense()
	_assign_defense()


func _off_role(r: String) -> SimAgent:
	for a in offense:
		if a.role == r:
			return a
	return null


func _assign_offense() -> void:
	var side := float(play.side)
	# Who carries a run.
	if is_run:
		if play.carrier == "QB" and play.routes.get("QB", "") != "read":
			runner = qb
			qb.route = PlayView.route_path(play.routes.get("QB", "sneak"), "QB", qb.pos.x, qb.pos.y, play.side)
		else:
			for a in offense:
				if play.routes.get(a.role, "") == "jet":
					runner = a
			if runner == null:
				runner = _off_role("RB")
		if runner == null:
			runner = qb
	for a in offense:
		var code: String = play.routes.get(a.role, "")
		a.route_code = code
		if a.role == "OL":
			a.task = "run_block" if is_run else "pass_block"
			a.drive = Vector2(side * 0.35, 1).normalized()
			# Power / counter / trap: the backside guard pulls to lead through the hole.
			var rc: String = play.routes.get("RB", "")
			if is_run and rc in ["power", "counter", "trap"] and absf(a.pos.x + 2.0 * side) < 0.6:
				a.pull = true
			if is_run and rc == "oz":
				a.drive = Vector2(side * 0.8, 1).normalized()
			continue
		if a == qb:
			a.task = "qb"
			continue
		if a == runner:
			a.task = "carry_path"
			a.route = PlayView.route_path(code if code in RUN_CODES else "dive", a.role, a.pos.x, a.pos.y, play.side)
			if code == "jet":
				a.route = PlayView.route_path("jet", a.role, view.actors[a.idx].home.x, a.pos.y, play.side)
				a.route[0] = a.pos
			continue
		match code:
			"", "block":
				if is_run:
					a.task = "stalk" if a.role in ["X", "Z", "H", "A"] and absf(a.pos.x) > 7.0 else "run_block"
				else:
					a.task = "pass_block"
				a.drive = Vector2(side * 0.3, 1).normalized()
			"lead":
				a.task = "lead"
			"fake":
				a.task = "fake"
				a.route = PlayView.route_path("fake", a.role, a.pos.x, a.pos.y, play.side)
			_:
				if code in RUN_CODES:
					a.task = "fake"
					a.route = PlayView.route_path(code, a.role, a.pos.x, a.pos.y, play.side)
				else:
					a.task = "route"
					a.route = PlayView.route_path(code, a.role, a.pos.x, a.pos.y, play.side)
					if is_run:
						a.task = "stalk"
	# Hail Mary: everybody gets to the same spot in the end zone.
	if play.concept == "HailMary":
		is_hail = true
		for a in offense:
			if a.task == "route":
				var spot := Vector2(clampf(a.pos.x * 0.25, -9.0, 9.0) + rng.randf_range(-2.0, 2.0), goal_y + rng.randf_range(1.5, 5.0))
				a.route = [a.pos, Vector2(a.pos.x * 0.8, minf(14.0, goal_y - 8.0)), spot]
	# The defense reads run or pass off the backfield action.
	if is_run:
		handoff_t = 0.15 if runner == qb else (0.55 if qb.pos.y < -3.0 else 0.75)
		if play.routes.get("RB", "") == "draw" or (runner == qb and play.routes.get("QB", "") == "qbdraw"):
			handoff_t = 1.15
			pass_sig_t = 0.5     # looks like a pass first
		run_sig_t = handoff_t
	else:
		pass_sig_t = 0.55
		if is_pa:
			run_sig_t = 0.35     # the fake sells run ...
			pass_sig_t = 1.15    # ... until the QB pulls it
	# The quarterback's drop.
	if qb != null and not is_run:
		var deep := 0
		for a in offense:
			if a.task == "route" and a.route.size() >= 2 and (a.route[-1] as Vector2).y >= 18:
				deep = 1
		var base := 1.5 if qb.pos.y <= -3.5 else 5.0
		drop_pt = qb.pos + Vector2(0, -(base + deep * 1.5))
		if is_pa:
			drop_pt = qb.pos + Vector2(0, -(base + 1.0))
		if play.routes.get("QB", "") == "boot":
			drop_pt = Vector2(7.0 * play.side, -5.5)
		if is_screen:
			drop_pt = qb.pos + Vector2(0, -(base + 1.5))
		_build_reads()


## The quarterback's progression: the primary first, then the rest by route depth, the
## checkdown last.
func _build_reads() -> void:
	var rs := offense.filter(func(a): return a.task == "route")
	rs.sort_custom(func(a, b):
		if a.role == play.primary: return true
		if b.role == play.primary: return false
		var da: float = (a.route[-1] as Vector2).y
		var db: float = (b.route[-1] as Vector2).y
		if (a.role == "RB" or a.role == "F") != (b.role == "RB" or b.role == "F"):
			return b.role == "RB" or b.role == "F"
		return da > db if is_pa else da < db)
	# Third / fourth down: the routes that get to the line to gain come first.
	if g.down >= 3 and kind == "SCRIMMAGE":
		var dist := float(g.distance)
		var past := rs.filter(func(r): return (r.route[-1] as Vector2).y + 2.0 >= dist)
		var short := rs.filter(func(r): return (r.route[-1] as Vector2).y + 2.0 < dist)
		rs = past + short
	reads = rs


func _assign_defense() -> void:
	var rush_n: int = call.rushers
	if adj.lb == "WALK_UP":
		rush_n += 1
	if adj.lb == "SPY" or adj.lb == "DROP":
		rush_n = maxi(3, rush_n - 1)
	var dl := defense.filter(func(a): return a.role == "DL")
	for a in dl:
		a.rusher = true
		a.task = "rush"
	var extra := defense.filter(func(a): return a.role == "LB" or a.role == "NB" or (a.role == "S" and adj.db == "SAFETY_DOWN" and a.pos.y < 8))
	extra.sort_custom(func(a, b): return absf(a.pos.x) + a.pos.y * 0.5 < absf(b.pos.x) + b.pos.y * 0.5)
	var need := rush_n - dl.size()
	for a in extra:
		if need <= 0:
			break
		a.rusher = true
		a.blitz = true
		a.task = "rush"
		need -= 1
	_plan_rush(dl)
	var cover := defense.filter(func(a): return not a.rusher)
	if adj.lb == "SPY":
		var spy: SimAgent = null
		for a in cover:
			if a.role == "LB" and (spy == null or absf(a.pos.x) < absf(spy.pos.x)):
				spy = a
		if spy != null:
			spy.task = "spy"
			cover.erase(spy)
	# Deep players: two-high shells use the safeties; three / four deep add the corners
	# (Cover 3 rolls the other safety down to the flat).
	var corners_deep: bool = call.deep >= 3
	cover.sort_custom(func(a, b):
		var ra: int = _deep_rank(a, corners_deep)
		var rb: int = _deep_rank(b, corners_deep)
		return ra < rb if ra != rb else a.pos.y > b.pos.y)
	var deep_n := mini(call.deep, cover.size())
	var deep_spots := _deep_landmarks(deep_n)
	var deep_players := cover.slice(0, deep_n)
	_assign_spots(deep_players, deep_spots, true)
	var rest := cover.slice(deep_n)
	if call.man:
		var eligible := offense.filter(func(a): return a.task == "route" or (a.task == "carry_path" and a != qb) or a.route_code in ["swing", "flat", "wheel", "screen", "texas"])
		eligible.sort_custom(func(a, b): return absf(a.pos.x) > absf(b.pos.x))
		var free := rest.duplicate()
		for e in eligible:
			var best: SimAgent = null
			var bd := INF
			for d in free:
				var dist: float = d.pos.distance_to(e.pos) + (4.0 if d.role in ["DL", "LB"] and absf(e.pos.x) > 9 else 0.0)
				if dist < bd:
					bd = dist
					best = d
			if best != null:
				best.task = "man"
				best.man = e
				free.erase(best)
		# Anyone left over sits in a short zone (robber / lurk).
		var lurk := [Vector2(0, 9), Vector2(-9, 7), Vector2(9, 7)]
		_assign_spots(free, lurk, false)
	else:
		_assign_spots(rest, _under_landmarks(rest.size()), false)


static func _deep_rank(a: SimAgent, corners_deep: bool) -> int:
	match a.role:
		"S": return 1 if corners_deep else 0
		"CB": return 0 if corners_deep else 1
		"NB": return 2
	return 3


func _deep_landmarks(n: int) -> Array:
	var d := 15.0 if call.id != "PREVENT" else 22.0
	# Near the goal line the deep players play the end zone.
	d = minf(d, goal_y + 4.0)
	match n:
		0: return []
		1: return [Vector2(0, d + 2)]
		2: return [Vector2(-12, d), Vector2(12, d)]
		3: return [Vector2(-18, d), Vector2(0, d + 2), Vector2(18, d)]
	var out := [Vector2(-20, d - 2), Vector2(-7, d), Vector2(7, d), Vector2(20, d - 2)]
	for i in range(4, n):
		out.append(Vector2(0, d + 6))
	return out


func _under_landmarks(n: int) -> Array:
	var depth := 9.5 if adj.lb == "DROP" else 7.5
	if call.id == "PREVENT":
		depth = 12.0
	depth = minf(depth, goal_y + 2.0)
	var all := [Vector2(-19, 4.5), Vector2(19, 4.5), Vector2(-9, depth), Vector2(9, depth), Vector2(0, depth + 1.5)]
	if call.id == "TAMPA_2":
		all[4] = Vector2(0, 13)
	if n >= 5:
		return all.slice(0, n) if n <= 5 else all + [Vector2(0, 4)].slice(0, n - 5)
	match n:
		4: return [all[0], all[1], all[2], all[3]]
		3: return [all[0], all[1], all[4]]
		2: return [all[2], all[3]]
		1: return [all[4]]
	return []


## Fake punt / fake field goal: the holder or punter is the quarterback, the kick
## rushers are the defensive line, the wings and gunners run routes.
func setup_fake(v: PlayView, run_it: bool, def_call: DefensiveCall) -> void:
	_from_view(v)
	kind = "SCRIMMAGE"
	for a in agents:
		match a.role:
			"H", "P": a.role = "QB"
			"RU": a.role = "DL"
			"J": a.role = "CB"
			"PR": a.role = "S"
			"PP": a.role = "RB"
	var f: OffFormation = OffensivePlaybook.formations()[0]
	var routes := "W:block G:block RB:lead K:block QB:qbdraw" if run_it else "W:flat G:slant RB:block K:block"
	play = OffPlay.new(f, "Fake", "RUN" if run_it else "PASS", "", "FakeKick", "QB" if run_it else "", "W", 1, routes)
	call = def_call if def_call != null and not def_call.is_special_teams() else DefensiveCall.of("COVER_3")
	is_run = run_it
	qb = _off_role("QB")
	ball_pos = Vector2(0, 0.3)
	_assign_offense()
	_assign_defense()


## Kneel / spike: the snap, then the quarterback goes down or spikes it.
func setup_clock(v: PlayView, kneel: bool) -> void:
	_from_view(v)
	kind = "KNEEL" if kneel else "SPIKE"
	qb = _off_role("QB")
	ball_pos = Vector2(0, 0.3)
	for a in agents:
		a.task = "stand"


func _clock_ball() -> void:
	match ball_state:
		"snap":
			var f := clampf(t / 0.12, 0.0, 1.0)
			ball_pos = Vector2(0, 0.3).lerp(qb.pos, f)
			if f >= 1.0:
				ball_state = "held"
				holder = qb
		"held":
			ball_pos = qb.pos + Vector2(0.4, 0.2)
			if kind == "KNEEL":
				_go(qb, qb.pos + Vector2(0, -1.0), 0.2)
			if t > 0.9:
				if kind == "SPIKE":
					ball_pos = qb.pos + Vector2(0.6, 0.6)
				_whistle(kind.to_lower(), {carrier = qb})


## Zone spots to defenders with the least total running (every combination tried).
func _assign_spots(players: Array, spots: Array, is_deep: bool) -> void:
	var n := mini(spots.size(), players.size())
	# (Lambdas capture numbers by value, so the search keeps its state in a dictionary.)
	var st := {best_cost = INF, best_pick = [], pick = [], used = {}}
	var search := func(self_ref: Callable, i: int, cost: float) -> void:
		if cost >= st.best_cost:
			return
		if i == n:
			st.best_cost = cost
			st.best_pick = st.pick.duplicate()
			return
		for j in players.size():
			if st.used.has(j):
				continue
			st.used[j] = true
			st.pick.append(j)
			self_ref.call(self_ref, i + 1, cost + (players[j] as SimAgent).pos.distance_to(spots[i]))
			st.pick.pop_back()
			st.used.erase(j)
	search.call(search, 0, 0.0)
	var best_pick: Array = st.best_pick
	var taken := {}
	for i in best_pick.size():
		var d: SimAgent = players[best_pick[i]]
		d.task = "zone"
		d.zone = spots[i]
		d.deep = is_deep
		taken[best_pick[i]] = true
	for j in players.size():
		if not taken.has(j):
			var d2: SimAgent = players[j]
			d2.task = "zone"
			d2.zone = d2.pos + Vector2(0, 2)


# ================================================================ run

## Runs the play to the whistle and fills `result`.
func run() -> Dictionary:
	_record()
	var guard := 0
	var limit := MAX_T if kind == "SCRIMMAGE" else MAX_T + 6.0
	while not dead and t < limit and guard < 2500:
		_step()
		_record()
		guard += 1
	if not dead:
		_whistle("time")
	return result


func _record() -> void:
	var p := PackedVector2Array()
	p.resize(agents.size())
	for i in agents.size():
		p[i] = agents[i].pos
	frames.append({t = t, pos = p, ball = ball_pos, h = ball_h, holder = holder.idx if holder != null else -1})


func _event(type: String, data: Dictionary = {}) -> void:
	data.type = type
	data.t = t
	events.append(data)
	# The animation each event shows (action mode).
	var who = data.get("who")
	if who is SimAgent:
		var act: String = {"throw": "throw", "catch": "catch", "interception": "catch", "juke": "juke", "spin": "spin",
				"stiff": "stiff", "hurdle": "hurdle", "dive": "dive", "swat": "swat", "hit": "tackle", "pbu": "swat",
				"drop": "drop", "kick_wind": "kick", "fielded": "catch"}.get(type, "")
		if act != "":
			who.act = act
			who.act_t = t


func _step() -> void:
	t += DT
	_windup_tick()
	for a in agents:
		a.stun = maxf(0.0, a.stun - DT)
		a.shed_cool = maxf(0.0, a.shed_cool - DT)
		a.tackle_cool = maxf(0.0, a.tackle_cool - DT)
		a.jam = maxf(0.0, a.jam - DT)
	match kind:
		"KICKOFF": _kick_ball()
		"PUNT": _punt_ball()
		"FG", "XP": _fg_ball()
		"KNEEL", "SPIKE": _clock_ball()
		_: _scrimmage_ball()
	if dead:
		return
	for a in agents:
		if a.down or a.engaged != null:
			continue
		_think(a)
	_engagements()
	for a in agents:
		if a.engaged == null and not a.down:
			a.pos += a.vel * DT
			# Nobody runs off into the stands, or out the back of an end zone.
			if absf(a.pos.x) > SIDE + 3.0 and a != holder:
				a.pos.x = signf(a.pos.x) * (SIDE + 3.0)
				a.vel.x = 0.0
			if a != holder:
				var back := goal_y + 9.6
				var front := own_goal_y - 9.6
				if a.pos.y > back:
					a.pos.y = back
					a.vel.y = minf(a.vel.y, 0.0)
				elif a.pos.y < front:
					a.pos.y = front
					a.vel.y = maxf(a.vel.y, 0.0)
	_contacts()
	_boundaries()


# ---------------------------------------------------------------- movement helpers

func _steer(a: SimAgent, desired: Vector2, speed_cap: float = 1.0) -> void:
	var cap := a.top * speed_cap
	if a.stun > 0.0:
		cap *= 0.25
	if a.jam > 0.0:
		cap = minf(cap, 1.6)
	if desired.length() > cap:
		desired = desired.normalized() * cap
	var dv := desired - a.vel
	# Cutting: changing direction at speed costs more for less agile players.
	var turn := 1.0
	if a.vel.length() > 3.0 and desired.length() > 0.5:
		var cosang := a.vel.normalized().dot(desired.normalized())
		turn = lerpf(a.cut, 1.0, (cosang + 1.0) / 2.0)
	var max_dv := a.acc * DT * (1.6 if dv.dot(a.vel) < 0 else 1.0) * turn
	if dv.length() > max_dv:
		dv = dv.normalized() * max_dv
	a.vel += dv


func _go(a: SimAgent, p: Vector2, frac: float = 1.0, arrive: bool = true) -> void:
	var d := p - a.pos
	var dist := d.length()
	if dist < 0.05:
		_steer(a, Vector2.ZERO)
		return
	var spd := a.top * frac
	if arrive and dist < 1.5:
		spd *= dist / 1.5
	_steer(a, d / dist * spd)


## Stay with a moving target: match his velocity and close the gap to a spot relative
## to him (coverage, not arriving at a fixed point).
func _shadow(a: SimAgent, spot: Vector2, target_vel: Vector2) -> void:
	_steer(a, target_vel + (spot - a.pos) * 2.5)


func _lag_pos(a: SimAgent, lag: float) -> Vector2:
	var k := frames.size() - 1 - int(lag / DT)
	if k < 0:
		return frames[0].pos[a.idx]
	return frames[k].pos[a.idx]


func _carrier() -> SimAgent:
	return holder if ball_state == "held" else null


func _knows_run(d: SimAgent) -> bool:
	if run_sig_t < 0:
		return false
	if t < run_sig_t + d.read_delay:
		return false
	# Play action: once he sees the pass he stops playing the run.
	if pass_sig_t > run_sig_t and t >= pass_sig_t + d.read_delay * 0.8:
		return false
	return true


func _knows_pass(d: SimAgent) -> bool:
	return pass_sig_t >= 0 and t >= pass_sig_t + d.read_delay * (0.8 if is_pa else 0.5) and not (is_run and handoff_t <= t)


# ================================================================ brains

func _think(a: SimAgent) -> void:
	if live and _claim(a):
		_human_think(a)
		return
	var c := _carrier()
	# Dynamic kickoff: nobody but the kicker and the returners moves until the ball
	# hits the ground or a returner touches it.
	if kind == "KICKOFF" and not kick.get("live", false) and a.role != "K" and a.role != "KR":
		a.vel = Vector2.ZERO
		return
	# The punter / holder with the ball sets up and kicks; he doesn't run with it.
	if c == a and kind in ["PUNT", "FG", "XP"] and a.role in ["P", "H"]:
		_steer(a, Vector2.ZERO)
		return
	# Whoever has the ball runs with it (except a QB still in the pocket).
	if c == a and not (a == qb and a.task == "qb" and not scrambling):
		_carry(a)
		return
	var live_runner: bool = c != null and (c != qb or scrambling or (is_run and runner == qb and t >= handoff_t))
	if live_runner and kind != "KICKOFF" and kind != "PUNT":
		if a.off == c.off:
			# On a designed run the blockers stay on their blocks.
			if is_run and c == runner and a.task in ["run_block", "stalk", "lead", "pass_block"] and t < handoff_t + 2.5:
				_do_task(a)
			else:
				_escort(a, c)
		elif kind == "SCRIMMAGE" and is_run and c == runner and not _knows_run(a) and not a.rusher:
			_do_task(a)      # hasn't read the run yet
		else:
			_pursue(a, c)
		return
	if ball_state == "air" and air.kind == "pass":
		_ball_in_air(a)
		return
	if ball_state == "loose":
		_go(a, ball_pos)
		return
	_do_task(a)


func _do_task(a: SimAgent) -> void:
	match a.task:
		"qb": _qb(a)
		"route": _route(a)
		"pass_block": _pass_block(a)
		"run_block": _run_block(a)
		"stalk": _stalk(a)
		"lead": _lead(a)
		"carry_path": _carry_path(a)
		"fake": _fake(a)
		"rush": _rush(a)
		"man": _man(a)
		"zone": _zone(a)
		"spy": _spy(a)
		"stand": _steer(a, Vector2.ZERO)
		"runup": pass    # the kick/punt code drives his approach
		_:
			_kick_brain(a)


# ---------------------------------------------------------------- offense

func _route(a: SimAgent) -> void:
	if a.route_i >= a.route.size():
		# Route run: settle in a soft spot against zone, keep going on verticals.
		var last: Vector2 = a.route[-1]
		var prev: Vector2 = a.route[-2] if a.route.size() >= 2 else a.pos
		var dirv := (last - prev).normalized()
		if dirv.y > 0.8:
			_steer(a, dirv * a.top)
		else:
			var away := Vector2.ZERO
			var nd := _nearest(a.pos, defense)
			if nd != null and nd.pos.distance_to(a.pos) < 4.0:
				away = (a.pos - nd.pos).normalized() * 2.0
			_steer(a, away + Vector2(0, -0.3))
		return
	var target: Vector2 = a.route[a.route_i]
	var d := target - a.pos
	if d.length() < 0.7:
		a.route_i += 1
		# The cut: good route runners keep more of their speed.
		var rr := a.r("SRR") if target.y < 7 else (a.r("MRR") if target.y < 15 else a.r("DRR"))
		var keep := clampf(0.35 + rr * 0.0055, 0.4, 0.92)
		if a.route_i < a.route.size():
			var nxt: Vector2 = a.route[a.route_i]
			var newdir := (nxt - a.pos).normalized()
			a.vel = newdir * a.vel.length() * keep
		return
	_go(a, target)


func _pass_block(a: SimAgent) -> void:
	# Pick up the most dangerous unblocked rusher near my spot; else help.
	var best: SimAgent = null
	var bd := 5.5 if a.role == "OL" else 7.0
	for d in defense:
		if not d.rusher or d.engaged != null or d.down or d.stunt == "loop" or t < d.ghost_until:
			continue
		var dist: float = d.pos.distance_to(a.pos)
		if dist < bd:
			bd = dist
			best = d
	var q: Vector2 = qb.pos if qb != null else Vector2(0, -5)
	if best != null:
		# Get between him and the quarterback.
		var spot: Vector2 = best.pos + (q - best.pos).normalized() * 0.9
		a.block_target = best
		_go(a, spot)
		return
	var home: Vector2 = view.actors[a.idx].home + Vector2(0, -1.3)
	if is_screen and t > 1.1 and a.role == "OL":
		# Screen: let them go and get out in front.
		var s := _off_role(play.primary)
		home = (s.pos if s != null else Vector2.ZERO) + Vector2(signf(a.pos.x) * 2.0, 4.0)
	_go(a, home, 0.6)


func _run_block(a: SimAgent) -> void:
	if a.pull and t < 0.9:
		_go(a, Vector2(float(play.side) * 2.5, -1.3))
		return
	var best: SimAgent = null
	var bd := 4.5
	for d in defense:
		if d.engaged != null or d.down or d.shed_cool > 0.0:
			continue
		var rel: Vector2 = d.pos - a.pos
		if rel.y < -1.5:
			continue
		var dist: float = rel.length() - rel.dot(a.drive) * 0.3
		if dist < bd:
			bd = dist
			best = d
	if best != null:
		a.block_target = best
		_go(a, best.pos - a.drive * 0.6)
	else:
		_go(a, a.pos + a.drive * 2.0, 0.6)


func _stalk(a: SimAgent) -> void:
	var nd := _nearest(a.pos, defense.filter(func(d): return d.role in ["CB", "NB", "S"] and d.engaged == null))
	if nd != null and nd.pos.distance_to(a.pos) < 9.0:
		a.block_target = nd
		_go(a, nd.pos + (a.pos - nd.pos).normalized() * 0.7, 0.8)
	else:
		_go(a, a.pos + Vector2(0, 2), 0.5)


func _lead(a: SimAgent) -> void:
	var hole := Vector2(float(play.side) * 1.5, 1.0)
	if a.pos.distance_to(hole) > 1.5 and t < 1.2:
		_go(a, hole)
		return
	var lb := _nearest(a.pos, defense.filter(func(d): return d.role in ["LB", "S", "NB"] and d.engaged == null))
	if lb != null:
		a.block_target = lb
		_go(a, lb.pos)
	else:
		_go(a, a.pos + Vector2(0, 2))


func _fake(a: SimAgent) -> void:
	if a.route_i < a.route.size():
		var target: Vector2 = a.route[a.route_i]
		if a.pos.distance_to(target) < 0.7:
			a.route_i += 1
		_go(a, target, 0.75)
	else:
		# After the fake, stay in and block.
		a.task = "pass_block"
		_pass_block(a)


func _carry_path(a: SimAgent) -> void:
	if a.route_i < a.route.size():
		var target: Vector2 = a.route[a.route_i]
		if a.pos.distance_to(target) < 0.8:
			a.route_i += 1
		# Wait for the mesh with the quarterback.
		var frac := 0.55 if t < handoff_t else 1.0
		_go(a, target, frac)
	else:
		_go(a, a.pos + Vector2(0, 3))


## The ball carrier: read the defenders in front of him and pick the best lane.
func _carry(a: SimAgent) -> void:
	var fwd := 1.0 if a.off else -1.0
	# Right after the handoff he follows the play's path for a moment.
	if a == runner and a.task == "carry_path" and a.route_i < a.route.size() and t < handoff_t + 0.6 and a.pos.y < 0.5:
		_carry_path(a)
		return
	var vision := a.r("BCV")
	var best_d := Vector2(0, fwd)
	var best_s := -INF
	var opp := defense if a.off else offense
	for k in 16:
		var ang := TAU * k / 16.0
		var d := Vector2(cos(ang), sin(ang))
		var p := a.pos + d * 2.6
		var s := d.y * fwd * 1.7
		for o in opp:
			if o.down:
				continue
			var op: Vector2 = o.pos + o.vel * 0.3
			var dist := p.distance_to(op)
			if dist > 11.0:
				continue
			var w := 0.35 if o.engaged != null else 1.0
			s -= w * 3.2 / maxf(0.45, dist * dist)
		if absf(p.x) > SIDE - 2.0:
			s -= (absf(p.x) - (SIDE - 2.0)) * 1.4
		if a.vel.length() > 1.0:
			s += d.dot(a.vel.normalized()) * 0.45
		s += rng.randf_range(-1.0, 1.0) * (100 - vision) * 0.006
		if s > best_s:
			best_s = s
			best_d = d
	_steer(a, best_d * a.top)


## Teammates of the ball carrier block for him.
func _escort(a: SimAgent, c: SimAgent) -> void:
	if a == c:
		return
	var opp := defense if a.off else offense
	var fwd := 1.0 if c.off else -1.0
	var best: SimAgent = null
	var bd := 5.0
	for o in opp:
		if o.engaged != null or o.down:
			continue
		var dist: float = o.pos.distance_to(c.pos)
		var mine: float = o.pos.distance_to(a.pos)
		# Only someone in front of the ball carrier, between him and the blocker's side.
		if (o.pos.y - c.pos.y) * fwd < -1.0:
			continue
		if mine < bd and dist < 10.0:
			bd = mine
			best = o
	if best != null:
		a.block_target = best
		a.task = "escort"
		_go(a, best.pos + (c.pos - best.pos).normalized() * 0.6)
	else:
		_go(a, c.pos + Vector2(0, 3.0 * (1.0 if c.off else -1.0)), 0.7)


# ---------------------------------------------------------------- quarterback

func _qb(a: SimAgent) -> void:
	if not windup.is_empty() and windup.qb == a:
		_steer(a, a.vel * 0.3)             # set his feet and let it go
		return
	if is_run:
		# Hand off (or keep on the read option / sneak / QB draw).
		if a == runner:
			if t >= handoff_t:
				a.task = "carry_path"     # QB sneak / draw: he's the ball carrier now
				run_sig_t = minf(run_sig_t, t) if run_sig_t >= 0 else t
			else:
				_go(a, a.pos + Vector2(0, -1.0), 0.3)
			return
		if runner != null:
			var mesh: Vector2 = runner.pos.lerp(a.pos, 0.5)
			if t < handoff_t:
				_go(a, mesh, 0.7)
			else:
				_go(a, a.pos + Vector2(-float(play.side) * 2.0, -2.0), 0.6)   # carry out the fake
		return
	if holder != a:
		_go(a, a.pos, 0.3)
		return
	# Drop back (with the run fake first on play action).
	if is_pa and t < 0.55:
		var rb := _off_role("RB")
		_go(a, (rb.pos if rb != null else a.pos).lerp(a.pos, 0.5), 0.6)
		return
	if a.pos.distance_to(drop_pt) > 0.4 and drop_t == 0.0:
		_go(a, drop_pt, 0.85)
		return
	if drop_t == 0.0:
		drop_t = t
		read_start = t
		read_noise = _read_noise(a)
	# Set his feet at the top of the drop before the first throw.
	if t - drop_t < 0.3 and _pressure(a) < 0.6:
		_steer(a, Vector2.ZERO)
		return
	_pocket(a)


func _read_noise(a: SimAgent) -> float:
	return rng.randfn(0.0, clampf((100 - a.r("AWR")) * 0.04, 0.25, 1.8))


## In the pocket: feel pressure, go through the reads, throw / scramble / throw it away.
func _pocket(a: SimAgent) -> void:
	var press := _pressure(a)
	# Slide away from the nearest free rusher, or step up.
	var threat := _nearest(a.pos, defense.filter(func(d): return d.rusher and d.engaged == null and not d.down))
	var move := Vector2.ZERO
	if threat != null and threat.pos.distance_to(a.pos) < 4.0:
		move = (a.pos - threat.pos).normalized() * 2.5
		move.y = maxf(move.y, -1.0) + 0.6
	_steer(a, move)
	if is_screen:
		var s := _off_role(play.primary)
		if t > 1.25 and s != null:
			_throw(a, s, press)
		return
	if is_hail:
		_heave(a, press)
		return
	if reads.is_empty():
		_give_up(a, press)
		return
	# The pocket is caving and there's room to run: take off (athletic QBs sooner).
	if press > 0.55 and t - drop_t > 0.8 and not scrambling:
		var ahead := _nearest(a.pos + Vector2(0, 5), defense.filter(func(d): return not d.down and d.engaged == null))
		var room: float = ahead.pos.distance_to(a.pos + Vector2(0, 5)) if ahead != null else 10.0
		var legs := clampf((a.r("SPD") - 65) * 0.012, 0.0, 0.35)
		if room > 4.0 and rng.randf() < legs * 0.25:
			scrambling = true
			run_sig_t = t
			_event("scramble", {who = a})
			return
	if t - drop_t > 3.8:
		# Held it too long: get rid of it.
		var away := Vector2(signf(a.pos.x + 0.01) * (SIDE + 4.0), a.pos.y + 12.0)
		_throw_to_point(a, null, away, 0.0)
		_event("throwaway", {who = a})
		return
	var hold := clampf(0.75 - (a.r("AWR") - 60) * 0.008, 0.4, 0.95)
	var thresh := maxf(-0.3, 0.9 - (t - drop_t) * 0.7 - press * 1.4)
	# Hot: a free rusher is coming, get it out to whoever is open now.
	if press > 0.55:
		var hot: SimAgent = null
		var ho := -INF
		for r in reads:
			var o := _openness(a, r) - _sticks_penalty(r, 0.0) * 0.4
			if o > ho:
				ho = o
				hot = r
		if hot != null and ho + read_noise * 0.5 >= thresh:
			_throw(a, hot, press)
			return
	# A man running free gets noticed even when he isn't the read (sooner by a smart QB).
	if t - drop_t > 0.25:
		for r in reads:
			if r == reads[read_i] or r.route_i < mini(2, r.route.size()):
				continue
			if _openness(a, r) >= 3.0 + _sticks_penalty(r, press) and rng.randf() < clampf(0.06 + (a.r("AWR") - 60) * 0.005, 0.03, 0.25):
				_throw(a, r, press)
				return
	# Read the current progression receiver.
	var target: SimAgent = reads[read_i]
	var ready := target.route_i >= mini(2, target.route.size()) or t > 2.4
	if ready:
		var open := _openness(a, target)
		if open + read_noise >= thresh + _sticks_penalty(target, press):
			_throw(a, target, press)
			return
	if t - read_start > hold or (ready and press > 0.8):
		read_i += 1
		read_start = t
		read_noise = _read_noise(a)
		if read_i >= reads.size():
			# Nobody open: the best of them if it's at all reasonable, else bail out.
			var best: SimAgent = null
			var bo := -INF
			for r in reads:
				var o := _openness(a, r) - _sticks_penalty(r, press) * 0.6
				if o > bo:
					bo = o
					best = r
			if best != null and bo + read_noise >= 0.4 - press * 0.8:
				_throw(a, best, press)
				return
			read_i = 0
			_give_up(a, press)


## Hail Mary: let them get down there, then put it up for grabs in the end zone.
func _heave(a: SimAgent, press: float) -> void:
	var deep_y := 0.0
	var xs := 0.0
	var n := 0
	for r in reads:
		deep_y += r.pos.y
		xs += r.pos.x
		n += 1
	if n == 0:
		return
	deep_y /= n
	if not (deep_y > goal_y - 14.0 or press > 0.6 or t - drop_t > 2.6):
		return
	var spot := Vector2(clampf(xs / n, -10.0, 10.0), goal_y + 3.0)
	# How far he can put it up there (a little more than his normal range: it's a heave).
	var reach := _max_throw(a) * 1.15
	var d := spot - a.pos
	if d.length() > reach:
		spot = a.pos + d.normalized() * reach
	spot += Vector2(rng.randfn(0.0, 3.0), rng.randfn(0.0, 2.5))
	var best: SimAgent = null
	var bd := INF
	for r in reads:
		var dist: float = r.pos.distance_to(spot)
		if dist < bd:
			bd = dist
			best = r
	_throw_to_point(a, best, spot, press)


## On third / fourth down, a throw that can't reach the line to gain needs to be a lot
## more open to be worth it (until the pressure or the clock says take what's there).
func _sticks_penalty(r: SimAgent, press: float) -> float:
	if kind != "SCRIMMAGE" or g.down < 3 or press > 0.6 or t - drop_t > 2.2:
		return 0.0
	var route_end: float = (r.route[-1] as Vector2).y if r.route.size() > 0 else r.pos.y
	var reach := maxf(route_end, r.pos.y) + 3.0     # a little YAC
	return 1.6 if reach < float(g.distance) else 0.0


## Pressure 0..1: how close the nearest rusher is.
func _pressure(a: SimAgent) -> float:
	var p := 0.0
	for d in defense:
		if not d.rusher or d.down:
			continue
		var dist: float = d.pos.distance_to(a.pos)
		var w := 0.55 if d.engaged != null else 1.0
		p = maxf(p, clampf((4.0 - dist) / 3.2, 0.0, 1.0) * w)
	return p


## No good throw: scramble if there's room, throw it away if he can, else keep holding.
func _give_up(a: SimAgent, press: float) -> void:
	if press < 0.5 and t < 4.0:
		return
	var lane := _nearest(a.pos + Vector2(0, 4), defense.filter(func(d): return not d.down))
	var room: float = lane.pos.distance_to(a.pos + Vector2(0, 4)) if lane != null else 10.0
	if room > 3.5 and (a.r("SPD") > 72 or press > 0.8):
		scrambling = true
		run_sig_t = t
		_event("scramble", {who = a})
		return
	if press > 0.8 and rng.randf() < 0.004 * a.r("AWR") / 10.0:
		var away := Vector2(signf(a.pos.x + 0.01) * (SIDE + 4.0), a.pos.y + 12.0)
		_throw_to_point(a, null, away, 0.0)
		_event("throwaway", {who = a})


## How many yards of room the receiver will have when the ball gets there, minus the
## risk of a defender sitting in the throwing lane.
func _openness(q: SimAgent, r: SimAgent) -> float:
	var est := _catch_point(q, r)
	var tt: float = est[1]
	var pt: Vector2 = est[0]
	if q.pos.distance_to(pt) > _max_throw(q):
		return -9.0
	# Deep windows close fast and the ball hangs: he wants more room the farther it goes.
	var best := INF - 1.0
	for d in defense:
		if d.down:
			continue
		var react := 0.15 if d.task == "man" and d.man == r else 0.3
		var reach: float = d.top * 0.8 * maxf(0.0, tt - react) + 0.8
		var margin: float = d.pos.distance_to(pt) - reach
		# A defender already running with him will be right there too.
		var ahead: Vector2 = d.pos + d.vel * tt
		margin = minf(margin, ahead.distance_to(pt) - 1.2 - maxf(0.0, d.top - d.vel.length()) * tt * 0.3)
		best = minf(best, margin)
		# Lane: a defender close to the line of the throw, short of the receiver.
		var seg := pt - q.pos
		var u: float = clampf((d.pos - q.pos).dot(seg) / maxf(0.01, seg.length_squared()), 0.0, 1.0)
		if u > 0.15 and u < 0.85:
			var lane: float = d.pos.distance_to(q.pos + seg * u)
			if lane < 1.1:
				best = minf(best, lane - 0.9)
	return best - maxf(0.0, pt.y - 10.0) * 0.085


## Where to put the ball for this receiver and how long it will take to get there.
func _catch_point(q: SimAgent, r: SimAgent) -> Array:
	var pt := r.pos
	var tt := 0.5
	for i in 3:
		tt = minf(_flight_time(q, q.pos.distance_to(pt)), 2.6)
		pt = r.pos + r.vel * tt
	pt.x = clampf(pt.x, -SIDE + 1.0, SIDE - 1.0)
	return [pt, tt]


## Seconds for a pass to travel `dist` yards (deep balls are lofted).
func _flight_time(q: SimAgent, dist: float) -> float:
	var spd := 18.0 + q.r("THP") * 0.1
	return dist / spd * (1.0 + clampf((dist - 15.0) / 50.0, 0.0, 0.35))


## How far he can throw it (air yards from where he stands).
func _max_throw(q: SimAgent) -> float:
	return 42.0 + q.r("THP") * 0.2


## Starting a throw: the QB sets and cocks the ball (a short windup), and it's released when
## that's done (aimed then, so the receiver's last few steps count). A sack in the middle of
## it takes the throw away.
var windup := {}


func _throw(q: SimAgent, r: SimAgent, press: float) -> void:
	_begin_throw(q, {mode = "read", r = r, press = press})


func _throw_to_point(q: SimAgent, r: SimAgent, pt: Vector2, press: float) -> void:
	_begin_throw(q, {mode = "point", r = r, pt = pt, press = press})


func _begin_throw(q: SimAgent, w: Dictionary) -> void:
	if not windup.is_empty() or ball_state != "held" or holder != q:
		return
	var quick := clampf(0.19 - (q.r("THP") - 75) * 0.002, 0.13, 0.24)
	if w.press > 0.6:
		quick = minf(quick, 0.1 + (1.0 - w.press) * 0.15)   # hurried: he just flicks it
	if w.mode == "point" and w.r == null:
		quick = 0.15                          # just getting rid of it
	w.qb = q
	w.speed = _throw_speed
	w.lead = _lead_pass
	w.release = t + quick
	w.start = t
	windup = w
	var aim: Vector2 = w.pt if w.has("pt") else (w.r.pos if w.r != null else q.pos + Vector2(0, 10))
	_event("windup", {who = q, to = aim, len = quick})


## The windup is over: let it go (or not, if he got hit / lost it).
func _windup_tick() -> void:
	if windup.is_empty() or t < windup.release:
		return
	var w := windup
	windup = {}
	var q: SimAgent = w.qb
	if dead or holder != q or ball_state != "held" or q.down:
		return
	var keep_speed := _throw_speed
	var keep_lead := _lead_pass
	_throw_speed = w.speed
	_lead_pass = w.lead
	if w.mode == "read" and w.r != null:
		_throw_now(q, w.r, w.press)
	else:
		_release(q, w.r, w.pt, w.press)
	_throw_speed = keep_speed
	_lead_pass = keep_lead


func _throw_now(q: SimAgent, r: SimAgent, press: float) -> void:
	var est := _catch_point(q, r)
	var pt: Vector2 = est[0]
	var dist := q.pos.distance_to(pt)
	var acc_r := q.r("SAC") if dist < 10 else (q.r("MAC") if dist < 20 else q.r("DAC"))
	# Placement error grows with distance: a 45-yard throw is never as precise as a 5-yard one.
	var sigma := 0.3 + dist * (0.022 + (100 - acc_r) * 0.0014) + press * (1.0 - q.r("TUP") / 200.0) * 0.9
	if q.vel.length() > 2.5:
		sigma += (100 - q.r("TOR")) * 0.012
	var miss := Vector2(rng.randfn(0.0, sigma), rng.randfn(0.0, sigma))
	_last_open = _openness(q, r)
	_release(q, r, pt + miss + _lead_pass, press)


var _last_open := 0.0


func _release(q: SimAgent, r: SimAgent, pt: Vector2, press: float) -> void:
	var dist := q.pos.distance_to(pt)
	var tt := _flight_time(q, dist) * (1.1 if is_hail else 1.0) * _throw_speed
	# Out of his throwing hand: up by his ear, a little to his right.
	var dirv := (pt - q.pos).normalized() if dist > 0.1 else Vector2(0, 1)
	var hand := q.pos + Vector2(dirv.y, -dirv.x) * 0.3
	air = {from = hand, to = pt, t0 = t, t1 = t + maxf(0.25, tt), kind = "pass", target = r, passer = q, press = press, lob = _throw_speed > 1.05}
	# Where it gets to him: bullets at the chest, touch passes and deep balls dropping in over
	# the shoulder; pressure and a shaky arm spray it high or low.
	var acc_r: float = (q.r("SAC") + q.r("MAC") + q.r("DAC")) / 3.0 if q.player != null else 70.0
	var h1 := 1.95 if (air.lob or dist > 20.0) else 1.55
	h1 += rng.randf_range(-0.6, 0.8) * (0.45 + press * 0.8 + maxf(0.0, 85.0 - acc_r) * 0.015)
	air.h0 = 2.7
	air.h1 = clampf(h1, 0.4, 2.9)
	ball_state = "air"
	holder = null
	pass_sig_t = minf(pass_sig_t, t) if pass_sig_t >= 0 else t
	for d in defense:
		d.ball_react = t + clampf(0.15 + (100 - d.r("PRC")) * 0.007 + (0.1 if d.task == "man" else 0.0), 0.15, 0.6)
	if r != null:
		_event("throw", {who = q, to = r, air = pt.y, press = press, open = _last_open, read = read_i})


# ---------------------------------------------------------------- defense

func _rush(a: SimAgent) -> void:
	var q0: Vector2 = qb.pos if qb != null else Vector2(0, -6)
	if t < a.slip_until:
		_go(a, a.slip_pt, 1.0, false)          # getting around the blocker he just beat
		return
	# A stunt is a called path: they run it before reading anything (a run catches them
	# going the wrong way; they peel off a beat late).
	if a.stunt != "" and is_run and t > 0.45 + a.read_delay:
		a.stunt = ""
	if a.stunt == "crash":
		if t < 0.7 and a.engaged == null:
			_go(a, a.stunt_pt)
			return
		a.stunt = ""
	elif a.stunt == "loop":
		if t < 0.28:
			_go(a, a.pos + Vector2(0, -1.0), 0.45)        # jab step: sell the rush
			return
		if a.pos.distance_to(a.stunt_pt) > 0.8 and t < 1.6:
			_go(a, a.stunt_pt)
			return
		a.stunt = ""
		# The loop is done: the line has to see him and pass him off.
		# (The E-T loop around the edge is the one a tackle sees coming; the T-E's inside loop
		# hides behind the crash.)
		a.ghost_until = t + _pass_off_delay() * {"TE": 1.6, "ET": 1.3, "TWIST": 2.1}.get(adj.get("stunt", ""), 1.0)
	if _knows_run(a) or (scrambling and qb != null):
		var c := _carrier()
		if c != null:
			_pursue(a, c)
			return
		if runner != null:
			_pursue(a, runner)
			return
	var q: Vector2 = qb.pos if qb != null else Vector2(0, -6)
	var lane := q
	match adj.dl:
		"SPREAD": lane = q + Vector2(signf(a.pos.x) * 2.5, 0.5)
		"PINCH": lane = q + Vector2(signf(a.pos.x) * 0.3, 0)
		_: lane = q + Vector2(signf(a.pos.x) * (1.4 if absf(a.pos.x) > 3 else 0.3), 0)
	if adj.dl == "SLANT" and t < 0.5:
		lane = a.pos + Vector2(signf(view._strong_side()) * 2.0, -1.0)
	# Speed rush: an edge rusher bends around the tackle, then turns the corner at the QB.
	if a.speed_arc and a.pos.y > q0.y + 1.5:
		var sx := signf(a.pos.x)
		lane = Vector2(sx * maxf(absf(q0.x) + 2.6, absf(a.pos.x) * 0.9), q0.y + 0.6)
	_go(a, lane)


func _man(a: SimAgent) -> void:
	var m := a.man
	if m == null or m.down:
		_zone(a)
		return
	if _knows_run(a) and not _knows_pass(a):
		var c := _carrier()
		if c != null and c.pos.distance_to(a.pos) < 12.0:
			_pursue(a, c)
			return
	# Press: jam him at the line.
	if adj.db == "PRESS" and t < 0.15 and a.pos.distance_to(m.pos) < 2.5 and m.jam <= 0.0:
		var win := m.r("RLS") - a.r("PRS") + rng.randf_range(-12.0, 12.0)
		if win < 0:
			m.jam = clampf(0.4 - win * 0.015, 0.25, 1.0)
		else:
			a.stun = clampf(win * 0.012, 0.1, 0.6)
	# Trail him with a reaction lag: his route running vs my coverage.
	var rr := (m.r("SRR") + m.r("MRR") + m.r("DRR")) / 3.0
	var lag := clampf(0.05 + (rr - a.r("MCV")) * 0.006 + maxf(0.0, m.top - a.top) * 0.03, 0.02, 0.45)
	var seen := _lag_pos(m, lag)
	var seen_vel := (seen - _lag_pos(m, lag + 0.1)) / 0.1
	var deep := m.vel.y > 3.0
	var cushion := 1.0 if deep else 0.4
	if t < 0.6 and adj.db == "BAIL":
		cushion = 4.0
	var inside := -signf(seen.x) * 0.6
	# Going deep: don't give up the touchdown. Match his depth and stay on top (only
	# the sideways mirroring lags); if he's behind me already, sprint to recover.
	if m.vel.y > 4.0 and m.pos.y > 5.0:
		var top_spot := Vector2(seen.x + inside * 0.5, m.pos.y + 1.2)
		if a.pos.y < m.pos.y - 1.0:
			_go(a, top_spot + Vector2(0, 2.0), 1.0, false)
		else:
			_shadow(a, top_spot, Vector2(seen_vel.x, m.vel.y))
		return
	_shadow(a, seen + Vector2(inside, cushion), seen_vel)


func _zone(a: SimAgent) -> void:
	if _knows_run(a) and not _knows_pass(a):
		var c := _carrier()
		var tgt: SimAgent = c if c != null else runner
		if tgt != null and (not a.deep or tgt.pos.y > 2.0):
			_pursue(a, tgt)
			return
	# Read the backfield before dropping: linebackers step and mirror the ball,
	# safeties backpedal under control, until they see pass.
	if not _knows_pass(a) and kind == "SCRIMMAGE":
		if a.deep:
			# Deep players keep their cushion no matter what the backfield shows.
			var deepest := -INF
			for o in offense:
				if (o.task == "route" or o.task == "fake") and absf(o.pos.x - a.pos.x) < 14.0:
					deepest = maxf(deepest, o.pos.y + maxf(0.0, o.vel.y) * 0.4)
			var want := maxf(a.pos.y, deepest + 5.0)
			_go(a, Vector2(a.pos.x, want), 0.8 if want > a.pos.y + 0.5 else 0.3, false)
		else:
			_go(a, Vector2(a.pos.x + (ball_pos.x - a.pos.x) * 0.2, a.pos.y - 0.2), 0.45)
		return
	var spot := a.zone
	var radius := 8.0
	var threat: SimAgent = null
	var td := INF
	for o in offense:
		if o.task != "route" and o.task != "carry_path":
			continue
		var score: float
		if a.deep:
			# Deep zone: anyone in my third / half who is getting deep. Stay over the top.
			var half := 27.0 / maxf(1.0, float(call.deep)) + 4.0
			if absf(o.pos.x - a.zone.x) > half or o.pos.y < a.zone.y - 8.0:
				continue
			# Help on whoever is deepest AND winning: a receiver running free from his
			# man is the one who scores.
			var free_by := INF
			for d2 in defense:
				if d2 != a and not d2.down:
					free_by = minf(free_by, d2.pos.distance_to(o.pos))
			score = -o.pos.y - minf(free_by, 8.0) * 2.0 + absf(o.pos.x - a.pos.x) * 0.2
		else:
			score = o.pos.distance_to(a.zone)
			if score > radius:
				continue
		if score < td:
			td = score
			threat = o
	if threat != null:
		if a.deep:
			spot = Vector2(lerpf(a.zone.x, threat.pos.x, 0.7), minf(goal_y + 8.0, maxf(a.zone.y - 4.0, threat.pos.y + 3.0 + threat.vel.y * 0.3)))
			if threat.vel.y > 4.0 and a.pos.distance_to(spot) < 6.0:
				_shadow(a, spot, Vector2(0, threat.vel.y))
				return
			_go(a, spot, 1.0, false)
			return
		else:
			# Match him while he's in my area: underneath him, between him and the QB.
			var q: Vector2 = qb.pos if qb != null else Vector2(0, -6)
			spot = threat.pos + (q - threat.pos).normalized() * 0.9
			var eyes := _qb_eyes_on()
			if eyes != null and eyes != threat and eyes.pos.distance_to(a.zone) < radius + 4.0:
				# He's staring at the other guy: jump that throwing lane (play recognition
				# vs how well the quarterback looks him off).
				var bite := clampf((a.r("PRC") - 55) * 0.012 - (qb.r("AWR") - 75) * 0.008, 0.0, 0.55)
				spot = spot.lerp(eyes.pos + (q - eyes.pos).normalized() * 2.5, bite)
				_go(a, spot)
				return
			if threat.pos.distance_to(a.zone) < radius:
				_shadow(a, spot, threat.vel * 0.85)
				return
	# Nobody in my area: sink under the deepest route on my side instead of standing still.
	if threat == null and not a.deep:
		var vert: SimAgent = null
		for o in offense:
			if o.task == "route" and absf(o.pos.x - a.zone.x) < 20.0 and o.pos.y > a.pos.y + 4.0:
				if vert == null or o.pos.y > vert.pos.y:
					vert = o
		if vert != null:
			var sink_max := 40.0 if (call.id == "PREVENT" or is_hail) else 14.0
			spot = Vector2(lerpf(a.zone.x, vert.pos.x, 0.5), minf(minf(vert.pos.y - 4.0, a.zone.y + sink_max), goal_y + 6.0))
	# Play action: the fake pulls the second level forward for a moment.
	if _knows_run(a) and not a.deep:
		spot = a.pos + Vector2(0, -1.5)
	_go(a, spot)


## The receiver the quarterback is looking at right now (his current read), or null.
func _qb_eyes_on() -> SimAgent:
	if is_run or qb == null or holder != qb or drop_t == 0.0 or reads.is_empty():
		return null
	return reads[mini(read_i, reads.size() - 1)]


func _spy(a: SimAgent) -> void:
	if qb == null:
		return
	if scrambling or _carrier() != qb and _carrier() != null:
		var c := _carrier()
		if c != null:
			_pursue(a, c)
			return
	_go(a, Vector2(qb.pos.x, maxf(4.5, a.pos.y - 0.5)), 0.7)


## Take an angle: run at full speed to where the ball carrier will be.
func _pursue(a: SimAgent, c: SimAgent) -> void:
	var aim := c.pos
	var tt := 0.0
	for i in 3:
		tt = clampf(a.pos.distance_to(aim) / maxf(1.0, a.top), 0.0, 1.6)
		aim = c.pos + c.vel * tt * 0.85
	if a.pos.distance_to(c.pos) < 2.5:
		aim = c.pos + c.vel * 0.15
	else:
		# Keep leverage: attack the spot just ahead of him, between him and the goal line.
		var fwd := 1.0 if c.off else -1.0
		aim.y += fwd * clampf(a.pos.distance_to(c.pos) * 0.12, 0.0, 2.5)
	_go(a, aim, 1.0, false)


## While the pass is in the air: the target and nearby defenders go get it.
func _ball_in_air(a: SimAgent) -> void:
	var to: Vector2 = air.to
	if air.kind != "pass":
		_kick_brain(a)
		return
	if is_hail and a.off and a.task == "route":
		_go(a, to + Vector2(rng.randf_range(-0.5, 0.5), 0), 1.0, false)
		return
	if a == air.target:
		var remaining: float = air.t1 - t
		var need := a.pos.distance_to(to)
		var frac := clampf(need / maxf(0.1, remaining * a.top), 0.3, 1.0)
		_go(a, to, frac)
		return
	if not a.off and t >= a.ball_react:
		# Rally to the ball: whoever can get there, and everyone nearby to tackle.
		if a.pos.distance_to(to) < maxf(15.0, (air.t1 - t) * a.top * 1.4):
			_go(a, to, 1.0, a.pos.distance_to(to) < a.top * (air.t1 - t + 0.35) + 1.0)
			return
	match a.task:
		"route": _route(a)
		"man": _man(a)
		"zone": _zone(a)
		"rush": _go(a, to, 0.6)
		_: _steer(a, a.vel * 0.9)


# ================================================================ engagements & contact

## Blocks: a blocker who reaches his man engages him; then it's strength against strength.
func _engagements() -> void:
	var c := _carrier()
	_pass_off()
	for b in agents:
		if b.engaged != null or b.down or b.stun > 0.0:
			continue
		if not (b.task in ["pass_block", "run_block", "stalk", "lead", "escort", "kblock"]):
			continue
		var d: SimAgent = b.block_target
		if d == null or d.engaged != null or d.down or d == c or d.shed_cool > 0.0:
			continue
		if b.task == "pass_block" and (d.stunt == "loop" or t < d.ghost_until):
			continue        # the stunt: nobody's passed him off yet
		if d.off == b.off or b.pos.distance_to(d.pos) > 1.15:
			continue
		if is_screen and t > 1.1 and b.task == "pass_block":
			continue
		if b.task == "escort" and t - _carry_t < 0.6:
			continue       # takes a moment to turn and find someone to block
		b.engaged = d
		d.engaged = b
		b.vel = Vector2.ZERO
		d.vel = Vector2.ZERO
	for b in agents:
		if b.engaged != null and _is_blocker(b) and not _is_blocker(b.engaged):
			_resolve_block(b, b.engaged, c)


## Picking up a stunt the right way: once the line sees the looper, the man on the crasher
## hands him to a free teammate inside and takes the looper himself.
func _pass_off() -> void:
	if is_run or adj.get("stunt", "NONE") == "NONE":
		return
	for lp in defense:
		if lp.stunt_was != "loop" or lp.passed_off or lp.stunt == "loop" or t < lp.ghost_until or lp.engaged != null or lp.down:
			continue
		lp.passed_off = true
		for b in offense:
			var d: SimAgent = b.engaged
			if b.task != "pass_block" or d == null or d.stunt_was != "crash" or b.pos.distance_to(lp.pos) > 4.0:
				continue
			var free: SimAgent = null
			var fd := 2.6
			for f in offense:
				if f != b and f.task == "pass_block" and f.engaged == null and f.stun <= 0.0 and f.pos.distance_to(d.pos) < fd:
					fd = f.pos.distance_to(d.pos)
					free = f
			if free == null:
				continue
			free.engaged = d
			free.block_target = d
			d.engaged = free
			b.engaged = null
			b.block_target = lp
			break


func _is_blocker(a: SimAgent) -> bool:
	return a.task in ["pass_block", "run_block", "stalk", "lead", "escort", "kblock"]


func _resolve_block(b: SimAgent, d: SimAgent, c: SimAgent) -> void:
	var pass_pro := b.task == "pass_block"
	var target: Vector2
	if c != null and c != qb:
		target = c.pos
	elif qb != null:
		target = qb.pos
	else:
		target = b.pos - Vector2(0, 3)
	var help := 0
	for o in agents:
		if o != b and o.off == b.off and o.engaged == null and _is_blocker(o) and o.pos.distance_to(d.pos) < 1.4:
			help += 1
	var hazard: float
	var move: Vector2
	if pass_pro:
		var rush := d.player.pass_rush() if d.player != null else 60.0
		var pbk := b.player.pass_block() if b.player != null else 60.0
		var push := clampf(0.55 + (rush - pbk) * 0.045, 0.05, 2.2) / (1.0 + help)
		if t < d.bull_until:
			push = maxf(push, 1.0) * 2.6 / (1.0 + help * 0.5)      # bull rush: walking him back into the QB
		move = (target - d.pos).normalized() * push
		# Most wins come from moves now (see _rush_moves); this is the slow grind.
		hazard = clampf(0.035 + (rush - pbk) * 0.006, 0.008, 0.3) / (1.0 + help * 1.5)
		if d.rusher and not is_run and _rush_moves(b, d, help):
			return
	else:
		var stop := d.player.run_stop() if d.player != null else 60.0
		var rbk := b.player.run_block() if b.player != null else 60.0
		if b.task == "stalk" or b.task == "escort":
			rbk = (b.r("RBK") + b.r("STR")) / 2.0 - 8.0 if b.player != null else 45.0
		var drive := clampf(0.35 + (rbk - stop) * 0.04, -1.2, 1.5)
		move = b.drive * drive if b.task == "run_block" else (d.pos - b.pos).normalized() * drive * 0.6
		hazard = clampf(0.32 + (d.r("BSH") - rbk) * 0.025, 0.05, 1.5) / (1.0 + help * 1.5)
		if b.task == "escort":
			hazard += 0.8      # an open-field block doesn't hold long
		elif b.task == "kblock" and (kind == "KICKOFF" or ball_state == "air" or _carrier() != null and _carrier().role in ["KR", "PR"]):
			hazard += 0.45     # return blocks don't hold for long
		elif b.task == "kblock":
			hazard *= 0.25     # punt / kick protection holds until the ball is away
		if c != null and c.pos.distance_to(d.pos) < 2.6:
			hazard *= 3.0     # he gets off the block to make the play
		# Once the ball is past him, he comes off the block and chases.
		if c != null and c != qb and (c.pos.y - d.pos.y) * (1.0 if c.off else -1.0) > 2.0:
			hazard *= 5.0
	b.pos += move * DT
	d.pos += move * DT
	# Keep them face to face.
	var sep := d.pos - b.pos
	if sep.length() > 1.0:
		b.pos += sep.normalized() * (sep.length() - 1.0)
	if rng.randf() < hazard * DT:
		b.engaged = null
		d.engaged = null
		b.stun = 0.35
		d.shed_cool = 0.9
		b.block_target = null
		if pass_pro:
			_event("beat", {who = d, blocker = b})


# ---------------------------------------------------------------- pass rush moves

## Moves: power ones beat a blocker's PBP (power pass blocking) with PMV, finesse ones beat PBF
## with FMV. [kind, windup (s), base chance, what a win does].
const RUSH_MOVES := {
	"bull": ["power", 0.35, 0.36, "drive"],
	"long_arm": ["power", 0.3, 0.34, "drive"],
	"club": ["power", 0.25, 0.3, "shed"],
	"rip": ["power", 0.25, 0.3, "shed"],
	"swim": ["finesse", 0.25, 0.32, "shed"],
	"spin": ["finesse", 0.4, 0.34, "spin"],
	"chop": ["finesse", 0.2, 0.28, "shed"],
	"cross_chop": ["finesse", 0.25, 0.31, "shed"],
}
const RUSH_NAMES := {"bull": "BULL RUSH", "long_arm": "LONG ARM", "club": "CLUB", "rip": "RIP",
		"swim": "SWIM", "spin": "SPIN", "chop": "CHOP", "cross_chop": "CROSS CHOP"}
const POWER_MOVES := ["bull", "long_arm", "club", "rip"]
const FINESSE_MOVES := ["swim", "spin", "chop", "cross_chop"]


## Each rusher's plan for the down: a main move from his strength, a counter from the other
## bag; fast edge rushers get the speed arc. Then the called stunt.
func _plan_rush(dl: Array) -> void:
	for a in defense:
		if not a.rusher:
			continue
		var pmv: int = a.r("PMV")
		var fmv: int = a.r("FMV")
		var main_bag: Array = POWER_MOVES if pmv + rng.randf_range(-8, 8) >= fmv else FINESSE_MOVES
		var other: Array = FINESSE_MOVES if main_bag == POWER_MOVES else POWER_MOVES
		a.rush_plan = [main_bag[rng.randi_range(0, main_bag.size() - 1)], other[rng.randi_range(0, other.size() - 1)]]
		a.rush_next = rng.randf_range(0.9, 1.4)         # hand fighting before the first real move
		a.speed_arc = a.role == "DL" and absf(a.pos.x) > 3.4 and a.r("SPD") >= 74 and rng.randf() < 0.7
	var st: String = adj.get("stunt", "NONE")
	for e in stunt_plan(dl.map(func(a): return a.pos), st):
		var a: SimAgent = dl[e[0]]
		a.stunt = e[1]
		a.stunt_was = e[1]
		a.stunt_pt = e[2]
		a.speed_arc = false


## Where a line stunt sends each lineman: [[index, "crash" | "loop", point], ...] from the
## defensive linemen's spots (the play art draws the same paths).
static func stunt_plan(spots: Array, st: String) -> Array:
	var out := []
	if st == "NONE" or spots.size() < 2:
		return out
	var los_y := -1.1
	var idx := range(spots.size())
	var left := idx.filter(func(i): return spots[i].x < 0)
	var right := idx.filter(func(i): return spots[i].x >= 0)
	left.sort_custom(func(a, b): return spots[a].x < spots[b].x)         # outside first
	right.sort_custom(func(a, b): return spots[a].x > spots[b].x)
	match st:
		"TE", "ET":
			for side in [left, right]:
				if side.size() < 2:
					continue
				var end: int = side[0]
				var tackle: int = side[1]
				var crash: int = tackle if st == "TE" else end
				var loop: int = end if st == "TE" else tackle
				var cp: Vector2 = spots[crash]
				var lp: Vector2 = spots[loop]
				out.append([crash, "crash", Vector2(lp.x + signf(lp.x - cp.x) * 0.4, los_y)])
				out.append([loop, "loop", Vector2(cp.x, los_y + 0.7)])
		"TWIST":
			var inside := idx.duplicate()
			inside.sort_custom(func(a, b): return absf(spots[a].x) < absf(spots[b].x))
			var p1: int = inside[0]
			var p2: int = inside[1]
			out.append([p1, "crash", Vector2(spots[p2].x, los_y)])
			out.append([p2, "loop", Vector2(spots[p1].x, los_y + 0.7)])
	return out


## How long the offensive line takes to pass off a looper (their awareness, and luck).
func _pass_off_delay() -> float:
	var awr := 0.0
	var n := 0
	for o in offense:
		if o.role == "OL":
			awr += o.r("AWR")
			n += 1
	awr = awr / maxf(1.0, n)
	return clampf(0.45 - (awr - 70.0) * 0.012 + rng.randf_range(-0.2, 0.25), 0.03, 0.9)


## An engaged rusher works his moves: windup, then win or get stoned. Returns true when the
## engagement is over (he got off the block).
func _rush_moves(b: SimAgent, d: SimAgent, help: int) -> bool:
	if d.rush_move == "":
		if t < d.rush_next or (live and _claim(d)):
			return false
		# AI: main move first, then the counter, then whatever.
		var mv: String = d.rush_plan[0] if d.rush_move_at < 0.0 and not d.rush_plan.is_empty() \
				else (d.rush_plan[1] if d.rush_plan.size() > 1 and rng.randf() < 0.6 else RUSH_MOVES.keys()[rng.randi_range(0, RUSH_MOVES.size() - 1)])
		_start_move(d, mv, rng.randf_range(0.15, 0.4))
		return false
	if t < d.rush_move_at:
		return false
	var mv2 := d.rush_move
	var spec: Array = RUSH_MOVES[mv2]
	d.rush_move = ""
	d.rush_next = t + rng.randf_range(0.7, 1.1)
	var power: bool = spec[0] == "power"
	var atk: float = (d.r("PMV") if power else d.r("FMV")) * 0.7 + d.r("BSH") * 0.15 + (d.r("STR") if power else d.r("ACC")) * 0.15
	var dfn: float = (b.r("PBP") if power else b.r("PBF")) * 0.7 + b.r("PBK") * 0.15 + (b.r("STR") if power else b.r("AGI")) * 0.15
	var p: float = float(spec[2]) - 0.115 + (atk - dfn) * 0.01 - help * 0.14
	if live and _claim(d):
		p += 0.08                     # the user picked his moment
	var won := rng.randf() < clampf(p, 0.04, 0.82)
	_event("rush_move", {who = d, move = mv2, won = won, blocker = b})
	if not won:
		if mv2 == "spin":
			d.stun = 0.3              # spun out of his lane
		return false
	match spec[3]:
		"drive":
			d.bull_until = t + 0.7
			b.stun = 0.0
			return false
		"spin", "shed":
			# Past him, on the side away from the blocker, heading for the QB.
			var q: Vector2 = qb.pos if qb != null else Vector2(0, -6)
			var to_q := (q - b.pos).normalized()
			var side := signf((d.pos - b.pos).cross(to_q))
			if side == 0.0:
				side = 1.0
			# He slips past (a few frames, not a jump): to the blocker's hip, then on to the QB.
			d.slip_pt = b.pos + to_q * 0.9 + to_q.orthogonal() * -side * 0.7
			d.slip_until = t + 0.3
			b.engaged = null
			d.engaged = null
			b.stun = 0.45 if mv2 == "spin" else 0.35
			d.shed_cool = 0.9
			b.block_target = null
			d.vel = (d.slip_pt - d.pos).normalized() * d.top * 0.7
			_event("beat", {who = d, blocker = b})
			return true
	return false


func _start_move(d: SimAgent, mv: String, extra := 0.0) -> void:
	d.rush_move = mv
	d.rush_move_start = t
	d.rush_move_at = t + float(RUSH_MOVES[mv][1]) + extra
	d.act = "spin" if mv == "spin" else ("stiff" if mv in ["bull", "long_arm"] else "swat")
	d.act_t = t


## The user's rusher is on a block (or about to be): the pass-rush moves are live.
func can_rush_move() -> bool:
	if human == null or not _on_d() or human == holder or is_run or ball_state != "held" or holder != qb:
		return false
	if human.engaged != null:
		return true
	var b := _nearest(human.pos, offense.filter(func(o): return o.task == "pass_block"))
	return b != null and b.pos.distance_to(human.pos) < 1.8


## The user's pass-rush move (when his rusher is on a block, or about to be).
func human_rush_move(mv: String) -> void:
	if human == null or not _on_d() or human == holder or not RUSH_MOVES.has(mv):
		return
	if human.rush_move != "" and t > human.rush_move_at + 0.4:
		human.rush_move = ""          # never got onto the block
	if human.rush_move != "" or t < human.rush_next - 0.4:
		return
	if human.engaged == null:
		# Not on a block yet: a move just before contact still counts.
		var b := _nearest(human.pos, offense.filter(func(o): return o.task == "pass_block" and o.engaged == null))
		if b == null or b.pos.distance_to(human.pos) > 1.8:
			return
	_start_move(human, mv, -0.1)


func _contacts() -> void:
	var c := _carrier()
	if c == null or c.down:
		return
	var tacklers := defense if c.off else offense
	for d in tacklers:
		if d.down or d.stun > 0.0 or d.tackle_cool > 0.0:
			continue
		var reach := 1.35 if d.engaged == null else 0.7
		if live and _claim(d):
			reach = 1.7 if t - dive_t < 0.45 else 1.45
		if d.pos.distance_to(c.pos) > reach:
			continue
		# A holder / punter with the ball isn't a runner (the kick handles blocks).
		if kind in ["FG", "XP", "PUNT"] and c.role in ["H", "P"]:
			continue
		# A sack is a tackle of the quarterback while he's still looking to throw.
		var sack: bool = c == qb and not scrambling and c.pos.y < 0.5 and ball_state == "held" and not is_run
		# Hit as he throws: most of the time it still comes out (fluttering).
		if sack and not windup.is_empty() and windup.qb == c and t >= float(windup.start) + 0.05 and rng.randf() < 0.8:
			windup.release = t
			windup.press = 1.0
			_windup_tick()
			return
		# Most tackles get made: an average back breaks ~12% of them, the best ~30%.
		var p: float = 0.86 + (d.r("TAK") - c.r("BTK")) * 0.006 + (d.r("HPW") - c.r("TRK")) * 0.002 + (d.r("PUR") - c.r("JKM")) * 0.002
		if d.engaged != null:
			p *= 0.45
		if live and _claim(c) and t - juke_t < 0.4:
			p -= 0.32 + c.r("JKM") * 0.002       # a well-timed juke makes him miss
		if live and _claim(c):
			if t - spin_t < 0.45:
				p -= 0.24 + c.r("SPM") * 0.002
			if t - stiff_t < 0.6 and (d.pos - c.pos).dot(c.vel.normalized() if c.vel.length() > 0.5 else Vector2(0, 1)) > 0.0:
				p -= 0.18 + c.r("SFA") * 0.003      # stiff arm: defenders in front
			if t - hurdle_t < 0.5:
				p -= 0.22
		if live and _claim(d) and t - hit_t < 0.4:
			p += 0.12
		if live and _claim(d) and t - dive_t < 0.45:
			p += 0.08
		if sack:
			p = 0.78 - (c.r("BSK") - 60) * 0.006
		# Hit from behind or the side: easier.
		if c.vel.length() > 2.0:
			var facing := c.vel.normalized().dot((d.pos - c.pos).normalized())
			p += (1.0 - facing) * 0.08
		if rng.randf() < clampf(p, 0.35, 0.97):
			_tackled(c, d, sack)
			return
		d.tackle_cool = 0.8
		d.stun = 0.45
		c.vel *= 0.6
		_event("missed_tackle", {who = d, carrier = c})


func _tackled(c: SimAgent, d: SimAgent, sack: bool) -> void:
	# How he goes down (the animation): which way, and what kind of tackle.
	var push := (c.pos - d.pos).normalized() if c.pos.distance_to(d.pos) > 0.05 else Vector2(0, -1.0 if c.off else 1.0)
	var mom := c.vel.normalized() if c.vel.length() > 1.5 else Vector2.ZERO
	var behind := mom != Vector2.ZERO and mom.dot(push) > 0.35          # caught from behind
	var style := "wrap"
	var fall := push
	# Falling forward a little (a strong runner gets more).
	var fwd := 1.0 if c.off else -1.0
	var fell_forward := false
	if not sack and c.vel.y * fwd > 1.0:
		var extra := clampf(0.3 + (c.r("TRK") - 50) * 0.02 + rng.randf() * 0.6, 0.0, 1.8)
		c.pos.y += fwd * extra
		fell_forward = extra > 0.7
	if live and _claim(d) and t - hit_t < 0.4:
		style = "big"                                   # blown up: knocked back
	elif sack:
		style = "sack"
		fall = (push + Vector2(0, -0.4 * fwd)).normalized()
	elif d.act == "dive" and t - d.act_t < 0.6 or c.pos.distance_to(d.pos) > 1.15:
		style = "shoestring"                            # tripped up at the ankles: he pitches forward
		fall = mom if mom != Vector2.ZERO else push
	elif behind:
		style = "drag"                                  # dragged down from behind: face first
		fall = mom
	elif fell_forward:
		style = "forward"                               # fell forward for the extra yards
		fall = Vector2(0, fwd)
	else:
		fall = (push * 0.75 + mom * 0.25).normalized() if mom != Vector2.ZERO else push
	result.tackle_style = style
	result.fall_dir = fall
	_tackle_assists = []
	for o in (defense if c.off else offense):
		if o != d and not o.down and o.pos.distance_to(c.pos) < 2.2:
			_tackle_assists.append(o)
	# Fumble?
	var fp := clampf(0.004 + (78 - c.r("CAR")) * 0.0005 + (d.r("HPW") - 75) * 0.0003, 0.001, 0.035)
	if sack:
		fp *= 2.5
	if live and _claim(d) and t - hit_t < 0.4:
		fp = clampf(fp * 4.0 + 0.03, 0.0, 0.2)      # hit stick
		_event("big_hit", {who = d, carrier = c})
	d.act = "tackle"
	d.act_t = t
	if rng.randf() < fp and not _in_end_zone(c):
		_event("fumble", {who = c, by = d})
		ball_state = "loose"
		ball_pos = c.pos
		holder = null
		c.down = true
		_loose_t = t
		return
	c.down = true
	_whistle("sack" if sack else "tackle", {carrier = c, tackler = d})


var _loose_t := 0.0
var _carry_t := 0.0


func _in_end_zone(c: SimAgent) -> bool:
	return c.pos.y >= goal_y or c.pos.y <= own_goal_y


func _boundaries() -> void:
	if ball_state == "loose":
		if t - _loose_t > 0.45:
			var best: SimAgent = null
			var bs := INF
			for a in agents:
				var s: float = a.pos.distance_to(ball_pos) + rng.randf() * 1.2
				# Onside kicks: the hands team is better at coming up with it.
				if kind == "KICKOFF" and kick.get("hands", false) and not a.off:
					s -= 1.5
				if s < bs:
					bs = s
					best = a
			_whistle("recovered", {carrier = best, recovered_by = best})
		return
	var c := _carrier()
	if c == null:
		return
	if absf(c.pos.x) > SIDE:
		c.pos.x = signf(c.pos.x) * SIDE
		_whistle("out", {carrier = c})
		return
	# Touchdowns: crossing the goal line with the ball.
	if c.off and c.pos.y >= goal_y:
		_whistle("td", {carrier = c})
	elif not c.off and c.pos.y <= own_goal_y:
		_whistle("td", {carrier = c})


# ================================================================ ball (scrimmage)

func _scrimmage_ball() -> void:
	match ball_state:
		"snap":
			var to: SimAgent = qb if qb != null else offense[0]
			var snap_t := 0.25 if to.pos.y < -3.0 else 0.08
			var f := clampf(t / snap_t, 0.0, 1.0)
			ball_pos = Vector2(0, 0.3).lerp(to.pos, f)
			if f >= 1.0:
				ball_state = "held"
				holder = to
		"held":
			ball_pos = holder.pos
			# The handoff.
			if is_run and holder == qb and runner != qb and t >= handoff_t and runner != null:
				if runner.pos.distance_to(qb.pos) < 2.2 or t > handoff_t + 0.5:
					# Read option: the QB keeps it if the end man crashes on the back.
					if play.routes.get("QB", "") == "read":
						var dend := _end_man(runner)
						if dend != null and dend.vel.dot((runner.pos - dend.pos).normalized()) > 2.0 and rng.randf() < 0.75:
							option_kept = true
							runner.task = "fake"
							runner = qb
							qb.task = "carry_path"
							qb.route = PlayView.route_path("read", "QB", qb.pos.x, qb.pos.y, play.side)
							qb.route_i = 1
							_event("keep", {who = qb})
							return
					if play.routes.get("RB", "") == "toss":
						air = {from = qb.pos, to = runner.pos + runner.vel * 0.35, t0 = t, t1 = t + 0.35, kind = "pitch", target = runner}
						ball_state = "air"
						holder = null
						return
					holder = runner
					_event("handoff", {who = runner})
		"air":
			var f2: float = clampf((t - air.t0) / maxf(0.01, air.t1 - air.t0), 0.0, 1.0)
			ball_pos = (air.from as Vector2).lerp(air.to, f2)
			# Released at head height, arriving at the catch height, arcing in between.
			ball_h = lerpf(float(air.get("h0", 1.3)), float(air.get("h1", 1.1)), f2) \
					+ sin(f2 * PI) * clampf((air.to as Vector2).distance_to(air.from) * 0.18, 0.5, 9.0) * (1.7 if air.get("lob", false) else 1.0)
			if air.kind == "pass" and f2 > 0.12 and f2 < 0.85 and ball_h < 3.1 and _lane_play():
				return
			if f2 >= 1.0:
				ball_h = float(air.get("h1", 1.1))
				if air.kind == "pitch":
					holder = air.target
					ball_state = "held"
				else:
					_resolve_catch()


## A defender sitting in the throwing lane gets a hand on it: tipped or picked.
var _lane_tried := {}


func _lane_play() -> bool:
	for d in defense:
		if d.down or _lane_tried.has(d.idx) or d.pos.distance_to(ball_pos) > 0.9:
			continue
		_lane_tried[d.idx] = true
		var hands: float = d.player.ball_skills() if d.player != null else 50.0
		var roll := rng.randf()
		if roll < clampf(0.1 + (hands - 60.0) * 0.004, 0.05, 0.28):
			result.passer = air.passer
			ball_h = 0.0
			_intercept(d)
			return true
		if roll < 0.55:
			result.passer = air.passer
			_whistle("incomplete", {target = air.target, broken_up = d})
			return true
	return false


## The end man on the line on the side the back is running (the read-option key).
func _end_man(rb: SimAgent) -> SimAgent:
	var best: SimAgent = null
	var bx := -INF
	var side := float(play.side)
	for d in defense:
		if d.role == "DL" or d.blitz:
			var x: float = d.pos.x * side
			if x > bx:
				bx = x
				best = d
	return best


## The ball arrives: catch, drop, broken up, or picked off.
func _resolve_catch() -> void:
	var to: Vector2 = air.to
	var r: SimAgent = air.target
	var passer: SimAgent = air.passer
	result.passer = passer
	if r == null:
		_whistle("incomplete", {target = null, thrown_away = true})
		return
	var dr := r.pos.distance_to(to)
	var dbest: SimAgent = null
	var dd := INF
	for d in defense:
		if d.down:
			continue
		var dist: float = d.pos.distance_to(to)
		if dist < dd:
			dd = dist
			dbest = d
	var air_y: float = to.y
	var contested := dd < 1.6 + maxf(0.0, air_y) * 0.03
	# A jump ball in a crowd: mostly batted down, sometimes picked, now and then caught.
	var crowd_d := 0
	var crowd_r: Array = []
	for d2 in defense:
		if not d2.down and d2.pos.distance_to(to) < 2.2:
			crowd_d += 1
	for o in offense:
		if o.task == "route" or o == r:
			if o.pos.distance_to(to) < 2.2:
				crowd_r.append(o)
	if crowd_d >= 2 and not (absf(to.x) > SIDE or to.y > goal_y + 10.0):
		var roll2 := rng.randf()
		if roll2 < 0.12 and dbest != null:
			_intercept(dbest)
			return
		var best_r: SimAgent = r
		for o in crowd_r:
			if o.pos.distance_to(to) < best_r.pos.distance_to(to):
				best_r = o
		var p_catch := clampf(0.05 + 0.05 * crowd_r.size() + (best_r.r("SPC") - 70) * 0.004 - 0.03 * (crowd_d - 2), 0.03, 0.35)
		if roll2 < 0.12 + p_catch and best_r.pos.distance_to(to) < 2.2:
			holder = best_r
			ball_state = "held"
			best_r.task = "carrier"
			_carry_t = t
			result.catch_y = best_r.pos.y
			air.target = best_r
			_event("catch", {who = best_r, by = passer, dr = best_r.pos.distance_to(to), dd = dd, style = "high_point",
					h = air.get("h1", 1.6), side = signf(to.x - best_r.pos.x)})
			return
		_whistle("incomplete", {target = r, broken_up = dbest})
		return
	var out_of_bounds := absf(to.x) > SIDE or to.y > goal_y + 10.0
	# A defender with better position on the ball.
	if dbest != null and dd < 1.15 and dd < dr - 0.15:
		var hands := dbest.player.ball_skills() if dbest.player != null else 50.0
		var pi := clampf(0.14 + (hands - 50.0) * 0.006, 0.06, 0.42)
		var roll := rng.randf()
		if roll < pi and not out_of_bounds:
			_intercept(dbest)
			return
		if roll < pi + 0.55:
			_whistle("incomplete", {target = r, broken_up = dbest})
			return
	# A defender trailing in the hip pocket can still play through the hands.
	if dbest != null and contested and dd < 2.2 and not out_of_bounds:
		var hands2 := dbest.player.ball_skills() if dbest.player != null else 50.0
		if rng.randf() < clampf(0.07 + (hands2 - 60.0) * 0.003 + (2.2 - dd) * 0.06, 0.03, 0.3):
			# Some of those break-ups end up in his hands.
			if rng.randf() < clampf(0.18 + (hands2 - 60.0) * 0.006, 0.08, 0.4):
				_intercept(dbest)
				return
			_whistle("incomplete", {target = r, broken_up = dbest})
			return
	var reach := 1.1 + (r.r("SPC") - 50) * 0.008
	if dr <= reach and not out_of_bounds:
		var pc := minf(0.985, 0.72 + (r.r("CTH") - 50) * 0.0065)
		if contested:
			pc *= 0.55 + (r.r("CIT") - 50) * 0.009
		pc *= 1.0 - maxf(0.0, dr - 0.45) * 0.28
		# Off the chest: a ball at his shoe tops or over his head is harder.
		pc *= 1.0 - maxf(0.0, absf(float(air.get("h1", 1.6)) - 1.6) - 0.35) * 0.22
		# Over the shoulder, deep: harder.
		pc *= clampf(1.0 - maxf(0.0, air_y - 12.0) * 0.008, 0.6, 1.0)
		if rng.randf() < pc:
			holder = r
			ball_state = "held"
			r.task = "carrier"
			_carry_t = t
			# Catching costs speed (more when he had to turn back for it or got hit).
			var back := maxf(0.0, -r.vel.normalized().dot((to - (air.from as Vector2)).normalized()))
			r.vel *= clampf(0.7 - back * 0.4 - (0.15 if contested else 0.0), 0.2, 0.7)
			result.catch_y = r.pos.y
			var style := _catch_style(r, to, dr, contested)
			_event("catch", {who = r, by = passer, dr = dr, dd = dd, style = style, h = air.get("h1", 1.6), side = signf(to.x - r.pos.x)})
			if style == "dive":
				# Laid out for it: he's on the ground with the ball.
				r.down = true
				_whistle("tackle", {carrier = r, tackler = null})
			return
		_whistle("incomplete", {target = r, dropped = not contested, broken_up = dbest if contested else null})
		return
	# Uncatchable: a defender in the area may still pick it.
	if dbest != null and dd < 1.4 and rng.randf() < 0.12 and not out_of_bounds:
		_intercept(dbest)
		return
	_whistle("incomplete", {target = r})


## How he catches it: where the ball is (high / chest / low), how far he has to go for it,
## whether he's running away from the throw, the sideline.
func _catch_style(r: SimAgent, to: Vector2, dr: float, contested: bool) -> String:
	var h: float = air.get("h1", 1.6)
	var away: bool = r.vel.length() > 3.0 and r.vel.normalized().dot((to - (air.from as Vector2)).normalized()) > 0.6
	if dr > 0.85:
		return "dive"
	if absf(to.x) > SIDE - 1.6:
		return "toe_tap"
	if h > 2.2:
		return "high_point" if contested else "high"
	if h < 1.0:
		return "low"
	if away and (to - (air.from as Vector2)).length() > 14.0:
		return "shoulder"
	if dr > 0.5 and not contested and rng.randf() < 0.12:
		return "onehand"
	return "chest"


func _intercept(d: SimAgent) -> void:
	holder = d
	ball_state = "held"
	d.task = "carrier"
	d.engaged = null
	result.int_y = d.pos.y
	_event("interception", {who = d})
	# In his own end zone he just takes a knee.
	if d.pos.y >= goal_y and rng.randf() < 0.7:
		_whistle("touchback_int", {carrier = d})


## Play over: record what happened.
func _whistle(how: String, data: Dictionary = {}) -> void:
	if dead:
		return
	if how == "incomplete":
		# What the screen needs to show it: who got a hand on it, and where the ball was going.
		var dir := Vector2(0, 1)
		if air.has("to") and air.has("from"):
			dir = ((air.to as Vector2) - (air.from as Vector2)).normalized()
		var info := {ball = ball_pos, h = ball_h, dir = dir}
		var bu = data.get("broken_up")
		var tg = data.get("target")
		if bu is SimAgent:
			_event("pbu", info.merged({who = bu, target = tg}))
		elif data.get("dropped", false) and tg is SimAgent:
			_event("drop", info.merged({who = tg}))
		else:
			_event("incomplete", info.merged({thrown_away = data.get("thrown_away", false)}))
	dead = true
	ball_state = "dead"
	result.how = how
	for k in data:
		result[k] = data[k]
	var c: SimAgent = data.get("carrier", holder)
	if c != null:
		result.carrier_agent = c
		result.end_y = c.pos.y
		ball_pos = c.pos
	result.assists = _tackle_assists
	result.duration = t
	result.events = events


# ================================================================ helpers

func _nearest(p: Vector2, list: Array) -> SimAgent:
	var best: SimAgent = null
	var bd := INF
	for a in list:
		if a.down:
			continue
		var d: float = a.pos.distance_to(p)
		if d < bd:
			bd = d
			best = a
	return best


# ================================================================ kicks

var kick := {}


## Kickoff (also onside / squib / safety free kick), punt and field goal units from the view.
func setup_kick(v: PlayView, kick_kind: String, opts: Dictionary) -> void:
	_from_view(v)
	kind = kick_kind
	kick = opts
	ball_state = "held" if kind == "KICKOFF" else "snap"
	ball_pos = Vector2(0, 0)
	for a in agents:
		match a.role:
			"K", "P", "H": a.task = "stand"
			"CV", "G": a.task = "cover"
			"KR", "PR": a.task = "return"
			"BL", "J", "PP", "W", "OL": a.task = "kblock"
			"RU": a.task = "krush"
			_: a.task = "kblock"
	if kind == "KICKOFF":
		holder = null


func _punt_blocked(d: SimAgent, p: SimAgent) -> void:
	kick.blocked = true
	ball_state = "loose"
	ball_pos = p.pos + Vector2(rng.randf_range(-3, 3), rng.randf_range(-6, 2))
	_loose_t = t
	_event("blocked", {who = d})


## Punt protection: a rusher near a blocker is held for a while, or gets off clean. Better
## blockers hold more often. Each rusher is rolled once.
func _punt_held(a: SimAgent) -> bool:
	var st: Dictionary = kick.get("rush", {})
	kick["rush"] = st
	if st.has(a):
		return t < float(st[a])
	for o in offense:
		if o.role in ["OL", "PP", "W"] and not o.down and o.pos.distance_to(a.pos) < 2.0:
			var win := clampf(0.6 + (o.r("PBK") - a.r("PBF")) * 0.008, 0.3, 0.92)
			st[a] = t + 1.2 if rng.randf() < win else -1.0
			return t < float(st[a])
	return false


func _kick_brain(a: SimAgent) -> void:
	var c := _carrier()
	match a.task:
		"stand":
			_steer(a, Vector2.ZERO)
		"cover":
			if kind == "KICKOFF" and not kick.has("kicked"):
				_steer(a, Vector2.ZERO)     # set on the restraining line until the kick
			elif ball_state == "air":
				# Get down under it: straight at where it will come down.
				var to2: Vector2 = air.to
				_go(a, Vector2(lerpf(a.pos.x, to2.x, 0.6), to2.y), 1.0, a.pos.distance_to(to2) < 3.0)
			elif c != null and c.off != a.off:
				_pursue(a, c)
			elif ball_state == "loose":
				_go(a, ball_pos)
			else:
				_go(a, a.pos + Vector2(0, 3))
		"return":
			if ball_state == "air" and a == kick.get("returner_agent"):
				_go(a, air.to)
			elif ball_state == "air":
				_go(a, (air.to as Vector2) + Vector2(4.0 * signf(a.pos.x - (air.to as Vector2).x + 0.01), -6.0), 0.7)
			elif c != null and c.off == a.off:
				_escort(a, c)
			elif ball_state == "loose":
				_go(a, ball_pos)
			else:
				_steer(a, Vector2.ZERO)
		"kblock":
			if kind == "PUNT" and a.off and (ball_state == "air" or ball_state == "bounce" or (c != null and c.off != a.off)):
				# Punt team: once the ball is away the protection releases and covers in lanes.
				if c != null and c.off != a.off:
					_pursue(a, c)
				elif ball_state == "air":
					var to3: Vector2 = air.to
					_go(a, Vector2(lerpf(a.pos.x, to3.x, 0.45), to3.y - 5.0), 1.0, false)
				else:
					_go(a, ball_pos)
			elif c != null and c.off == a.off and (kind == "KICKOFF" or kind == "PUNT") and c.role in ["KR", "PR", "BL", "J", "RU"]:
				# Return blocking: take the nearest cover man and get between him and the returner.
				var mark: SimAgent = a.block_target if a.block_target != null and a.block_target.engaged == null and not a.block_target.down else null
				if mark == null:
					var bd := 14.0
					for o in agents:
						if o.off == a.off or o.engaged != null or o.down:
							continue
						var dist: float = o.pos.distance_to(a.pos)
						var taken := false
						for m in agents:
							if m != a and m.off == a.off and m.block_target == o:
								taken = true
						if dist < bd and not taken:
							bd = dist
							mark = o
				if mark != null:
					a.block_target = mark
					_go(a, mark.pos + (c.pos - mark.pos).normalized() * 0.8, 1.0, false)
				else:
					_escort(a, c)
			elif c != null and c.off == a.off:
				_escort(a, c)
			elif kind == "KICKOFF" and ball_state == "air":
				# Drop back and set up the wall.
				_go(a, Vector2(a.pos.x * 0.7, minf(a.pos.y + 0.0, (air.to as Vector2).y - 12.0) if a.pos.y > (air.to as Vector2).y - 12 else a.pos.y + 0.0), 0.6)
			else:
				var nd := _nearest(a.pos, agents.filter(func(o): return o.off != a.off and o.engaged == null))
				if nd != null and nd.pos.distance_to(a.pos) < 6.0:
					a.block_target = nd
					_go(a, nd.pos)
				else:
					_steer(a, Vector2.ZERO)
		"krush":
			var aim := _kick_target()
			if c != null and c.off != a.off:
				_pursue(a, c)
			elif kind == "PUNT" and _punt_held(a):
				_steer(a, Vector2.ZERO)
			else:
				_go(a, aim)
		_:
			_steer(a, Vector2.ZERO)


func _kick_target() -> Vector2:
	for a in offense:
		if a.role == "P" or a.role == "H":
			return a.pos
	return Vector2(0, -7)


## Kickoff ball: the kicker approaches, kicks; the deepest returner fields it.
func _kick_ball() -> void:
	var k: SimAgent = null
	for a in offense:
		if a.role == "K":
			k = a
	# Run-up: the kicker runs at the tee and the ball goes when his foot gets there
	# (the leg swing starts just before), not on a clock.
	if not kick.has("kicked") and k != null and t < 3.0:
		var plant := Vector2(-0.35, -0.45)
		var dist := k.pos.distance_to(plant)
		var spd := maxf(k.vel.length(), 2.0)
		if not kick.has("wound") and dist <= spd * KICK_WIND + 0.15:
			kick.wound = true
			_event("kick_wind", {who = k})
		if dist > 0.35:
			k.task = "runup"
			_go(k, plant, 0.8, false)
			ball_pos = Vector2(0, 0)
			return
	if k != null and not kick.has("wound"):
		kick.wound = true
		_event("kick_wind", {who = k})
	if not kick.has("kicked"):
		kick.kicked = true
		if k != null:
			k.task = "stand"
		var how: String = kick.get("how", "deep")
		var kpw: int = k.r("KPW") if k != null else 85
		var kac: int = k.r("KAC") if k != null else 80
		var land: Vector2
		var hang := 4.0
		# Where the kick comes down, in field terms (yards from the kicking team's goal):
		# the receiving 20 to goal line (80-100) is the landing zone.
		var land_abs: float
		match how:
			"onside":
				land = Vector2(rng.randf_range(-14.0, 14.0), rng.randf_range(10.5, 14.0))
				hang = 1.1
			"squib":
				land_abs = rng.randf_range(72.0, 88.0)
				land = Vector2(rng.randf_range(-12.0, 12.0), land_abs - (100.0 - goal_y))
				hang = 1.7
			_:
				# Aim for the landing zone (a touchback only gets them to the 35):
				# power sets the distance, accuracy how close to the aim it lands.
				var aim := 92.0 + (kpw - 85) * 0.15
				land_abs = clampf(rng.randfn(aim, clampf(9.0 - (kac - 60) * 0.12, 3.5, 9.0)), 66.0, 114.0)
				land = Vector2(rng.randf_range(-11.0, 11.0), land_abs - (100.0 - goal_y))
				hang = 3.7 + rng.randf_range(-0.2, 0.5)
				if not kick_input.is_empty():
					# The user's kick meter: power = distance, the stick = direction, accuracy = how true.
					var pw: float = kick_input.power
					land_abs = clampf(_ko_meter_abs(pw, kpw) + rng.randfn(0.0, (1.0 - kick_input.acc) * 6.0), 60.0, 116.0)
					land = Vector2(clampf(kick_input.aim * METER_SPREAD + rng.randfn(0.0, (1.0 - kick_input.acc) * 6.0), -24.0, 24.0), land_abs - (100.0 - goal_y))
					hang = 3.3 + pw * 0.7
		air = {from = Vector2.ZERO, to = land, t0 = t, t1 = t + hang, kind = how}
		ball_state = "air"
		holder = null
		# The returner closest to the landing spot fields it.
		var best: SimAgent = null
		var bd := INF
		for a in defense:
			if a.role == "KR" or (how != "deep" and how != "free"):
				var dist: float = a.pos.distance_to(land)
				if dist < bd:
					bd = dist
					best = a
		kick.returner_agent = best
		_event("kick", {who = k, to = land})
		return
	if ball_state == "air":
		var f: float = clampf((t - air.t0) / maxf(0.01, air.t1 - air.t0), 0.0, 1.0)
		ball_pos = (air.from as Vector2).lerp(air.to, f)
		ball_h = sin(f * PI) * (2.0 if air.kind in ["onside", "squib"] else 16.0)
		if f >= 1.0:
			ball_h = 0.0
			_kick_lands()
	elif ball_state == "held":
		ball_pos = holder.pos


func _kick_lands() -> void:
	var land: Vector2 = air.to
	var how: String = air.kind
	kick.live = true      # the ball is down / touched: everybody goes
	result.kick_land_y = land.y
	if how == "onside":
		# A scramble for it: the closest players, hands team style.
		ball_state = "loose"
		ball_pos = land
		_loose_t = t
		return
	var land_abs := land.y + (100.0 - goal_y)
	# In the end zone on the fly: touchback to the 35.
	if land_abs >= 100.0:
		_whistle("touchback", {})
		return
	# Short of the landing zone: like a kick out of bounds, the ball goes to the 40.
	if land_abs < 80.0:
		_whistle("short_kick", {})
		return
	var r2: SimAgent = kick.get("returner_agent")
	if how == "squib" or r2 == null:
		r2 = _nearest(land, defense)
	if r2 == null:
		_whistle("touchback", {})
		return
	r2.pos = r2.pos.lerp(land, 0.8)
	holder = r2
	ball_state = "held"
	r2.task = "carrier"
	_carry_t = t
	_event("fielded", {who = r2})


## Punt: snap to the punter, the kick, then fair catch / let it go / return.
func _punt_ball() -> void:
	var p: SimAgent = null
	for a in offense:
		if a.role == "P":
			p = a
	var snap_t := 0.75
	var kick_t := 1.85
	match ball_state:
		"snap":
			var f := clampf(t / snap_t, 0.0, 1.0)
			ball_pos = Vector2(0, 0.3).lerp(p.pos, f)
			if f >= 1.0:
				ball_state = "held"
				holder = p
		"held":
			ball_pos = holder.pos
			if holder == p:
				# Blocked if a free rusher gets there first.
				for d in defense:
					if d.task == "krush" and d.pos.distance_to(p.pos) < 1.2 and t < kick_t and not _punt_held(d):
						_punt_blocked(d, p)
						return
				# Catch, then a two-step drop forward into the kick.
				if not kick.has("catch_pos"):
					kick.catch_pos = p.pos
				if t < kick_t:
					p.task = "runup"
					_go(p, (kick.catch_pos as Vector2) + Vector2(0, 1.3), 0.35, false)
				if not kick.has("wound") and t >= kick_t - KICK_WIND:
					kick.wound = true
					_event("kick_wind", {who = p})
				if t >= kick_t:
					p.task = "stand"
					# A free rusher with a hand up at the moment of the kick.
					for d in defense:
						if d.task == "krush" and d.pos.distance_to(p.pos) < 2.5 and not _punt_held(d) \
								and rng.randf() < clampf(0.06 + (d.r("BSH") - 60) * 0.003, 0.02, 0.25):
							_punt_blocked(d, p)
							return
					var kpw := p.r("KPW")
					# Gross distance from the line of scrimmage (NFL average ~47).
					var dist := clampf(rng.randfn(46.0 + (kpw - 85) * 0.45, 5.5), 30.0, 66.0)
					var land := Vector2(rng.randf_range(-12.0, 12.0), dist)
					if not kick_input.is_empty():
						dist = clampf(_punt_meter_dist(kick_input.power, kpw) + rng.randfn(0.0, (1.0 - kick_input.acc) * 4.0), 22.0, 68.0)
						land = Vector2(clampf(kick_input.aim * METER_SPREAD + rng.randfn(0.0, (1.0 - kick_input.acc) * 5.0), -24.0, 24.0), dist)
					# Directional punts near the goal line aim short of the end zone.
					if land.y > goal_y - 5.0:
						var kac := p.r("KAC")
						if rng.randf() < 0.3 + kac * 0.006:
							land.y = goal_y - rng.randf_range(4.0, 12.0)
					var hang := clampf(rng.randfn(4.25 + (p.r("KPW") - 85) * 0.01, 0.35), 3.5, 5.1)
					air = {from = p.pos, to = land, t0 = t, t1 = t + hang, kind = "punt"}
					ball_state = "air"
					holder = null
					var pr: SimAgent = null
					for a in defense:
						if a.role == "PR":
							pr = a
					kick.returner_agent = pr
					_event("punt", {who = p, to = land})
		"air":
			var f2: float = clampf((t - air.t0) / maxf(0.01, air.t1 - air.t0), 0.0, 1.0)
			ball_pos = (air.from as Vector2).lerp(air.to, f2)
			ball_h = sin(f2 * PI) * 15.0
			if f2 >= 1.0:
				ball_h = 0.0
				_punt_lands()
		"bounce":
			var f3: float = clampf((t - kick.bounce_t0) / 1.4, 0.0, 1.0)
			ball_pos = (kick.bounce_from as Vector2).lerp(kick.bounce_to, f3)
			if ball_pos.y >= goal_y:
				_whistle("touchback", {})
				return
			# Downed by the first cover man to get there.
			for a in offense:
				if a.task == "cover" and a.pos.distance_to(ball_pos) < 1.0:
					_whistle("downed", {spot = ball_pos})
					result.end_y = ball_pos.y
					return
			if f3 >= 1.0:
				_whistle("downed", {spot = ball_pos})
				result.end_y = ball_pos.y


func _punt_lands() -> void:
	var land: Vector2 = air.to
	result.kick_land_y = land.y
	if land.y >= goal_y:
		_whistle("touchback", {})
		return
	var pr: SimAgent = kick.get("returner_agent")
	var cover_close := INF
	for a in offense:
		if a.task == "cover":
			cover_close = minf(cover_close, a.pos.distance_to(land))
	# Inside his 10, the returner lets it bounce.
	if pr == null or land.y > goal_y - 9.0 or pr.pos.distance_to(land) > 4.0:
		ball_state = "bounce"
		kick.bounce_t0 = t
		kick.bounce_from = land
		kick.bounce_to = land + Vector2(rng.randf_range(-4.0, 4.0), rng.randf_range(2.0, 12.0))
		return
	# Muff?
	if rng.randf() < clampf(0.015 - (pr.r("CTH") - 60) * 0.0003, 0.004, 0.025):
		_event("muff", {who = pr})
		ball_state = "loose"
		ball_pos = land
		_loose_t = t - 0.2
		return
	if cover_close < 5.5 or (cover_close < 7.5 and pr.r("RET") < 72):
		_whistle("fair_catch", {carrier = pr})
		result.end_y = land.y
		return
	holder = pr
	ball_state = "held"
	pr.task = "carrier"
	_event("fielded", {who = pr})


## Field goal / extra point: snap, hold, kick; good or not comes from the kicker's
## power and accuracy for that distance.
func _fg_ball() -> void:
	var h: SimAgent = null
	var k: SimAgent = null
	for a in offense:
		if a.role == "H": h = a
		if a.role == "K": k = a
	var snap_t := 0.4
	match ball_state:
		"snap":
			var f := clampf(t / snap_t, 0.0, 1.0)
			ball_pos = Vector2(0, 0.3).lerp(h.pos if h != null else Vector2(0, -7), f)
			if f >= 1.0:
				ball_state = "held"
				holder = h
		"held":
			ball_pos = holder.pos if holder != null else ball_pos
			# Two-step approach once the hold is down; the ball goes when his foot arrives.
			var plant := (h.pos if h != null else Vector2(0, -7)) + Vector2(-0.45, -0.5)
			var arrived := true
			if k != null and t < 2.2:
				var kd := k.pos.distance_to(plant)
				if t >= snap_t + 0.15:
					if not kick.has("wound") and kd <= maxf(k.vel.length(), 2.0) * KICK_WIND + 0.15:
						kick.wound = true
						_event("kick_wind", {who = k})
					if kd > 0.35:
						k.task = "runup"
						_go(k, plant, 0.7, false)
					else:
						k.task = "stand"
				arrived = kd <= 0.35
			if k != null and not kick.has("wound") and arrived:
				kick.wound = true
				_event("kick_wind", {who = k})
			if arrived:
				var dist := int(round(goal_y + 10.0 - (h.pos.y if h != null else -7.0)))
				var blocked := false
				for d in defense:
					if d.pos.distance_to(h.pos if h != null else Vector2(0, -7)) < 2.6 and rng.randf() < 0.35:
						blocked = true
				var good := not blocked and rng.randf() < Kicking.fg_chance(k.player if k != null else null, dist)
				if not kick_input.is_empty() and not blocked:
					# The kick meter: enough leg for the distance, and the aim through the uprights.
					var leg: float = _fg_meter_leg(kick_input.power, k.r("KPW") if k != null else 85)
					var miss: float = kick_input.aim * FG_AIM + rng.randfn(0.0, (1.0 - kick_input.acc) * 4.5)
					good = dist <= leg and absf(miss) < FG_POSTS
				var posts := Vector2(0, goal_y + 10.0)
				var to := posts + Vector2(rng.randf_range(-1.0, 1.0), 0.0)
				if not good:
					to = posts + Vector2((1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(4.5, 7.0), -rng.randf_range(0.0, 4.0))
				if blocked:
					to = ball_pos + Vector2(rng.randf_range(-5.0, 5.0), rng.randf_range(-6.0, -2.0))
				var flight := 1.0 + (to.y - ball_pos.y) / 60.0 if not blocked else 0.8
				air = {from = ball_pos, to = to, t0 = t, t1 = t + maxf(0.5, flight), kind = "fg"}
				_event("kick", {who = k})
				ball_state = "air"
				holder = null
				result.good = good
				result.blocked = blocked
				result.dist = dist
		"air":
			var f2: float = clampf((t - air.t0) / maxf(0.01, air.t1 - air.t0), 0.0, 1.0)
			ball_pos = (air.from as Vector2).lerp(air.to, f2)
			ball_h = sin(f2 * PI) * 8.0
			if f2 >= 1.0:
				_whistle("kick", {})


# ================================================================ live control (action mode)

const LIVE_MAX_T := 30.0
var live := false
var human: SimAgent              # the player the user controls right now
var human_off := true            # the user's side: offense or defense
## 2 players: two humans, slot 0 on offense and slot 1 on defense. Each slot keeps its own
## controlled player, input, stamina and move timers; act_as(i) swaps a slot in, so all the
## one-human code below works for either.
var two := false
var slots: Array = []
var cur := 0
const SLOT_VARS := ["human", "human_off", "inp", "stamina", "juke_t", "juke_dir", "dive_t", "spin_t",
		"stiff_t", "hurdle_t", "cdive_t", "hit_t", "_def_pick", "_chase"]
## Input from the game screen, in field coordinates: move (x across, y downfield), sprint.
var inp := {move = Vector2.ZERO, sprint = false}
var stamina := 1.0
var juke_t := -9.0
var juke_dir := Vector2.ZERO
var dive_t := -9.0
var _live_acc := 0.0
var _def_pick: SimAgent
## Action mode kicks: wait for the user's kick meter, then kick with {power, aim, acc} (0-1, -1..1, 0-1).
var wait_meter := false
var kick_input := {}


const KICK_WIND := 0.27         # the kicker's plant and swing; the ball leaves at contact
const METER_SPREAD := 16.0      # full stick = this many yards off the middle
const FG_AIM := 7.0
const FG_POSTS := 3.0           # within this of the middle = through the uprights


## Kick meter math, shared by the kick itself and the meter's preview.
static func _ko_meter_abs(pw: float, kpw: int) -> float:
	return lerpf(64.0, 112.0, pw) + (kpw - 85) * 0.12


static func _punt_meter_dist(pw: float, kpw: int) -> float:
	return lerpf(28.0, 60.0, pw) * (0.92 + kpw / 1200.0)


static func _fg_meter_leg(pw: float, kpw: int) -> float:
	return 34.0 + pw * (20.0 + kpw * 0.15)


func _kicker_kpw() -> int:
	for a in offense:
		if a.role == ("P" if kind == "PUNT" else "K"):
			return a.r("KPW")
	return 85


## Where the user's kick comes down with this power and aim (before the accuracy wobble):
## {to (play coordinates), label, good (a result the kicker wants)}.
func kick_preview(power: float, aim: float) -> Dictionary:
	var kpw := _kicker_kpw()
	match kind:
		"KICKOFF":
			var land_abs := clampf(_ko_meter_abs(power, kpw), 60.0, 116.0)
			var to := Vector2(aim * METER_SPREAD, land_abs - (100.0 - goal_y))
			if land_abs >= 100.0:
				return {to = to, label = "END ZONE - TOUCHBACK", good = false}
			if land_abs < 80.0:
				return {to = to, label = "SHORT OF THE LANDING ZONE - BALL AT THE 40", good = false}
			return {to = to, label = "LANDING ZONE - THE %d" % roundi(100.0 - land_abs), good = true}
		"PUNT":
			var dist := clampf(_punt_meter_dist(power, kpw), 22.0, 68.0)
			var to2 := Vector2(aim * METER_SPREAD, dist)
			if dist > goal_y:
				return {to = to2, label = "%d YARDS - INTO THE END ZONE" % roundi(dist), good = false}
			return {to = to2, label = "%d YARDS" % roundi(dist), good = true}
		_:
			var hold := _kick_target()
			var need := goal_y + 10.0 - hold.y
			var leg := _fg_meter_leg(power, kpw)
			var reach := minf(leg, need)
			var off := aim * FG_AIM
			var to3 := hold + Vector2(off * reach / maxf(1.0, need), reach)
			var ok := leg >= need and absf(off) < FG_POSTS
			var lbl := "%d YD - %s" % [roundi(need), "GOOD LINE" if ok else ("SHORT" if leg < need else "WIDE " + ("RIGHT" if off > 0 else "LEFT"))]
			return {to = to3, label = lbl, good = ok, posts = Vector2(0, goal_y + 10.0), need = need}


## The meter power range that gives a good kick (for the meter's green band): [lo, hi] or [].
func kick_sweet_spot() -> Array:
	var lo := -1.0
	var hi := -1.0
	for i in 101:
		var p := i / 100.0
		var pr := kick_preview(p, 0.0)
		if pr.good:
			if lo < 0.0:
				lo = p
			hi = p
	return [lo, hi] if lo >= 0.0 else []


## Real time: advance by `delta` seconds (in 30 Hz ticks), recording every tick.
func live_advance(delta: float) -> void:
	if dead:
		return
	if frames.is_empty():
		_record()
	if wait_meter and kick_input.is_empty():
		return          # the kicker waits for the kick meter
	_live_acc += minf(delta, 0.1)
	while _live_acc >= DT and not dead:
		_live_acc -= DT
		for si in (2 if two else 1):
			act_as(si)
			_pick_human()
			var sprinting: bool = inp.sprint and human != null and inp.move.length() > 0.1
			stamina = clampf(stamina + DT * (-0.32 if sprinting else 0.18), 0.0, 1.0)
		_step()
		_record()
		if t > LIVE_MAX_T and not dead:
			_whistle("time")


## Who the user controls: on offense the QB before he hands off or throws, then whoever has
## the ball (the AI makes the catch while the ball is in the air); on defense the defender
## they picked (switch with switch_player).
func _pick_human() -> void:
	if kind != "SCRIMMAGE":
		# Kicks: the AI kicks and covers; whoever on the user's side has the ball runs with it.
		human = holder if holder != null and holder.off == human_off and not holder.role in ["K", "P", "H"] else null
		return
	if human_off:
		if holder != null and not holder.off and ball_state == "held":
			# Picked off / fumble lost: chase him down with the nearest of ours (switch with B).
			if _chase == null or _chase.down or _chase.off != human_off:
				_chase = _nearest(holder.pos, offense)
			human = _chase
		elif holder != null and holder.off:
			if is_run and holder == qb and runner != qb and runner != null:
				human = null              # the handoff is the play's
			else:
				human = holder
		elif ball_state == "snap" and qb != null:
			human = null if is_run and runner != qb else qb
		else:
			human = null
	else:
		if holder != null and not holder.off:
			human = holder                 # an interception: run it back
		else:
			if _def_pick == null or _def_pick.down:
				_def_pick = _default_defender()
			human = _def_pick


var _chase: SimAgent


## The user is playing defense right now: on a defensive snap, or chasing after a turnover.
func _on_d() -> bool:
	return not human_off or (holder != null and not holder.off and ball_state == "held")


func _default_defender() -> SimAgent:
	var best: SimAgent = null
	var bs := INF
	for d in defense:
		if d.down:
			continue
		var s: float = absf(d.pos.x) + absf(d.pos.y - 5.0) * 1.3
		if d.role in ["MIKE", "LB", "WILL", "SAM"]:
			s -= 4.0
		if s < bs:
			bs = s
			best = d
	return best


## Defense: control the defender closest to the ball.
func switch_player() -> void:
	if human_off:
		# After a turnover: the next-closest of ours to the ball carrier.
		if _on_d() and holder != null:
			var others := offense.filter(func(o): return not o.down and o != _chase)
			var nb := _nearest(holder.pos, others)
			if nb != null:
				_chase = nb
		return
	var target: Vector2 = ball_pos
	var c := _carrier()
	if c != null:
		target = c.pos
	elif ball_state == "air":
		target = air.to
	var best: SimAgent = null
	var bd := INF
	for d in defense:
		if d.down or d == _def_pick:
			continue
		var dist: float = d.pos.distance_to(target)
		if dist < bd:
			bd = dist
			best = d
	if best != null:
		_def_pick = best


## The receivers the QB can throw to, ordered top to bottom on screen (`screen_dir` = the
## play view's direction).
func receivers(screen_dir: float) -> Array:
	var l := offense.filter(func(a): return a.task == "route" and not a.down)
	l.sort_custom(func(a, b): return a.pos.x * screen_dir < b.pos.x * screen_dir)
	return l


func can_throw() -> bool:
	return live and qb != null and windup.is_empty() and human_off and human == qb and holder == qb and ball_state == "held" and not is_run \
			and not scrambling and qb.pos.y <= 0.5 and not dead


## console-style receiver icons: the back is A, the tight end Y, the outside receivers X (left)
## and B (right), anyone else RB. Returns [[agent, icon], ...].
func receiver_icons() -> Array:
	var rl := offense.filter(func(a): return a.task == "route" and not a.down)
	rl.sort_custom(func(a, b): return a.pos.x < b.pos.x)
	var out := []
	var used := {}
	for a in rl:
		if a.role in ["RB", "FB", "HB"] and not used.has("A"):
			out.append([a, "A"]); used["A"] = true
	for a in rl:
		if a.role in ["TE", "Y"] and not used.has("Y") and not _has_icon(out, a):
			out.append([a, "Y"]); used["Y"] = true
	var wrs := rl.filter(func(a): return not _has_icon(out, a))
	if not wrs.is_empty():
		out.append([wrs[0], "X"])
		if wrs.size() > 1:
			out.append([wrs[wrs.size() - 1], "B"])
		for i in range(1, wrs.size() - 1):
			var icon: String = "RB" if not used.has("RB") else ("Y" if not used.has("Y") else ("A" if not used.has("A") else ""))
			if icon != "":
				out.append([wrs[i], icon]); used[icon] = true
	return out


static func _has_icon(list: Array, a: SimAgent) -> bool:
	for e in list:
		if e[0] == a:
			return true
	return false


var _throw_speed := 1.0
var _lead_pass := Vector2.ZERO


## Throw to the receiver with this icon. lob: a touch pass over the top (slower, higher).
func human_pass_icon(icon: String, lob: bool = false) -> void:
	if not can_throw():
		return
	for e in receiver_icons():
		if e[1] == icon:
			_throw_speed = 1.3 if lob else 0.92
			_lead_pass = inp.move * 2.6          # the left stick leads the receiver
			_throw(qb, e[0], _pressure(qb))
			_lead_pass = Vector2.ZERO
			_throw_speed = 1.0
			return


## Keyboard: receivers numbered 1-5 in icon order A X Y B RB.
func human_pass(i: int, _screen_dir: float = 1.0, lob: bool = false) -> void:
	var order := ["X", "Y", "B", "A", "RB"]
	if i >= 0 and i < order.size():
		human_pass_icon(order[i], lob)


## Throw it out of bounds (toward the nearer sideline, past the line).
func throw_away() -> void:
	if not can_throw():
		return
	var side := 1.0 if qb.pos.x >= 0 else -1.0
	_throw_to_point(qb, null, Vector2(side * (SIDE + 4.0), qb.pos.y + 6.0), _pressure(qb))


func _carrier_move_ok() -> bool:
	return live and human != null and holder == human and not dead


## Ball carrier moves. Juke: a quick cut (side: -1 left, +1 right; 0 = toward the stick).
func human_juke(side: float = 0.0) -> void:
	if not _carrier_move_ok() or t - juke_t < 0.6:
		return
	juke_t = t
	var fwd := 1.0 if human.off else -1.0
	var sd: float = side if side != 0.0 else (signf(inp.move.x) if absf(inp.move.x) > 0.2 else (1.0 if rng.randf() < 0.5 else -1.0))
	juke_dir = Vector2(sd, 0.35 * fwd).normalized()
	_event("juke", {who = human})


var spin_t := -9.0
var stiff_t := -9.0
var hurdle_t := -9.0
var cdive_t := -9.0
var hit_t := -9.0


func human_spin() -> void:
	if _carrier_move_ok() and t - spin_t > 0.9:
		spin_t = t
		_event("spin", {who = human})


func human_stiff_arm() -> void:
	if _carrier_move_ok() and t - stiff_t > 0.9:
		stiff_t = t
		_event("stiff", {who = human})


func human_hurdle() -> void:
	if _carrier_move_ok() and t - hurdle_t > 1.0:
		hurdle_t = t
		_event("hurdle", {who = human})


## Ball carrier: dive forward for the extra yard (he's down when he lands).
func human_carrier_dive() -> void:
	if _carrier_move_ok() and cdive_t < 0.0:
		cdive_t = t
		var fwd := 1.0 if human.off else -1.0
		human.vel = Vector2(human.vel.x * 0.3, fwd * human.top * 1.1)
		_event("dive", {who = human})


## Defense: dive at the ball carrier.
func human_dive() -> void:
	if human == null or not _on_d() or holder == human or t - dive_t < 0.9:
		return
	dive_t = t
	var c := _carrier()
	var to: Vector2 = (c.pos + c.vel * 0.15) if c != null else human.pos + inp.move
	human.vel = (to - human.pos).normalized() * human.top * 1.15
	_event("dive", {who = human})


## Defense: the hit stick (a big hit: more fumbles, but whiff and you're beaten).
func human_hit_stick() -> void:
	if human == null or not _on_d() or holder == human or t - hit_t < 0.9:
		return
	hit_t = t
	var c := _carrier()
	if c != null:
		human.vel = (c.pos - human.pos).normalized() * human.top * 1.05
	_event("hit", {who = human})


## Defense: go up for the ball / swat it (only near where the pass is coming down).
func human_swat() -> void:
	if human == null or human_off or ball_state != "air" or air.kind != "pass":
		return
	_event("swat", {who = human})
	var left: float = air.t1 - t
	if left > 0.45 or human.pos.distance_to(air.to) > 2.0:
		return
	var p := 0.35 + (human.r("JMP") - 70) * 0.006 + (human.r("MCV") + human.r("ZCV") - 140) * 0.003
	if rng.randf() < clampf(p, 0.15, 0.7):
		if rng.randf() < 0.18 + (human.r("CTH") - 50) * 0.005:
			_intercept(human)
		else:
			_whistle("incomplete", {target = air.target, broken_up = human})


func _human_think(a: SimAgent) -> void:
	var mv: Vector2 = inp.move
	if not windup.is_empty() and windup.qb == a:
		_steer(a, a.vel * 0.3)
		return
	# Ball carrier dive: fly forward, then he's down.
	if a == holder and cdive_t >= 0.0:
		if t - cdive_t > 0.4:
			a.down = true
			_whistle("tackle", {carrier = a, tackler = null})
		return
	if _on_d() and t - hit_t < 0.35:
		return          # committed to the hit
	# Diving defender: committed to the lunge, then on the ground for a moment.
	if _on_d() and t - dive_t < 0.45:
		return          # committed to the dive (keeps its velocity)
	if _on_d() and t - dive_t < 0.9 and t - dive_t >= 0.45:
		_steer(a, Vector2.ZERO)
		return
	if mv.length() < 0.1:
		# No input: the QB finishes his drop and waits; everyone else plays their part.
		if a == qb and holder == qb and not scrambling:
			if drop_t == 0.0 and not is_run:
				_qb(a)
			else:
				_steer(a, Vector2.ZERO)
		elif a == holder:
			_carry(a)
		else:
			var c := _carrier()
			if c != null and c.off != a.off:
				_pursue(a, c)
			elif ball_state == "air" and air.kind == "pass":
				_ball_in_air(a)
			else:
				_do_task(a)
		return
	# The QB runs past the line: he's a runner now.
	if a == qb and holder == qb and not scrambling and a.pos.y > 0.5:
		scrambling = true
		_event("scramble", {who = a})
	var speed: float = a.top * (1.0 if inp.sprint and stamina > 0.05 else 0.84)
	var desired: Vector2 = mv.normalized() * speed
	if a == holder and t - juke_t < 0.22:
		desired = juke_dir * a.top * 1.15
	if a == holder and t - spin_t < 0.4:
		desired = desired * 0.85
	_steer(a, desired)



# ---------------------------------------------------------------- 2 players

func enable_two_humans() -> void:
	two = true
	human_off = true
	slots = [_slot_now(), _slot_now()]
	slots[1].human_off = false
	slots[1].inp = {move = Vector2.ZERO, sprint = false}
	cur = 0
	_load_slot(0)


func _slot_now() -> Dictionary:
	var d := {}
	for v in SLOT_VARS:
		d[v] = get(v)
	return d


func _load_slot(i: int) -> void:
	for v in SLOT_VARS:
		set(v, slots[i][v])
	cur = i


## Make slot i the current human (saves the current one first). No-op with one human.
func act_as(i: int) -> void:
	if not two or i == cur:
		return
	for v in SLOT_VARS:
		slots[cur][v] = get(v)
	_load_slot(i)


## Whether this agent is a human-controlled player; with two humans it also swaps in his slot.
func _claim(a: SimAgent) -> bool:
	if a == null:
		return false
	if a == human:
		return true
	if two and slots[1 - cur].human == a:
		act_as(1 - cur)
		return true
	return false


func is_human(a) -> bool:
	if a == null:
		return false
	return a == human or (two and slots[1 - cur].human == a)


## [[agent, stamina, slot], ...] for every human-controlled player right now.
func humans() -> Array:
	var out := []
	if not two:
		if human != null:
			out.append([human, stamina, 0])
		return out
	for i in 2:
		var h: SimAgent = human if i == cur else slots[i].human
		if h != null:
			out.append([h, stamina if i == cur else float(slots[i].stamina), i])
	return out


## The stick input of the human controlling agent index `idx`, or {}.
func human_inp(idx: int) -> Dictionary:
	if human != null and human.idx == idx:
		return inp
	if two and slots[1 - cur].human != null and (slots[1 - cur].human as SimAgent).idx == idx:
		return slots[1 - cur].inp
	return {}


## 2 players: both sticks at once (slot 0 = offense, slot 1 = defense).
func set_inputs(off_inp: Dictionary, def_inp: Dictionary) -> void:
	if not two:
		inp = off_inp
		return
	act_as(0)
	inp = off_inp
	act_as(1)
	inp = def_inp
