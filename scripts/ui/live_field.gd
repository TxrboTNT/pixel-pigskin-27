class_name LiveField
extends RefCounted
## Action mode's broadcast camera: a raised, tilted view from behind the offense (always going
## up the screen), in perspective: the far end of the field shrinks toward the top, so you see
## a long way downfield. The field (stripes, yard lines, hashes, numbers painted on the turf,
## end zones, goal posts, the stands) and the players as upright, animated characters.
##
## Field coordinates: x across (the offense's right is +), Y = yards from the offense's own goal
## line (0) to the other goal line (100). `flip` turns the camera around (kick and punt returns:
## the user's returner runs up the screen); `cam` and the "view" helpers are in the turned-around
## coordinates, everything else is in field coordinates.
##
## Player animations: run cycle, set stance (linemen in a three-point stance), throw, catch,
## juke, spin, stiff arm, hurdle, dive, tackle, swat, down on the turf, celebrating; seen from
## the front, the back or the side depending on where he's facing.

const PPY_PLAY := 23.0        # pixels per yard across, at the camera's focus
const PPY_SET := 21.0
const TILT := 0.62            # how much the depth is squashed (a raised camera, not straight down)
const PERSP := 0.012          # how fast things shrink with distance
const LEAD := 9.0             # the camera looks this far ahead of the ball
const HASH_X := 3.08
const SIDE := 26.65
const HEIGHT_YD := 3.1        # a player's drawn height (bigger than life, arcade style)
const ACT_LEN := {"throw": 0.45, "catch": 0.45, "juke": 0.35, "spin": 0.45, "stiff": 0.6, "hurdle": 0.5,
		"dive": 0.7, "tackle": 0.6, "swat": 0.45}

var cam := Vector2(0, 30)
var flip := false
var ppy := PPY_SET
var _w := 1470.0
var _h := 830.0
var _cy := 500.0
var _seed := 0
var _sideline_area_pending := Vector2.ZERO
## The officials: [role, field spot, last spot] (spots in field coordinates).
var refs: Array = []
var _refs_los := -999.0

# ---- play effects (they outlive the whistle: the sim stops, the animation finishes)
var _now := 0.0                  # seconds, real time
var _fx_sim: PlaySim             # the live play the effects belong to
var _fx_seen := 0                # its events handled so far
var _fx_done := false            # its whistle handled
var _kicked := false
var _acts := {}                  # actor index -> [act, start, length]
var _downs := {}                 # actor index -> [start, fall side (+1 right / -1 left)]
var _reach := {}                 # actor index -> last time he was going up for the ball
var _aim := {}                   # the passer -> where he's throwing (field spot)
var _pops: Array = []            # floating words: {text, color, f, t0, big}
var _dust: Array = []            # {f, t0}
var _loose := {}                 # a loose / deflected ball bouncing on the turf
var _shake := 0.0
var _ball_prev := Vector2.INF
var _ball_ang := 0.0
## Where a player is drawn, relative to where he is (engaged pairs work a shoulder).
var _draw_off := {}


func draw_offset(i: int) -> Vector2:
	return _draw_off.get(i, Vector2.ZERO)


# ================================================================ camera and projection

func update(pv: PlayView, sim: PlaySim, playing: bool, delta_ms: float, flipped: bool = false) -> void:
	if pv == null:
		return
	var turned := flipped != flip
	flip = flipped
	_fx_update(pv, sim, delta_ms / 1000.0)
	var target: Vector2
	if playing:
		var b := view_of_field(field_of(pv, pv.ball_pos))
		target = Vector2(clampf(b.x, -12.0, 12.0), b.y + LEAD * 0.6)
	elif flip:
		target = view_of_field(Vector2(0, pv.start_yl + 38.0))      # the returner, the coverage coming at him
	else:
		target = Vector2(0, pv.start_yl + 6.0)
	cam = target if turned else cam.lerp(target, clampf(delta_ms / 220.0, 0.0, 1.0))
	_update_refs(pv, playing, delta_ms)
	ppy = lerpf(ppy, PPY_PLAY if playing else PPY_SET, clampf(delta_ms / 400.0, 0.0, 1.0))


## The officials take their spots for each snap, then move with the ball during the play.
func _update_refs(pv: PlayView, playing: bool, delta_ms: float) -> void:
	var los := float(pv.start_yl)
	if absf(los - _refs_los) > 0.01 and not playing:
		_refs_los = los
		refs = [["R", Vector2(-5.5, los - 13.0)], ["U", Vector2(6.0, los - 12.0)], ["HL", Vector2(-SIDE - 1.4, los)],
				["LJ", Vector2(SIDE + 1.4, los)], ["BJ", Vector2(0.5, los + 24.0)], ["FJ", Vector2(SIDE - 7.0, los + 20.0)]]
		for r in refs:
			r.append(r[1])
	if not playing or refs.is_empty():
		return
	var b := field_of(pv, pv.ball_pos)
	var dt := delta_ms / 1000.0
	for r in refs:
		var want: Vector2 = r[1]
		match r[0]:
			"R": want = Vector2(clampf(b.x - 5.5, -20, 20), b.y - 12.0)
			"U": want = Vector2(clampf(b.x + 6.0, -20, 20), b.y - 11.0)
			"HL", "LJ": want = Vector2(r[1].x, b.y)
			"BJ": want = Vector2(clampf(b.x * 0.4, -10, 10), maxf(los + 20.0, b.y + 12.0))
			"FJ": want = Vector2(r[1].x, maxf(los + 16.0, b.y + 8.0))
		r[2] = r[1]
		r[1] = (r[1] as Vector2).move_toward(want, 6.5 * dt)


static func field_of(pv: PlayView, p: Vector2) -> Vector2:
	return Vector2(p.x, pv.start_yl + p.y)


## A field spot in the camera's (possibly turned-around) coordinates; its own inverse.
func view_of_field(f: Vector2) -> Vector2:
	return Vector2(-f.x, 100.0 - f.y) if flip else f


## How big things are at this depth (1 at the camera's focus row).
func scale_at(fy: float) -> float:
	return _scale_v(100.0 - fy if flip else fy)


func _scale_v(vy: float) -> float:
	return 1.0 / maxf(0.25, 1.0 + (vy - cam.y) * PERSP)


func to_screen(f: Vector2) -> Vector2:
	return to_screen_v(view_of_field(f))


func to_screen_v(v: Vector2) -> Vector2:
	var s := _scale_v(v.y)
	return Vector2(_w / 2.0 + (v.x - cam.x) * ppy * s, _cy - (v.y - cam.y) * ppy * TILT * s)


## The nearest / farthest rows on screen, in view coordinates.
func _visible_view_y() -> Vector2:
	var far := cam.y
	while to_screen_v(Vector2(0, far)).y > -20 and far < cam.y + 140:
		far += 1.0
	var near := cam.y
	while to_screen_v(Vector2(0, near)).y < _h + 20 and near > cam.y - 60:
		near -= 1.0
	return Vector2(near, far)


## The lowest / highest field yard lines on screen.
func _visible_y() -> Vector2:
	var v := _visible_view_y()
	return Vector2(100.0 - v.y, 100.0 - v.x) if flip else v


# ================================================================ drawing

func render(g: Gfx, w: float, h: float, pv: PlayView, sim: PlaySim, game) -> void:
	_w = w
	_h = h
	_cy = h * 0.66
	if pv == null:
		return
	_seed = hash(Session.home_team.abbr) if Session.home_team != null else 0
	var shaking := _shake > 0.0
	if shaking:
		var k := 7.0 * _shake / 0.3
		g.push()
		g.translate(randf_range(-k, k), randf_range(-k, k))
	_field(g, pv, game)
	_turf_marks(g, pv, sim)
	_players(g, pv, sim)
	_draw_dust(g)
	_draw_loose(g)
	_draw_flag(g, pv, game)
	_draw_pops(g)
	if shaking:
		g.pop()


## A textured patch of the field (the texture repeats every 2 yards).
func _tex_quad(g: Gfx, x0: float, y0: float, x1: float, y1: float, tex: Texture2D) -> void:
	var a := to_screen(Vector2(x0, y0))
	var b := to_screen(Vector2(x1, y0))
	var d := to_screen(Vector2(x1, y1))
	var e := to_screen(Vector2(x0, y1))
	var uv := func(x: float, y: float) -> Vector2: return Vector2(x / 2.0, -y / 2.0)
	g.ci.draw_polygon(PackedVector2Array([a, b, d, e]), PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]),
			PackedVector2Array([uv.call(x0, y0), uv.call(x1, y0), uv.call(x1, y1), uv.call(x0, y1)]), tex)


func _quad(g: Gfx, x0: float, y0: float, x1: float, y1: float, c: Color) -> void:
	var a := to_screen(Vector2(x0, y0))
	var b := to_screen(Vector2(x1, y0))
	var d := to_screen(Vector2(x1, y1))
	var e := to_screen(Vector2(x0, y1))
	g.poly([a.x, a.y, b.x, b.y, d.x, d.y, e.x, e.y], c)


func _field(g: Gfx, pv: PlayView, game) -> void:
	var vy := _visible_y()
	# The stands, the crowd rising away from the field on both sides.
	for i in 8:
		g.rect(0, (_h + 400) * i / 8.0, _w, (_h + 400) / 8.0 + 1, Color8(26, 28, 36).lerp(Color8(40, 42, 52), i / 7.0))
	_crowd(g, _visible_view_y(), -1.0)
	_crowd(g, _visible_view_y(), 1.0)
	_sideline_area_pending = vy
	# The sideline areas and the field.
	_quad(g, -SIDE - 8.0, vy.x, SIDE + 8.0, vy.y, Color8(48, 92, 56))
	_quad(g, -SIDE - 7.6, vy.x, -SIDE - 7.4, vy.y, Color8(235, 235, 235, 140))
	_quad(g, SIDE + 7.4, vy.x, SIDE + 7.6, vy.y, Color8(235, 235, 235, 140))
	var yy := int(floor(vy.x / 5.0)) * 5
	while yy < vy.y:
		if yy >= -10 and yy < 110:
			var col := Color8(64, 130, 72) if posmod(int(yy / 5.0), 2) == 0 else Color8(57, 120, 65)
			if yy >= 100 or yy < 0:
				var t: Team = pv.def_team if yy >= 100 else pv.off_team
				if t != null:
					col = (t.primary if Gfx.luminance(t.primary) < 0.7 else t.alt).darkened(0.18)
			if yy >= 0 and yy < 100:
				_tex_quad(g, -SIDE, yy, SIDE, yy + 5, PixelSprites.grass(posmod(int(yy / 5.0), 2) == 0))
			else:
				_quad(g, -SIDE, yy, SIDE, yy + 5, col)
		yy += 5
	# End zone names, painted on the turf.
	for ez in [[-5.0, pv.off_team], [105.0, pv.def_team]]:
		var t2: Team = ez[1]
		if t2 != null and ez[0] > vy.x - 6 and ez[0] < vy.y + 6:
			var c := to_screen(Vector2(0, ez[0]))
			var s := scale_at(ez[0])
			g.push()
			g.translate(c.x, c.y)
			g.scale(s, s * TILT)
			Scorebug._t(g, "heavy", ppy * 3.0, t2.name.to_upper(), 0, 0, Color(1, 1, 1, 0.85))
			g.pop()
	# Sidelines, goal lines, end lines.
	_quad(g, -SIDE - 0.4, vy.x, -SIDE, vy.y, Color8(244, 244, 240))
	_quad(g, SIDE, vy.x, SIDE + 0.4, vy.y, Color8(244, 244, 240))
	for gl in [0.0, 100.0, -10.0, 110.0]:
		if gl > vy.x - 1 and gl < vy.y + 1:
			_quad(g, -SIDE, gl - 0.15, SIDE, gl + 0.15, Color8(250, 250, 248))
	# Yard lines every 5, hash marks every yard.
	for yl in range(maxi(1, int(vy.x)), mini(100, int(vy.y) + 1)):
		if yl % 5 == 0:
			_quad(g, -SIDE, yl - 0.09, SIDE, yl + 0.09, Color(1, 1, 1, 0.85))
		else:
			for hx in [-SIDE + 0.2, -HASH_X - 0.6, HASH_X, SIDE - 0.8]:
				_quad(g, hx, yl - 0.07, hx + 0.6, yl + 0.07, Color(1, 1, 1, 0.75))
	# Yard numbers painted on the field (sideways, like a real field).
	for yl in range(10, 100, 10):
		if yl < vy.x - 3 or yl > vy.y + 3:
			continue
		var num := str(yl if yl <= 50 else 100 - yl)
		for side in [-1.0, 1.0]:
			var np := to_screen(Vector2(side * (SIDE - 9.5), yl))
			var s2 := scale_at(yl)
			g.push()
			g.translate(np.x, np.y)
			g.scale(s2, s2 * TILT)
			g.rotate_about(0, 0, 90.0 if side < 0 else -90.0)
			Scorebug._t(g, "heavy", ppy * 1.55, num, 0, 0, Color(1, 1, 1, 0.8))
			g.pop()
	# Midfield logo.
	if 50 > vy.x - 6 and 50 < vy.y + 6 and Session.home_team != null and Session.home_team.logo() != null:
		var lg := Session.home_team.logo()
		var mp := to_screen(Vector2(0, 50))
		var s3 := scale_at(50)
		var sz := 9.0 * ppy * s3
		var sc := sz / maxf(lg.get_width(), lg.get_height())
		g.image(lg, mp.x - lg.get_width() * sc / 2.0, mp.y - lg.get_height() * sc * TILT / 2.0, lg.get_width() * sc, lg.get_height() * sc * TILT, Color(1, 1, 1, 0.5))
	# Line of scrimmage and the line to gain.
	if pv.kind == "SCRIMMAGE":
		_quad(g, -SIDE, pv.start_yl - 0.12, SIDE, pv.start_yl + 0.12, Color8(40, 110, 255, 220))
		if game != null and game.distance > 0 and pv.start_yl + game.distance < 100:
			var fd: float = pv.start_yl + game.distance
			_quad(g, -SIDE, fd - 0.12, SIDE, fd + 0.12, Color8(250, 214, 30, 230))
	_sidelines(g, vy)
	_down_markers(g, pv, game)
	# Goal posts at the back of each end zone.
	for gp in [-10.0, 110.0]:
		if gp > vy.x - 2 and gp < vy.y + 2:
			_goalpost(g, gp)


func _goalpost(g: Gfx, fy: float) -> void:
	var base := to_screen(Vector2(0, fy))
	var u := ppy * scale_at(fy)
	var col := Color8(250, 214, 40)
	g.rect(base.x - 0.12 * u, base.y - 3.4 * u, 0.24 * u, 3.4 * u, col)
	g.rect(base.x - 3.1 * u, base.y - 3.5 * u, 6.2 * u, 0.24 * u, col)
	g.rect(base.x - 3.1 * u, base.y - 9.5 * u, 0.2 * u, 6.0 * u, col)
	g.rect(base.x + 2.9 * u, base.y - 9.5 * u, 0.2 * u, 6.0 * u, col)


## The stands beyond one sideline: tiers of fans rising away from the field (aisles every
## 10 yards, a walkway every few rows), mostly in the home team's colors, some on their feet
## cheering; a padded wall in front.
func _crowd(g: Gfx, vy: Vector2, side: float) -> void:
	var home := Session.home_team
	var beat := int(Time.get_ticks_msec() / 380.0)
	var rng := RandomNumberGenerator.new()
	var step := 0.85
	var fy := ceilf(vy.y / step) * step
	# The concrete of the stands behind everything.
	var c0 := to_screen_v(Vector2(side * (SIDE + 9.0), vy.y))
	var c1 := to_screen_v(Vector2(side * (SIDE + 9.0), vy.x))
	var edge := 0.0 if side < 0 else _w
	g.poly([c0.x, c0.y - 40, edge, c0.y - 400, edge, c1.y + 200, c1.x, c1.y], Color8(58, 60, 70))
	while fy >= vy.x - 2.0:
		var s := _scale_v(fy)
		var u := ppy * s
		var aisle := posmod(int(round(fy)), 10) == 0
		for tier in range(13, -1, -1):
			if tier % 5 == 4:
				continue                       # walkway
			var p := to_screen_v(Vector2(side * (SIDE + 9.6 + tier * 1.05), fy))
			p.y -= tier * u * 0.5
			if p.x < -u or p.x > _w + u or p.y < -u * 2 or p.y > _h + u:
				continue
			if aisle:
				g.rect(p.x - 0.45 * u, p.y - 0.4 * u, 0.9 * u, 0.4 * u, Color8(84, 86, 96))
				continue
			rng.seed = _seed + int(fy * 13.0) * 31 + tier * 7 + (0 if side < 0 else 5003)
			var shirt := Color.from_hsv(rng.randf(), rng.randf_range(0.3, 0.75), rng.randf_range(0.45, 0.92))
			if home != null and rng.randf() < 0.62:
				shirt = (home.primary if rng.randf() < 0.72 else home.secondary).lightened(rng.randf_range(-0.12, 0.12))
			var skin: Color = PixelSprites.SKIN[rng.randi_range(0, 2)][0]
			var hair: Color = [Color8(30, 22, 16), Color8(80, 50, 30), Color8(190, 160, 100), Color8(22, 22, 22), shirt][rng.randi_range(0, 4)]
			var standing := rng.randf() < 0.35 or (beat + tier + int(fy)) % 7 == 0
			var cheer := standing and (beat + rng.randi_range(0, 3)) % 2 == 0
			var top := p.y - (1.05 if standing else 0.8) * u
			# Seat back, shirt, head (hair or a cap), arms up when cheering.
			g.rect(p.x - 0.4 * u, p.y - 0.42 * u, 0.8 * u, 0.42 * u, Color8(40, 42, 50))
			g.rect(p.x - 0.3 * u, top + 0.3 * u, 0.6 * u, p.y - top - 0.3 * u, shirt)
			g.rect(p.x - 0.17 * u, top, 0.34 * u, 0.3 * u, skin)
			g.rect(p.x - 0.18 * u, top - 0.06 * u, 0.36 * u, 0.12 * u, hair)
			if cheer:
				g.rect(p.x - 0.42 * u, top - 0.25 * u, 0.12 * u, 0.6 * u, shirt.darkened(0.1))
				g.rect(p.x + 0.3 * u, top - 0.25 * u, 0.12 * u, 0.6 * u, shirt.darkened(0.1))
		fy -= step
	# The padded wall along the front of the stands, in the home team's color.
	var wall_x := SIDE + 8.6
	var top_a := to_screen_v(Vector2(side * wall_x, vy.y))
	var top_b := to_screen_v(Vector2(side * wall_x, vy.x))
	var wc: Color = home.primary.darkened(0.25) if home != null else Color8(40, 50, 90)
	var hs := ppy * 1.1
	g.poly([top_a.x, top_a.y - hs * _scale_v(vy.y), top_b.x, top_b.y - hs * _scale_v(vy.x), top_b.x, top_b.y, top_a.x, top_a.y], wc)
	g.poly([top_a.x, top_a.y - hs * _scale_v(vy.y), top_b.x, top_b.y - hs * _scale_v(vy.x), top_b.x, top_b.y - hs * _scale_v(vy.x) * 0.8, top_a.x, top_a.y - hs * _scale_v(vy.y) * 0.8], wc.lightened(0.2))


## Each team's players standing along its sideline (between the 25s), facing the field.
func _sidelines(g: Gfx, vy: Vector2) -> void:
	for side in [-1.0, 1.0]:
		var t: Team = Session.home_team if side < 0 else Session.away_team
		if t == null:
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(t.abbr) + 5
		var yl := 28.0
		var group := []
		while yl < 72.0:
			var fy := yl + rng.randf_range(-0.4, 0.4)
			var f := Vector2(side * (SIDE + rng.randf_range(3.0, 6.5)), fy)
			var tone := rng.randi_range(0, 2)
			var num := str(rng.randi_range(1, 99))
			if fy > vy.x - 2 and fy < vy.y + 2:
				group.append([f, tone, num])
			yl += rng.randf_range(1.2, 2.4)
		if not flip:
			group.reverse()           # far ones first
		for e in group:
			_draw_sprite(g, e[0], t, t == Session.home_team, e[1], "side", "side_stand", "side_down", 0, false, (side > 0) != flip, e[2], 0.0)


# ================================================================ players

func _players(g: Gfx, pv: PlayView, sim: PlaySim) -> void:
	var t := pv.t
	var playing: bool = pv.phase == PlayView.Phase.PLAY
	var same_sim: bool = sim != null and is_same(sim.frames, pv._frames)
	var list := []
	for i in pv.actors.size():
		list.append([pv.actors[i], i, view_of_field(field_of(pv, pv.actors[i].pos)).y])
	for l in pv.leavers:
		list.append([l, -1, view_of_field(field_of(pv, l.pos)).y])
	for r in refs:
		list.append([r, -2, view_of_field(r[1] as Vector2).y])
	list.sort_custom(func(a, b): return a[2] > b[2])        # far ones first
	var holder_i: int = pv._holder_i if playing else -1
	var set_phase: bool = pv.phase == PlayView.Phase.PRESNAP
	for e in list:
		if e[1] == -2:
			_draw_official(g, e[0], pv)
			continue
		var a: PlayView.Actor = e[0]
		var i: int = e[1]
		var act := _act_now(i)
		var live_i: bool = playing and same_sim and i >= 0 and i < sim.agents.size()
		var opp := -1
		if live_i:
			var ag: SimAgent = sim.agents[i]
			if ag.engaged != null and ag.engaged.idx < pv.actors.size():
				opp = ag.engaged.idx
			if act[0] == "":
				if ag.rush_move != "" and ag.rush_move != "spin" and sim.t < ag.rush_move_at + 0.05:
					# Setting up a move: the windup.
					var span: float = maxf(0.05, ag.rush_move_at - ag.rush_move_start)
					act = ["wind_" + ag.rush_move, clampf((sim.t - ag.rush_move_start) / span, 0.0, 1.0), 0.0]
				elif opp >= 0:
					act = ["block", 0.0, 0.0]          # hand fighting
		if act[0] == "" and live_i:
			act = _act_of(sim, i, t)
		var fall := _fall_of(i)
		if fall.is_empty() and live_i and _down_of(sim, i, t):
			fall = [90.0, 1.0, Vector2.ZERO, 1.0]
		var face := Vector2(a.face.y * pv.dir, -a.face.x * pv.dir)
		if face.length() < 0.1:
			face = Vector2(0, -1) if a.off else Vector2(0, 1)
		# The player you control turns the moment you push the stick.
		if playing and sim != null and sim.live and sim.human != null and sim.human.idx == i and sim.inp.move.length() > 0.3:
			face = Vector2(sim.inp.move.x, -sim.inp.move.y)
		# The quarterback: in the pocket he keeps his eyes (and shoulders) downfield with the ball
		# up at his chest, even dropping back or sliding; throwing, he turns to his target.
		if live_i and not sim.windup.is_empty() and sim.windup.qb == sim.agents[i]:
			var wl: float = maxf(0.05, float(sim.windup.release) - float(sim.windup.start))
			act = ["windup", clampf((sim.t - float(sim.windup.start)) / wl, 0.0, 1.0), 0.0]
		if act[0] in ["windup", "release"] and _aim.has(i):
			var to_t: Vector2 = _aim[i] - field_of(pv, a.pos)
			if to_t.length() > 0.3:
				face = Vector2(to_t.x, -to_t.y)
		elif live_i and sim.qb != null and sim.agents[i] == sim.qb and sim.holder == sim.qb and not sim.scrambling \
				and not sim.is_run and sim.ball_state == "held" and sim.windup.is_empty():
			face = Vector2(0, -1)
			if act[0] == "":
				act = ["pocket", 0.0, 0.0]
		# On a block: square up to the man in front of him.
		if opp >= 0:
			var to_o := field_of(pv, pv.actors[opp].pos) - field_of(pv, a.pos)
			if to_o.length() > 0.2:
				face = Vector2(to_o.x, -to_o.y)
		# Going up for the ball: he looks for it and gets his hands up.
		if act[0] == "" and i >= 0 and _now - float(_reach.get(i, -9.0)) < 0.12 and _fx_sim != null and _fx_sim.air.has("to"):
			# Hands up to where the ball will be: over his head, at his chest, down low.
			var h1: float = float(_fx_sim.air.get("h1", 2.4))
			var tgt = _fx_sim.air.get("target")
			var mine: bool = tgt is SimAgent and tgt.idx == i
			var lvl := "high" if h1 > (2.15 if mine else 1.7) else ("low" if h1 < 1.0 and mine else "chest")
			act = ["reach_" + lvl, 0.5, 0.0]
			var tf := field_of(pv, _fx_sim.air.to) - field_of(pv, a.pos)
			if tf.length() > 0.4:
				face = Vector2(tf.x, -tf.y)
		if flip:
			face = -face
		var stance := ""
		if (set_phase or (playing and t < 0.12)) and pv.kind == "SCRIMMAGE":
			if a.role in ["OL", "DL"]:
				stance = "three"
			elif a.role in ["LB", "CB", "NB", "S", "RB", "X", "Y", "Z", "H", "A", "F"]:
				stance = "ready"
		var fpos := field_of(pv, a.pos)
		_draw_off.erase(i)
		if opp >= 0:
			# Rushers work a shoulder, not the whole man: draw the pair a little offset so the
			# rusher's hands are visible beside the blocker (the camera's behind the offense).
			var ox: float = a.pos.x - pv.actors[opp].pos.x
			var sd := signf(ox) if absf(ox) > 0.05 else (signf(a.home.x) if a.home.x != 0.0 else 1.0)
			if a.off:
				sd = -signf(pv.actors[opp].pos.x - a.pos.x) if absf(ox) > 0.05 else -(signf(pv.actors[opp].home.x) if pv.actors[opp].home.x != 0.0 else 1.0)
			fpos.x += sd * (0.8 if not a.off else 0.25)
			_draw_off[i] = Vector2(sd * (0.8 if not a.off else 0.25), 0)
		draw_player(g, fpos, face.normalized(), a, act[0], act[1], fall, i == holder_i and i >= 0, stance,
				float(act[2]) if act.size() > 2 else 0.0)
	if (holder_i < 0 or not playing) and _loose.is_empty():
		var lift: float = pv._ball_h if playing else 0.0
		var tee: bool = pv.kind == "KICKOFF" and pv.phase != PlayView.Phase.AFTER and lift < 0.1 \
				and (not (playing and _kicked) or pv.ball_pos.length() < 0.6)
		_football(g, field_of(pv, pv.ball_pos), lift, pv.kind in ["KICKOFF", "FG", "XP"] and playing, tee)


func _act_of(sim: PlaySim, i: int, t: float) -> Array:
	var best := ""
	var bt := -INF
	for e in sim.events:
		var who = e.get("who")
		if not (who is SimAgent) or who.idx != i:
			continue
		var et: float = e.t
		if et > t:
			break
		var act: String = {"throw": "throw", "catch": "catch", "interception": "catch", "juke": "juke", "spin": "spin",
				"stiff": "stiff", "hurdle": "hurdle", "dive": "dive", "swat": "swat", "hit": "tackle"}.get(e.type, "")
		if act != "" and et >= bt:
			best = act
			bt = et
	if best == "":
		var tk = sim.result.get("tackler")
		if sim.dead and tk is SimAgent and tk.idx == i and t >= sim.t - 0.25:
			return ["tackle", clampf((t - (sim.t - 0.25)) / 0.6, 0.0, 1.0)]
		return ["", 0.0]
	var prog: float = (t - bt) / float(ACT_LEN.get(best, 0.4))
	if prog > 1.0:
		return ["", 0.0]
	return [best, prog]


func _down_of(sim: PlaySim, i: int, t: float) -> bool:
	if not sim.dead or t < sim.t - 0.05:
		return false
	var c = sim.result.get("carrier_agent")
	var tk = sim.result.get("tackler")
	return (c is SimAgent and c.idx == i and sim.result.get("how", "") in ["tackle", "sack"]) or (tk is SimAgent and tk.idx == i)


## Where the top of a player's head is on screen (for icons and labels).
func head_of(f: Vector2) -> Vector2:
	return to_screen(f) - Vector2(0, HEIGHT_YD * ppy * scale_at(f.y))


const SPIN_VIEWS := ["back", "back34", "side", "front34", "front", "front34", "side", "back34"]


const SECTORS := [["back", false], ["back34", false], ["side", false], ["front34", false], ["front", false],
		["front34", true], ["side", true], ["back34", true]]


## Which of the 8 sprite directions a facing shows: [view, mirrored, sector]. `face` is in screen
## terms (x = right, y = toward the camera); the angle is judged as it looks on the tilted screen.
## `prev` (the sector he was drawn in) adds some stickiness so he doesn't flicker on a boundary.
static func view_of(face: Vector2, prev: int = -1) -> Array:
	var s := Vector2(face.x, face.y * TILT)
	if s.length() < 0.01:
		return ["back", false, 0] if prev < 0 else SECTORS[prev] + [prev]
	var ang := fposmod(rad_to_deg(atan2(s.x, -s.y)), 360.0)         # 0 = up the screen, clockwise
	var sec := int(round(ang / 45.0)) % 8
	if prev >= 0 and sec != prev:
		var off := absf(fposmod(ang - prev * 45.0 + 180.0, 360.0) - 180.0)
		if off < 22.5 + 9.0:
			sec = prev
	return SECTORS[sec] + [sec]


## One player as a pixel-art sprite: seen from the back (facing upfield), the front (facing the
## camera) or the side, with the frame for what he's doing.
func draw_player(g: Gfx, f: Vector2, face: Vector2, a: PlayView.Actor, act: String, prog: float, fall: Array, has_ball: bool,
		stance: String = "", extra: float = 0.0) -> void:
	var tm: Team = a.team
	if tm == null:
		return
	var vf := view_of(face, a.vsec)
	a.vsec = vf[2]
	var view: String = vf[0]
	var flip: bool = vf[1]
	if act == "spin":
		var q := int(prog * 8.0) % 8
		view = SPIN_VIEWS[q]
		flip = q > 4
	elif act == "kick":
		view = "back34"           # the plant and the swing, a quarter turn from behind
	var fb := PixelSprites.arm_prefix(view) == "fb"
	var pre := PixelSprites.arm_prefix(view)
	var running := a.speed > 0.9
	var legs := PixelSprites.stand_legs(view)
	var arms := pre + "_down"
	var drop := 0
	if running:
		var rf := PixelSprites.run_frame(view, int(a.gait))
		legs = rf[0]
		arms = rf[1]
		drop = rf[2]
	match stance:
		"three":
			drop = 3
			legs = "fb_crouch" if fb else "side_stand"
			arms = pre + "_stance"
		"ready":
			drop = 1
	var lift := 0.0
	var off_x := 0.0
	var hold := ""                  # the ball in his hands (a catch), not tucked yet
	var rot_dive := 0.0
	match act:
		"throw":
			arms = pre + ("_throw_back" if prog < 0.45 else "_throw_fwd")
		"pocket":
			arms = pre + "_catch_chest"               # both hands on it, up by the numbers
			hold = "catch_chest"
		"windup":
			# Ball up from the chest to his ear, front foot striding at the target.
			if prog < 0.25:
				arms = pre + "_catch_chest"
				hold = "catch_chest"
			else:
				arms = pre + "_throw_back"
				hold = "throw_" + pre                      # cocked by his ear
				legs = ("back_run" if view.begins_with("back") else "front_run") if fb else "side_run0"
		"release":
			arms = pre + ("_throw_fwd" if prog < 0.6 else "_down")
			if prog < 0.55:
				legs = ("back_run_m" if view.begins_with("back") else "front_run_m") if fb else "side_run3"
		# ---- catching: the hands go where the ball is, then he tucks it ----
		"catch", "c_chest":
			if prog < 0.35:
				arms = pre + "_catch_chest"
				hold = "catch_chest"
		"c_high", "c_shoulder":
			if prog < 0.38:
				arms = pre + "_catch_high"
				hold = "catch_high"
				if act == "c_high":
					lift = sin(prog / 0.38 * PI) * 0.12
		"c_high_point":
			if prog < 0.45:
				arms = pre + "_catch_high"
				hold = "catch_high"
			lift = sin(minf(prog * 1.4, 1.0) * PI) * 0.5      # went up and got it
		"c_low":
			if prog < 0.38:
				arms = pre + "_catch_low"
				hold = "catch_low"
				drop = 2
		"c_onehand":
			if prog < 0.45:
				arms = pre + "_onehand"
				hold = "onehand"
				lift = sin(prog / 0.45 * PI) * 0.15
		"c_toe_tap":
			if prog < 0.55:
				arms = pre + "_catch_chest"
				hold = "catch_chest"
				legs = PixelSprites.stand_legs(view)        # both feet down, dragging the toes
				drop = 1
		"c_dive":
			arms = pre + "_catch_high"
			rot_dive = 82.0 * (extra if extra != 0.0 else 1.0) * minf(1.0, prog * 4.0)
			lift = sin(minf(prog * 2.5, 1.0) * PI) * 0.3
		"pick":
			if prog < 0.5:
				arms = pre + "_catch_high"
				hold = "catch_high"
			lift = sin(minf(prog * 1.6, 1.0) * PI) * 0.4
		"reach", "reach_chest":
			arms = pre + "_catch_chest"
		"reach_high":
			arms = pre + "_catch_high"
			lift = 0.08
		"reach_low":
			arms = pre + "_catch_low"
			drop = 1
		"swat":
			arms = pre + "_up"
			lift = sin(minf(prog * 1.6, 1.0) * PI) * 0.35
		"drop":
			arms = pre + ("_up" if prog < 0.3 else "_down")
			off_x = sin(prog * PI * 3.0) * 0.12
		"stiff":
			arms = pre + "_stiff"
		"hurdle":
			legs = "fb_tuck" if fb else "side_tuck"
			arms = pre + "_up"
			lift = sin(prog * PI) * 0.75
		"kick":
			legs = "side_kick" if prog < 0.7 else legs
			arms = pre + "_swing_b"
		"juke":
			off_x = sin(prog * PI) * 0.5 * (1.0 if face.x >= 0 else -1.0) * (-1.0 if self.flip else 1.0)
		# ---- the line ----
		"block":
			if a.off:
				# Pass set: sitting down in his stance, hands inside.
				arms = pre + "_punch"
				if not running:
					drop = 2
					legs = "fb_crouch" if fb else legs
			else:
				# Hand fighting: punching and chopping at the blocker's hands.
				var beat := int(_now * 5.0 + a.home.x * 1.7) % 3
				arms = pre + ["_punch", "_chop", "_punch"][beat]
				drop = 1
		"wind_swim", "wind_rip":
			arms = pre + ("_punch" if prog < 0.45 else ("_swim" if act == "wind_swim" else "_rip"))
			drop = 1
		"wind_club":
			arms = pre + ("_punch" if prog < 0.35 else "_club")
		"wind_chop":
			arms = pre + ("_punch" if prog < 0.35 else "_chop")
		"wind_cross_chop":
			arms = pre + ("_punch" if prog < 0.3 else "_cross")
		"wind_bull":
			arms = pre + "_bull"
			drop = 1 + int(prog * 2.0)            # sinking his hips
		"wind_long_arm":
			arms = pre + ("_punch" if prog < 0.4 else "_longarm")
			drop = 1
		"rm_swim":
			arms = pre + ("_swim" if prog < 0.6 else "_punch")
		"rm_rip":
			arms = pre + ("_rip" if prog < 0.6 else "_punch")
		"rm_club":
			arms = pre + "_club"
		"rm_chop":
			arms = pre + "_chop"
		"rm_cross_chop":
			arms = pre + "_cross"
		"rm_bull":
			arms = pre + "_bull"
			drop = 2
		"rm_long_arm":
			arms = pre + "_longarm"
			drop = 1
		"stoned":
			# Stuffed: knocked back a step.
			arms = pre + "_punch"
			off_x = sin(prog * PI) * 0.18 * extra
		"anchor":
			arms = pre + "_punch"
			drop = 2
			if fb and not running:
				legs = "fb_crouch"
		"driven":
			# Bull rushed: on his heels, getting walked back, arms still locked out.
			arms = pre + "_punch"
			off_x = sin(prog * PI * 6.0) * 0.06
	if a.bounce > 0.0:
		arms = pre + "_up"
		lift = absf(sin(Time.get_ticks_msec() / 1000.0 * 10.0 + a.home.x)) * 0.3
	var tone := 0
	if a.player != null:
		tone = int(posmod(hash(a.player.name), 3))
	var num := str(a.player.number) if a.player != null else ""
	var rot := 0.0
	if rot_dive != 0.0:
		rot = rot_dive
		hold = ""
	if act == "beaten":
		# Beat: lunging at air as the rusher goes by, then catching himself.
		arms = pre + "_punch"
		rot = 24.0 * extra * sin(minf(prog * 1.6, 1.0) * PI)
		off_x = 0.25 * extra * sin(minf(prog * 1.6, 1.0) * PI) * (-1.0 if self.flip else 1.0)
	elif act == "driven":
		rot = -7.0 * extra * sin(prog * PI)
	var sy := 1.0
	var ground := 0.0
	if not fall.is_empty():
		rot = fall[0]
		sy = fall[1]
		f += fall[2]
		ground = fall[3]
		lift = 0.0
		hold = ""
		if absf(rot) < 30.0 and arms.ends_with("_down"):
			arms = pre + "_up"                    # arms out to break the fall
	elif act in ["dive", "tackle"]:
		# Launch, fly flat with the arms out, hit the turf.
		var e := minf(1.0, prog * 3.0)
		rot = (82.0 if face.x >= 0 else -82.0) * (1.0 - (1.0 - e) * (1.0 - e))
		arms = pre + "_catch_high"
		lift = sin(minf(prog * 1.4, 1.0) * PI) * 0.35
		ground = absf(rot) / 90.0
	_draw_sprite(g, f + Vector2(off_x, 0), tm, tm == Session.home_team, tone, view, legs, arms, drop,
			has_ball and act != "throw" and act != "windup" and hold == "", flip, num, lift, rot, hold, sy, ground)


# ================================================================ play effects

func _fx_update(pv: PlayView, sim: PlaySim, dt: float) -> void:
	_now += dt
	_shake = maxf(0.0, _shake - dt)
	if sim != null and not is_same(sim, _fx_sim):
		_fx_sim = sim
		_fx_seen = 0
		_fx_done = false
		_kicked = false
		_acts.clear()
		_downs.clear()
		_reach.clear()
		_aim.clear()
		_loose = {}
	if _fx_sim != null and pv != null:
		var ev: Array = _fx_sim.events
		while _fx_seen < ev.size():
			_on_event(ev[_fx_seen], pv)
			_fx_seen += 1
		if _fx_sim.dead and not _fx_done:
			_fx_done = true
			_on_whistle(_fx_sim, pv)
		# Who's going up for the ball as it comes down.
		if not _fx_sim.dead and _fx_sim.ball_state == "air" and _fx_sim.air.has("t1"):
			var left: float = float(_fx_sim.air.t1) - _fx_sim.t
			var kind: String = _fx_sim.air.get("kind", "")
			if left < 0.65 and kind != "pitch":
				var to: Vector2 = _fx_sim.air.to
				var near: float = 2.6 if kind == "pass" else 1.6
				for ag in _fx_sim.agents:
					if ag.down:
						continue
					if ag.pos.distance_to(to) < near and (kind == "pass" or ag.role in ["KR", "PR", "RU", "J"]):
						_reach[ag.idx] = _now
	_loose_step(dt)
	_pops = _pops.filter(func(p): return _now - p.t0 < (1.8 if p.big else 1.3))
	_dust = _dust.filter(func(d): return _now - d.t0 < 0.6)


func _act(i: int, name: String, length: float, extra := 0.0) -> void:
	if i >= 0:
		_acts[i] = [name, _now, length, extra]


func _act_now(i: int) -> Array:
	if i >= 0 and _acts.has(i):
		var e: Array = _acts[i]
		var prog: float = (_now - e[1]) / e[2]
		if prog <= 1.0:
			return [e[0], prog, e[3]]
	return ["", 0.0, 0.0]


## A tackled player's lean (degrees, signed): he goes down fast, stays down a beat, gets up.
## A tackled player going down: [roll (deg), length (1 standing .. +-TILT lying toward / away
## from the camera), slide (field yards), how far down (0..1)], or [] when he's up. He's
## driven a step, goes down fast, stays down a beat, gets up.
func _fall_of(i: int) -> Array:
	if i < 0 or not _downs.has(i):
		return []
	var d: Array = _downs[i]
	var el: float = _now - d[0]
	if el < 0.0 or el > 1.9:
		return []
	var amt := 0.0
	if el < 0.1:
		amt = el / 0.1 * 0.12                         # driven back / stumbling
	elif el < 0.38:
		var e := (el - 0.1) / 0.28
		amt = 0.12 + 0.88 * e * e                     # gravity takes over
	elif el < 1.5:
		amt = 1.0 + (0.06 * sin((el - 0.38) * 40.0) * exp(-(el - 0.38) * 12.0))      # hits and settles
	else:
		amt = 1.0 - (el - 1.5) / 0.4                  # up again
	amt = clampf(amt, 0.0, 1.05)
	var dir: Vector2 = d[1]
	if flip:
		dir = -dir
	if dir.length() < 0.01:
		dir = Vector2(1, 0)
	dir = dir.normalized()
	var roll := rad_to_deg(asin(clampf(dir.x, -1.0, 1.0))) * amt
	var lie_len: float = lerpf(1.0, TILT * 0.85, dir.y) if dir.y >= 0.0 else lerpf(1.0, -TILT * 0.85, -dir.y)
	var sy := lerpf(1.0, lie_len, minf(amt, 1.0))
	var slide_amt := minf(el / 0.38, 1.0) if el < 1.5 else maxf(0.0, 1.0 - (el - 1.5) / 0.4)
	var slide: Vector2 = Vector2(d[1].x, d[1].y) * float(d[2]) * slide_amt
	return [roll, sy, slide, minf(amt, 1.0)]


func _pop(text: String, color: Color, f: Vector2, big: bool = false) -> void:
	# The same word twice in a row (two rushers, a repeated event) shows once, and words
	# that land near each other stack instead of printing on top of one another.
	var lift := 0.0
	for q in _pops:
		var near: bool = (q.f as Vector2).distance_to(f) < 8.0
		if q.text == text and near and _now - q.t0 < 0.8:
			return
		if near and _now - q.t0 < (1.8 if q.big else 1.3) - 0.25:
			# Sit one line above where that word is now (they all rise at the same rate).
			var gap := 1.9 if (big or q.big) else 1.25
			lift = maxf(lift, float(q.get("lift", 0.0)) + (_now - q.t0) * 0.9 + gap)
	_pops.append({text = text, color = color, f = f, t0 = _now, big = big, lift = minf(lift, 6.0)})


func _on_event(e: Dictionary, pv: PlayView) -> void:
	var who = e.get("who")
	var i: int = who.idx if who is SimAgent else -1
	var at: Vector2 = field_of(pv, who.pos) if who is SimAgent else field_of(pv, e.get("ball", pv.ball_pos))
	match e.type:
		"windup":
			_aim[i] = field_of(pv, e.get("to", Vector2(0, 10)))     # (the windup itself is read off the sim)
		"throw":
			_act(i, "release", 0.34)                     # the follow-through
			if _fx_sim != null and _fx_sim.air.has("to"):
				_aim[i] = field_of(pv, _fx_sim.air.to)
		"catch":
			var style: String = e.get("style", "chest")
			var sd: float = float(e.get("side", 1.0)) * (-1.0 if flip else 1.0)
			_act(i, "c_" + style, 0.5 if style == "dive" else 0.6, sd)
			var contested: bool = float(e.get("dd", 9.0)) < 1.6
			var words: String = {"dive": "DIVING CATCH!", "onehand": "ONE-HANDED!", "toe_tap": "TOE TAP!", "high_point": "HIGH-POINTED!",
					"shoulder": "OVER THE SHOULDER"}.get(style, "CONTESTED CATCH!" if contested else "CATCH")
			var big: bool = contested or style in ["dive", "onehand", "toe_tap", "high_point"]
			_pop(words, Color8(120, 230, 120) if big else Color.WHITE, at, big)
		"interception":
			_act(i, "pick", 0.75)
			_pop("INTERCEPTED!", Color8(255, 70, 60), at, true)
			_shake = 0.25
		"pbu":
			_act(i, "swat", 0.5)
			var tg = e.get("target")
			if tg is SimAgent:
				_act(tg.idx, "drop", 0.45)
			_pop("PASS BROKEN UP", Color8(255, 170, 50), at, true)
			_loose_from(e, pv, "pbu")
		"drop":
			_act(i, "drop", 0.6)
			_pop("DROPPED!", Color8(200, 200, 210), at, true)
			_loose_from(e, pv, "drop")
		"incomplete":
			_pop("THROWN AWAY" if e.get("thrown_away", false) else "INCOMPLETE", Color.WHITE, field_of(pv, e.get("ball", pv.ball_pos)))
			_loose_from(e, pv, "inc")
		"swat":
			_act(i, "swat", 0.45)
		"beat":
			var bl2 = e.get("blocker")
			if bl2 is SimAgent and _act_now(bl2.idx)[0] == "":
				_act(bl2.idx, "beaten", 0.6, _side_of(who, bl2, pv))
		"juke", "spin", "stiff", "hurdle", "dive":
			_act(i, e.type, float(ACT_LEN.get(e.type, 0.45)))
		"hit":
			_act(i, "tackle", 0.6)
		"big_hit":
			_act(i, "tackle", 0.6)
			var c = e.get("carrier")
			var cf: Vector2 = field_of(pv, c.pos) if c is SimAgent else at
			_pop("BIG HIT!", Color8(255, 120, 40), cf, true)
			_dust.append({f = cf, t0 = _now})
			_shake = 0.3
		"missed_tackle":
			_act(i, "dive", 0.5)
			var c2 = e.get("carrier")
			if c2 is SimAgent:
				_pop("BROKEN TACKLE", Color8(120, 220, 255), field_of(pv, c2.pos))
		"fumble":
			_pop("FUMBLE!", Color8(255, 70, 60), at, true)
			_dust.append({f = at, t0 = _now})
			_shake = 0.25
		"kick_wind":
			_act(i, "kick", 0.45)
		"kick", "punt":
			_kicked = true
		"fielded":
			_act(i, "c_high", 0.5)
		"muff":
			_pop("MUFFED!", Color8(255, 70, 60), at, true)
		"rush_move":
			var mv: String = e.get("move", "")
			var won: bool = e.get("won", false)
			var bl = e.get("blocker")
			var power: bool = mv in ["bull", "long_arm"]
			if mv == "spin":
				_act(i, "spin", 0.45)
			else:
				_act(i, "rm_" + mv, 0.6 if power else 0.4)
			if bl is SimAgent:
				if won:
					# The blocker: driven back on his heels, or lunging at air as he goes by.
					_act(bl.idx, "driven" if power else "beaten", 0.7 if power else 0.6, _side_of(who, bl, pv))
				else:
					_act(bl.idx, "anchor", 0.4)
					if mv != "spin":
						_act(i, "stoned", 0.35, -_side_of(who, bl, pv))
			if _fx_sim != null and is_same(who, _fx_sim.human):
				var nm: String = PlaySim.RUSH_NAMES.get(mv, mv.to_upper())
				_pop(nm + "!" if won else nm + ": STONED", Color8(120, 230, 120) if won else Color8(190, 190, 200), at, false)


## Which side of the blocker (on screen) the rusher is: +1 right, -1 left.
func _side_of(rusher, blocker, pv: PlayView) -> float:
	if not (rusher is SimAgent) or not (blocker is SimAgent):
		return 1.0
	var dx: float = to_screen(field_of(pv, rusher.pos)).x - to_screen(field_of(pv, blocker.pos)).x
	return 1.0 if dx >= 0.0 else -1.0


func _on_whistle(sim: PlaySim, pv: PlayView) -> void:
	var res: Dictionary = sim.result
	var how: String = res.get("how", "")
	if how != "tackle" and how != "sack":
		return
	var c = res.get("carrier_agent")
	var tk = res.get("tackler")
	if not (c is SimAgent):
		return
	var dx := 1.0
	if tk is SimAgent:
		dx = signf(c.pos.x - tk.pos.x)
		if dx == 0.0:
			dx = 1.0
	if flip:
		dx = -dx
	var cur := _act_now(c.idx)
	if cur[0] == "c_dive":
		dx = signf(float(cur[2])) if float(cur[2]) != 0.0 else 1.0       # laid out toward the ball
	# Which way he goes down (field terms; _fall_of turns it for the camera).
	var style: String = res.get("tackle_style", "wrap")
	var fd: Vector2 = res.get("fall_dir", Vector2.ZERO)
	if fd == Vector2.ZERO:
		fd = Vector2(dx * (-1.0 if flip else 1.0), 0.15)            # a diving catch, a dive forward
	var slide: float = {"big": 1.3, "drag": 0.55, "shoestring": 0.7, "forward": 0.5, "sack": 0.45}.get(style, 0.35)
	_downs[c.idx] = [_now, fd.normalized(), slide]
	if tk is SimAgent:
		var to_c: Vector2 = (c.pos - tk.pos).normalized() if c.pos.distance_to(tk.pos) > 0.05 else fd
		if style == "shoestring":
			_downs[tk.idx] = [_now - 0.05, to_c, 0.5]                # laid out at his ankles
		else:
			_downs[tk.idx] = [_now + 0.05, (fd * 0.6 + to_c * 0.4).normalized(), slide * 0.8]       # goes down with him
	for o in res.get("assists", []):
		if o is SimAgent and randf() < 0.45:
			_downs[o.idx] = [_now + 0.1, ((c.pos - o.pos).normalized() * 0.5 + fd * 0.5).normalized(), 0.3]
	var cf := field_of(pv, c.pos)
	_dust.append({f = cf, t0 = _now})
	if how == "sack":
		_pop("SACK!", Color8(255, 70, 60), cf, true)


## The ball comes loose: knocked away, off the hands, or sailing on past everybody.
func _loose_from(e: Dictionary, pv: PlayView, how: String) -> void:
	var p0 := field_of(pv, e.get("ball", pv.ball_pos))
	var dir: Vector2 = e.get("dir", Vector2(0, 1))
	var v: Vector2
	var vh: float
	var spin := 0.0
	match how:
		"pbu":
			v = dir.rotated(randf_range(-1.6, 1.6)) * randf_range(2.0, 4.5)
			vh = randf_range(3.0, 5.5)
			spin = randf_range(700.0, 1300.0) * (1.0 if randf() < 0.5 else -1.0)
		"drop":
			v = dir * 1.2 + Vector2(randf_range(-0.8, 0.8), randf_range(-0.8, 0.8))
			vh = randf_range(1.8, 2.8)
			spin = randf_range(400.0, 800.0) * (1.0 if randf() < 0.5 else -1.0)
		_:
			v = dir * 11.0
			vh = -1.5
	var a := to_screen(p0 + dir) - to_screen(p0)
	_loose = {p = p0, h = maxf(float(e.get("h", 0.0)), 1.3), v = v, vh = vh, ang = rad_to_deg(a.angle()),
			spin = spin, t0 = _now, spiral = how == "inc"}


func _loose_step(dt: float) -> void:
	if _loose.is_empty():
		return
	var L := _loose
	L.vh -= 11.0 * dt
	L.p += L.v * dt
	L.h += L.vh * dt
	if L.h <= 0.0:
		L.h = 0.0
		if L.vh < -1.5:
			# A football bounces any which way.
			L.vh = -L.vh * 0.42
			L.v = (L.v as Vector2).rotated(randf_range(-0.9, 0.9)) * 0.55
			L.spin = randf_range(-1100.0, 1100.0)
			L.spiral = false
		else:
			L.vh = 0.0
			L.v *= exp(-dt * 5.0)
			L.spin *= exp(-dt * 4.0)
	L.ang += L.spin * dt
	if _now - L.t0 > 2.4:
		_loose = {}


func _draw_loose(g: Gfx) -> void:
	if _loose.is_empty():
		return
	var L := _loose
	var a := clampf((2.4 - (_now - L.t0)) / 0.4, 0.0, 1.0)
	_ball_at(g, L.p, L.h, L.ang, int(_now * 16.0) % 2 if L.spiral else 0, a)


var _flag_seen := -1
var _flag_t := 0.0


## A yellow flag on the turf where the foul was (it lands as the play ends).
func _draw_flag(g: Gfx, pv: PlayView, game) -> void:
	if game == null or game.flag.is_empty() or int(game.flag.snap) != game.snap_count:
		return
	var ended: bool = pv.phase == PlayView.Phase.AFTER or (pv.phase == PlayView.Phase.PLAY and pv.t >= pv.end_t - 0.25)
	if not ended:
		return
	if _flag_seen != int(game.flag.snap):
		_flag_seen = int(game.flag.snap)
		_flag_t = _now
		_pop("FLAG!", Color8(255, 214, 40), field_of(pv, game.flag.spot), true)
	var f := field_of(pv, game.flag.spot) + Vector2(0.6, 0.4)
	var p := to_screen(f)
	var u := ppy * scale_at(f.y)
	var fall := clampf((_now - _flag_t) / 0.35, 0.0, 1.0)       # tossed in, lands
	var lift := (1.0 - fall) * 2.2 * u
	g.oval(p.x - 0.35 * u, p.y - 0.08 * u, 0.7 * u, 0.16 * u, Color(0, 0, 0, 0.25 * fall))
	var cx := p.x
	var cy := p.y - lift - 0.1 * u
	g.poly([cx - 0.4 * u, cy - 0.12 * u, cx + 0.4 * u, cy - 0.2 * u, cx + 0.36 * u, cy + 0.12 * u, cx - 0.38 * u, cy + 0.16 * u], Color8(255, 214, 40))
	g.circle(cx - 0.1 * u, cy, 0.09 * u, Color8(240, 240, 240))


func _draw_dust(g: Gfx) -> void:
	for d in _dust:
		var el: float = _now - d.t0
		var p := to_screen(d.f)
		var u := ppy * scale_at((d.f as Vector2).y)
		var a := 0.45 * (1.0 - el / 0.6)
		for k in 5:
			var ang := k * 1.26 + 0.4
			var r := (0.25 + el * 2.2) * u
			var c := p + Vector2(cos(ang) * r, sin(ang) * r * 0.35 - 0.15 * u)
			g.circle(c.x, c.y, (0.22 + el * 0.5) * u, Color(0.78, 0.7, 0.55, a))


func _draw_pops(g: Gfx) -> void:
	for pp in _pops:
		var el: float = _now - pp.t0
		var life: float = 1.8 if pp.big else 1.3
		var f: Vector2 = pp.f
		var p := to_screen(f)
		var u := ppy * scale_at(f.y)
		var y := p.y - (HEIGHT_YD + (1.6 if pp.big else 1.1) + el * 0.9) * u
		var a := clampf((life - el) / 0.35, 0.0, 1.0)
		var size: float = (34.0 if pp.big else 19.0) * (1.0 + maxf(0.0, 0.18 - el) * 3.0)
		y -= float(pp.get("lift", 0.0)) * u
		var c: Color = pp.color
		c.a = a
		Scorebug._t(g, "heavy", size, pp.text, p.x, y, c, 1, 3.0)


## Rings on the turf, under the players: where the ball is coming down, and the ball carrier
## the computer is running with (the user's own player has his own ring).
func _turf_marks(g: Gfx, pv: PlayView, sim: PlaySim) -> void:
	if sim == null or sim.dead or pv.phase != PlayView.Phase.PLAY:
		return
	if sim.ball_state == "air" and sim.air.has("to") and sim.air.get("kind", "") != "pitch":
		var f := field_of(pv, sim.air.to)
		var p := to_screen(f)
		var u := ppy * scale_at(f.y)
		var pulse := 0.85 + 0.15 * sin(_now * 9.0)
		var col := Color(1, 1, 1, 0.85) if sim.air.get("kind", "") == "pass" else Color8(255, 214, 40, 220)
		g.oval_outline(p.x - 0.9 * u * pulse, p.y - 0.3 * u * pulse, 1.8 * u * pulse, 0.6 * u * pulse, col, 2.5)
		g.oval_outline(p.x - 0.45 * u, p.y - 0.15 * u, 0.9 * u, 0.3 * u, col, 1.5)
		g.oval(p.x - 0.12 * u, p.y - 0.05 * u, 0.24 * u, 0.1 * u, col)
	var c := sim.holder
	if c != null and c != sim.human and not c.down and sim.ball_state == "held":
		var f2 := field_of(pv, pv.actors[c.idx].pos) if c.idx < pv.actors.size() else field_of(pv, c.pos)
		var p2 := to_screen(f2)
		var u2 := ppy * scale_at(f2.y)
		var mine: bool = c.off == sim.human_off
		var col2 := Color8(90, 170, 255) if mine else Color8(255, 64, 56)
		g.oval_outline(p2.x - 0.85 * u2, p2.y - 0.27 * u2, 1.7 * u2, 0.54 * u2, col2, 3.0)


func _draw_official(g: Gfx, r: Array, pv: PlayView) -> void:
	var f: Vector2 = r[1]
	var mv: Vector2 = f - (r[2] as Vector2)
	var moving := mv.length() > 0.02
	var b := field_of(pv, pv.ball_pos)
	var face := (b - f).normalized() if (b - f).length() > 0.5 else Vector2(0, 1)
	face = Vector2(face.x, -face.y)
	if moving:
		face = Vector2(mv.x, -mv.y).normalized()         # face where he's jogging
	if flip:
		face = -face
	var vf := view_of(face)
	var view: String = vf[0]
	var legs := PixelSprites.stand_legs(view)
	if moving:
		legs = PixelSprites.run_frame(view, int(Time.get_ticks_msec() / 140.0))[0]
	var tex := PixelSprites.official(view, legs, PixelSprites.arm_prefix(view) + "_down", vf[1])
	var feet := to_screen(f)
	var hh := HEIGHT_YD * 0.95 * ppy * scale_at(f.y)
	if feet.y < -hh or feet.y > _h + hh or feet.x < -hh or feet.x > _w + hh:
		return
	var sw := hh * PixelSprites.W / float(PixelSprites.H)
	g.oval(feet.x - sw * 0.4, feet.y - hh * 0.06, sw * 0.8, hh * 0.12, Color(0, 0, 0, 0.28))
	g.image(tex, feet.x - sw / 2.0, feet.y - hh + hh / 24.0, sw, hh)


## The chain crew's markers on the far sideline: the down box at the line, the stick at the line to gain.
func _down_markers(g: Gfx, pv: PlayView, game) -> void:
	if pv.kind != "SCRIMMAGE" or game == null:
		return
	var x := SIDE + 2.2
	var marks := [[float(pv.start_yl), str(clampi(game.down, 1, 4))]]
	if game.distance > 0 and pv.start_yl + game.distance < 100:
		marks.append([float(pv.start_yl + game.distance), ""])
	for m in marks:
		var p := to_screen(Vector2(x, m[0]))
		var u := ppy * scale_at(m[0])
		g.rect(p.x - 0.07 * u, p.y - 2.6 * u, 0.14 * u, 2.6 * u, Color8(40, 40, 44))
		var bw := 0.75 * u
		g.rrect(p.x - bw / 2.0, p.y - 3.2 * u, bw, 0.75 * u, 0.12 * u, Color8(255, 120, 30))
		if m[1] != "":
			Scorebug._t(g, "heavy", 0.45 * u, m[1], p.x, p.y - 2.82 * u, Color.WHITE)


## Draws one sprite frame with its feet at field spot `f` (lift in yards; rot in degrees: lying / diving).
func _draw_sprite(g: Gfx, f: Vector2, tm: Team, home: bool, tone: int, view: String, legs: String, arms: String, drop: int,
		ball: bool, flip: bool, num: String, lift: float, rot: float = 0.0, hold: String = "", sy: float = 1.0, ground: float = 0.0) -> void:
	var feet := to_screen(f)
	var hh := HEIGHT_YD * ppy * scale_at(f.y)
	if feet.y < -hh or feet.y > _h + hh * 0.4 or feet.x < -hh or feet.x > _w + hh:
		return
	var px := hh / float(PixelSprites.H)
	var sw := PixelSprites.W * px
	var tex := PixelSprites.frame(tm, home, tone, view, legs, arms, drop, ball, flip)
	var ly := lift * ppy * scale_at(f.y)
	if rot != 0.0 or sy != 1.0:
		# Going down / lying on the turf: turned about the hips, which come down to the
		# ground as he falls; lying lengthwise (toward or away from us) he's foreshortened.
		var hip := feet + Vector2(0, -hh * 0.45 * (1.0 - ground * 0.85) - ly)
		var body := Vector2(0, -hh * 0.55 * sy).rotated(deg_to_rad(rot))
		var lying := ground > 0.5
		var sh_w := maxf(sw * 0.84, absf(body.x) * 2.0 * 0.9) if lying else sw * 0.84
		var sh_h := maxf(px * 3.2, absf(body.y) * 0.9) if lying else px * 3.2
		g.oval(feet.x - sh_w / 2.0 + (body.x * 0.5 if lying else 0.0), feet.y - sh_h / 2.0 + (body.y * 0.4 if lying else 0.0) - px * 0.5,
				sh_w, sh_h, Color(0, 0, 0, 0.3))
		g.push()
		g.translate(hip.x, hip.y)
		g.rotate_about(0, 0, rot)
		g.scale(1.0, sy)
		g.image(tex, -sw / 2.0, -hh * 0.55, sw, hh)
		g.pop()
		return
	g.oval(feet.x - sw * 0.42, feet.y - px * 1.6, sw * 0.84, px * 3.2, Color(0, 0, 0, 0.3 if lift < 0.2 else 0.18))
	var x := feet.x - sw / 2.0
	var y := feet.y - hh - ly + px
	g.image(tex, x, y, sw, hh)
	var arm_pose := arms.substr(arms.find("_") + 1)
	var covered := arms.ends_with("_up") or arm_pose in ["catch_chest", "catch_low", "catch_high", "punch", "bull", "club", "chop", "cross"]
	if view != "side" and num != "" and not (covered and view.begins_with("front")):
		var pal := PixelSprites.palette(tm, home, tone)
		var nc: Color = pal["T"] if home else (tm.primary if Gfx.luminance(tm.primary) < 0.75 else tm.alt)
		PixelSprites.draw_number(g, num, x, y, px, nc, drop)
	# The ball in his hands as he catches it (out front of him, so not from behind at the chest).
	if hold != "" and PixelSprites.HOLD.has(hold) and not (view.begins_with("back") and hold in ["catch_chest", "catch_low"]):
		var hp: Array = PixelSprites.HOLD[hold]
		var dx: float = float(hp[1]) * (-1.0 if flip else 1.0)
		var row: float = float(hp[0]) + (drop if hold in ["catch_chest", "catch_low"] else 0)
		var bang := -25.0 if hold == "onehand" else (-35.0 if hold.begins_with("throw") else 0.0)
		if flip:
			bang = -bang
		_ball_tex(g, Vector2(x + (PixelSprites.W / 2.0 + dx) * px, y + row * px), 7.5 * px, bang, 0, 1.0)


## The football at a spot on the field, `lift` yards in the air (with its shadow on the turf).
func _football(g: Gfx, f: Vector2, lift: float, tumble: bool = false, tee: bool = false) -> void:
	var p := to_screen(f)
	var u := ppy * scale_at(f.y)
	if tee:
		# On the tee, standing up, before the kick.
		g.poly([p.x - 0.22 * u, p.y, p.x + 0.22 * u, p.y, p.x + 0.1 * u, p.y - 0.25 * u, p.x - 0.1 * u, p.y - 0.25 * u], Color8(255, 120, 20))
		_ball_tex(g, p - Vector2(0, 0.62 * u), 0.85 * u, 90.0, 0, 1.0)
		_ball_prev = Vector2.INF
		return
	var c := p - Vector2(0, (lift + 0.25) * u * 0.95)
	var ang := 0.0
	var frame := 0
	if _ball_prev != Vector2.INF and (c - _ball_prev).length() > 0.3:
		_ball_ang = lerp_angle(_ball_ang, (c - _ball_prev).angle(), 0.5)
	if lift > 0.15:
		ang = rad_to_deg(_ball_ang)
		if tumble:
			ang = _now * 680.0                  # end over end
		else:
			frame = int(_now * 16.0) % 2       # the spiral
	else:
		ang = rad_to_deg(_ball_ang)            # on the ground: lying along its travel
	_ball_prev = c
	_ball_at(g, f, lift, ang, frame, 1.0)


## The ball at a field spot, `h` yards up, its long axis at `ang` degrees on screen.
func _ball_at(g: Gfx, f: Vector2, h: float, ang: float, frame: int, alpha: float) -> void:
	var p := to_screen(f)
	var u := ppy * scale_at(f.y)
	var k := 1.0 / (1.0 + h * 0.12)
	g.oval(p.x - 0.3 * u * k, p.y - 0.08 * u * k, 0.6 * u * k, 0.16 * u * k, Color(0, 0, 0, 0.32 * alpha * k))
	_ball_tex(g, p - Vector2(0, (h + 0.2) * u * 0.95), 0.85 * u, ang, frame, alpha)


func _ball_tex(g: Gfx, c: Vector2, length: float, ang: float, frame: int, alpha: float) -> void:
	var tex := PixelSprites.football(frame)
	var hgt := length * 0.5
	g.push()
	g.translate(c.x, c.y)
	g.rotate_about(0, 0, ang)
	g.image(tex, -length / 2.0, -hgt / 2.0, length, hgt, Color(1, 1, 1, alpha))
	g.pop()
