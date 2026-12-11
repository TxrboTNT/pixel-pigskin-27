class_name FranchiseScreen
extends Screen
## Franchise mode ("Be a GM"): the hub and its screens: supersim, schedule, standings,
## playoff bracket, league stats (with player career cards), awards and the Hall of Fame,
## player lists (free agents, re-sign, manage roster, draft room) and trades (players and
## draft picks).
##
##   up / down: W / S, arrows, D-pad      select: ENTER / SPACE, (A)      back: ESC, (B)
##   lists: A / D (LB / RB) position filter, E / (Y) second action, Q / (X) third action
##   trades: A / D (LB / RB) team, left / right: your side / theirs, Q / (X) players / picks,
##           E / (Y) propose
##   stats: A / D (LB / RB) category, Q / (X) regular season / playoffs, E / (Y) league / my team
##   player card (lists, trades, stats): R / R3 (see player_card.gd)

const BAR_W := 520.0
const FILTERS := ["ALL", "QB", "RB", "WR", "TE", "OL", "DE", "DT", "LB", "CB", "FS", "SS", "K", "P"]
const ROW_H := 30.0
## The trade deadline: no trades after this week of the regular season (or in the playoffs).
const TRADE_DEADLINE_WEEK := 9
## League stats categories: [title, sort key, columns [label, key, x]].
const STAT_CATS := [
	["PASSING", "py", [["GP", "gp", 0], ["CMP", "cmp", 60], ["ATT", "att", 125], ["PCT", "%cmp", 190], ["YDS", "py", 260],
			["Y/A", "/py/att", 345], ["TD", "ptd", 415], ["INT", "pi", 470], ["SCK", "sck", 525]]],
	["RUSHING", "ry", [["GP", "gp", 0], ["ATT", "ra", 60], ["YDS", "ry", 130], ["AVG", "/ry/ra", 215], ["TD", "rtd", 290]]],
	["RECEIVING", "rcy", [["GP", "gp", 0], ["REC", "rec", 60], ["YDS", "rcy", 130], ["AVG", "/rcy/rec", 215], ["TD", "rctd", 290]]],
	["TACKLES", "tk", [["GP", "gp", 0], ["TKL", "tk", 60], ["SACK", "sk", 130], ["INT", "di", 200]]],
	["SACKS", "sk", [["GP", "gp", 0], ["SACK", "sk", 60], ["TKL", "tk", 130], ["INT", "di", 200]]],
	["INTERCEPTIONS", "di", [["GP", "gp", 0], ["INT", "di", 60], ["TKL", "tk", 130], ["SACK", "sk", 200]]],
	["KICKING", "fgm", [["GP", "gp", 0], ["FGM", "fgm", 60], ["FGA", "fga", 125], ["PCT", "%fg", 190], ["XPM", "xpm", 260], ["XPA", "xpa", 325]]],
]

var f: Franchise
var view := "hub"
var sel := 0
var list_mode := ""
var rows: Array = []
var top := 0
var filter_i := 0
var msg := ""
var msg_ms := 0.0
var _confirm: Dictionary = {}
var partner := 1
var trade_col := 0
var trade_sel := [0, 0]
var give: Array = []
var get_list: Array = []
var _t := 0.0
var _hits: Array = []
var _card_hits: Array = []
var _hub_sel := 0
var trade_picks := false
var ss_week := 2
var stat_cat := 0
var stat_po := false
var stat_mine := false
var honors_tab := 0          # 0 awards, 1 Hall of Fame
var honors_year := 0
var card: Dictionary = {}    # a retired player's career card ({} = none)
var pcard: PlayerCard = null # the player card on screen
var _pending_sim := ""
var _pending_frames := 0
## Shown when the hub opens (the result of a game just played).
static var pending_msg := ""


func enter() -> void:
	pcard = null
	f = Franchise.current if Franchise.current != null else Franchise.load_save()
	Franchise.in_use = true
	main.play_music("theme.wav")
	view = "hub"
	sel = 0
	_hub_sel = 0
	msg_ms = 0.0
	if pending_msg != "":
		_say(pending_msg)
		pending_msg = ""
	partner = 1 if f.user_team != 1 else 2


func tick(delta_ms: float) -> void:
	_t += delta_ms / 1000.0
	if msg_ms > 0:
		msg_ms -= delta_ms
	# Supersim runs after a frame showing "SIMULATING" has been drawn.
	if _pending_sim != "":
		_pending_frames += 1
		if _pending_frames >= 3:
			var target := _pending_sim
			_pending_sim = ""
			_say(f.supersim(target, ss_week))
			view = "hub"
			sel = 0
			_hub_sel = 0


func _say(s: String) -> void:
	msg = s
	msg_ms = 4500.0


func _team() -> Team:
	return Teams.get_team(f.user_team)


# ================================================================ hub

## [label, action, badge]
func _hub_items() -> Array:
	var out := []
	match f.phase:
		"REGULAR", "PLAYOFFS":
			var gm := f.user_game()
			if f.pro_bowl_pending():
				var conf := Franchise.conference_of(f.user_team)
				out.append(["PLAY THE ALL-STAR GAME (COACH THE %s)" % conf, "pro_bowl", "AC-NC"])
				out.append(["SIM THE ALL-STAR GAME", "sim_pro_bowl", ""])
			if not gm.is_empty():
				var home := int(gm.home) == f.user_team
				var opp := Teams.get_team(int(gm.away) if home else int(gm.home))
				out.append(["PLAY GAME: %s %s" % ["VS" if home else "AT", opp.name.to_upper()], "play", ""])
				out.append(["SIM GAME", "sim_week", ""])
			else:
				out.append(["SIM " + ("BYE WEEK" if f.phase == "REGULAR" else "PLAYOFF ROUND"), "sim_week", ""])
			out.append(["ADVANCE WEEK", "supersim", ""])
			out.append(["PLAYOFF BRACKET" if f.phase == "PLAYOFFS" else "SCHEDULE", "bracket" if f.phase == "PLAYOFFS" else "schedule", ""])
			out.append(["STANDINGS", "standings", ""])
			out.append(["LEAGUE STATS", "stats", "PLAYOFFS" if f.phase == "PLAYOFFS" else ""])
			var hurt := f.players_of(f.user_team).filter(func(d): return Injuries.is_out(d)).size()
			out.append(["ROSTER & DEPTH CHART", "roster", ("%d INJURED" % hurt) if hurt > 0 else ""])
			if _trades_open():
				out.append(["TRADES: PLAYERS & PICKS", "trade", "DEADLINE" if f.week == TRADE_DEADLINE_WEEK else ""])
			out.append(["FREE AGENTS", "fa", ""])
			out.append(["AWARDS & HALL OF FAME", "honors", ""])
		"RESIGN":
			out.append(["RE-SIGN PLAYERS", "resign", str(f.expiring(f.user_team).size())])
			out.append(["MANAGE ROSTER", "manage", ""])
			out.append(["TRADES: PLAYERS & PICKS", "trade", ""])
			out.append(["LEAGUE STATS", "stats", ""])
			out.append(["AWARDS & HALL OF FAME", "honors", ""])
			out.append(["ADVANCE TO NEXT SEASON", "supersim", ""])
			out.append(["ADVANCE TO FREE AGENCY", "adv_fa", ""])
		"FREE_AGENCY":
			out.append(["SIGN FREE AGENTS", "fa", ""])
			out.append(["TRADES: PLAYERS & PICKS", "trade", ""])
			out.append(["MANAGE ROSTER", "manage", ""])
			out.append(["LEAGUE STATS", "stats", ""])
			out.append(["AWARDS & HALL OF FAME", "honors", ""])
			out.append(["ADVANCE TO NEXT SEASON", "supersim", ""])
			out.append(["ADVANCE TO THE DRAFT", "adv_draft", ""])
		"DRAFT":
			out.append(["DRAFT ROOM", "draft", "LIVE" if not f.draft_done() else ""])
			out.append(["ROSTER & DEPTH CHART", "roster", ""])
			out.append(["AWARDS & HALL OF FAME", "honors", ""])
			out.append(["ADVANCE TO NEXT SEASON", "supersim", ""])
			out.append(["FINISH THE DRAFT", "adv_pre", ""])
		"PRESEASON":
			out.append(["MANAGE ROSTER", "manage", "%d/%d" % [f.players_of(f.user_team).size(), Franchise.ROSTER_MAX]])
			out.append(["SIGN FREE AGENTS", "fa", ""])
			out.append(["TRADES: PLAYERS & PICKS", "trade", ""])
			out.append(["ROSTER & DEPTH CHART", "roster", ""])
			out.append(["AWARDS & HALL OF FAME", "honors", ""])
			out.append(["START THE %d SEASON" % (f.year + 1), "start", ""])
	out.append(["SAVE & MAIN MENU", "menu", ""])
	return out


func _trades_open() -> bool:
	if f.phase == "PLAYOFFS" or f.phase == "DRAFT":
		return false
	return f.phase != "REGULAR" or f.week <= TRADE_DEADLINE_WEEK


## Supersim targets for the phase: [label, target].
func _ss_items() -> Array:
	var out := []
	if f.phase == "REGULAR":
		out.append(["TO WEEK %d" % ss_week, "week"])
		out.append(["TO THE END OF THE REGULAR SEASON", "regular"])
	if f.phase in ["REGULAR", "PLAYOFFS"]:
		out.append(["THROUGH THE PIGSKIN BOWL", "playoffs"])
	out.append(["TO THE %d SEASON (AUTO OFFSEASON)" % (f.year + 1), "next_season"])
	return out


func _hub_action(action: String) -> void:
	match action:
		"play": _play_game()
		"sim_week":
			var gm := f.user_game()
			f.sim_week(false)
			if not gm.is_empty():
				var home := int(gm.home) == f.user_team
				var mine: int = int(gm.hs) if home else int(gm.aw)
				var theirs: int = int(gm.aw) if home else int(gm.hs)
				_say("%s %d-%d %s %s" % ["Won" if mine > theirs else ("Lost" if mine < theirs else "Tied"), mine, theirs, "vs" if home else "at",
						Teams.get_team(int(gm.away) if home else int(gm.home)).name])
			sel = 0
		"sim_season":
			while f.phase == "REGULAR":
				f.sim_week(false)
			_say("Regular season over: you finished %s." % f.record_str(f.user_team))
			sel = 0
		"sim_playoffs":
			while f.phase == "PLAYOFFS":
				f.sim_week(false)
			if not f.history.is_empty():
				_say("%s win the Pigskin Bowl." % Teams.get_team(int(f.history[0].champion)).name)
			sel = 0
		"schedule", "standings", "bracket":
			view = action
		"pro_bowl": _play_game(true)
		"sim_pro_bowl":
			f.sim_pro_bowl()
			f.save()
			var pg: Dictionary = f.awards[str(f.year)].ProBowlGame
			_say("All-Star Game: AC %d, NC %d%s" % [pg.afc, pg.nfc, (" - MVP %s" % pg.mvp.n) if pg.has("mvp") else ""])
			sel = 0
		"supersim":
			view = "supersim"
			sel = 0
			ss_week = clampi(f.week + 1, 2, Franchise.WEEKS)
		"stats":
			view = "stats"
			stat_po = f.phase == "PLAYOFFS"
			stat_mine = false
			_open_stats()
		"honors":
			view = "honors"
			honors_tab = 0
			var years := f.awards.keys()
			years.sort()
			honors_year = int(years[years.size() - 1]) if not years.is_empty() else f.year
			top = 0
			sel = 0
		"roster":
			Session.roster_team_num = f.user_team
			Session.roster_return = "franchise"
			main.go("roster")
		"trade":
			view = "trade"
			give = []
			get_list = []
			trade_sel = [0, 0]
			trade_picks = false
		"fa", "resign", "manage", "draft":
			_open_list(action)
		"adv_fa":
			f.advance_from_resign()
			sel = 0
		"adv_draft":
			f.advance_from_free_agency()
			sel = 0
		"adv_pre":
			f.advance_from_draft()
			sel = 0
		"start":
			var note := f.advance_to_season()
			_say(note if note != "" else "The %d season is here!" % f.year)
			sel = 0
		"broadcast":
			Session.next_broadcast()
			_say("Your games: " + ("the scheduled network" if Session.broadcast == "AUTO" else Tv.show_name(Session.broadcast)) + ".")
		"menu":
			f.save()
			Franchise.in_use = false
			main.go("title")


func _play_game(pro_bowl: bool = false) -> void:
	if pro_bowl:
		var mine := Franchise.conference_of(f.user_team)
		var other := "NC" if mine == "AC" else "AC"
		Session.vs_cpu = true
		Session.home_num = 0
		Session.away_num = 0
		Session.home_team = Teams.all_star("NC")
		Session.away_team = Teams.all_star("AC")
		Session.player_team = Teams.all_star(mine)
		Session.cpu_team = Teams.all_star(other)
		Session.franchise_game = true
		Session.pro_bowl = true
		Session.set_network("ESPN", "SUN")
		Session.request_new_game()
		main.go("coin")
		return
	var gm := f.user_game()
	if gm.is_empty():
		return
	var home := int(gm.home)
	var away := int(gm.away)
	Session.vs_cpu = true
	Session.home_num = home
	Session.away_num = away
	Session.home_team = Teams.get_team(home)
	Session.away_team = Teams.get_team(away)
	Session.player_team = Teams.get_team(f.user_team)
	Session.cpu_team = Teams.get_team(away if home == f.user_team else home)
	Session.franchise_game = true
	Session.pro_bowl = false
	Session.set_network(gm.get("net", Tv.default_net(away)), gm.get("day", "SUN"), gm.get("t", ""))
	Session.request_new_game()
	main.go("coin")


# ================================================================ lists

func _open_list(mode: String) -> void:
	view = "list"
	list_mode = mode
	sel = 0
	top = 0
	filter_i = 0
	_confirm = {}
	if mode == "draft":
		f.sim_draft_to_user()
	_refresh_rows()


func _refresh_rows() -> void:
	var src: Array
	match list_mode:
		"fa": src = f.free_agents
		"resign": src = f.expiring(f.user_team)
		"manage": src = f.players_of(f.user_team)
		"draft": src = f.draft_class
		_: src = []
	var flt: String = FILTERS[filter_i]
	rows = src.filter(func(d): return flt == "ALL" or d.p == flt)
	if list_mode != "draft":
		rows.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	sel = clampi(sel, 0, maxi(0, rows.size() - 1))


func _list_title() -> String:
	match list_mode:
		"fa": return "FREE AGENTS"
		"resign": return "RE-SIGN PLAYERS"
		"manage": return "MANAGE ROSTER"
		"draft": return "DRAFT ROOM"
	return ""


func _list_hint() -> String:
	var s := MenuStyle.select_cap()
	var w := Controls.alt_cap()
	var q := "[(X)]" if Controls.any_pad() else "[Q]"
	var lr := "[LB] [RB]" if Controls.any_pad() else "[A] [D]"
	match list_mode:
		"fa": return s + " Sign   " + lr + " Position   " + MenuStyle.back_cap() + " Back"
		"resign": return s + " Re-sign   " + w + " Let him go   " + lr + " Position   " + MenuStyle.back_cap() + " Back"
		"manage": return s + " Release   " + lr + " Position   " + MenuStyle.back_cap() + " Back"
		"draft": return s + " Draft him   " + w + " Sim to my pick   " + q + " Auto-pick   " + MenuStyle.back_cap() + " Back"
	return ""


static func _years_for(d: Dictionary) -> int:
	var age := int(d.age)
	return 4 if age <= 26 else (3 if age <= 29 else (2 if age <= 31 else 1))


func _list_primary() -> void:
	if rows.is_empty():
		return
	var d: Dictionary = rows[sel]
	match list_mode:
		"fa":
			_say(f.sign_free_agent(d, _years_for(d)))
		"resign":
			_say(f.resign(d, _years_for(d)))
		"manage":
			if _confirm != d:
				_confirm = d
				_say("Release %s? Select again to confirm (saves $%.1fM)." % [d.n, float(d.sal)])
				return
			f.release(f.user_team, d)
			_say("Released %s." % d.n)
		"draft":
			if f.draft_team_on_clock() != f.user_team:
				_say("You're not on the clock. Sim to your pick first.")
				return
			_say(f.draft_player(d))
			f.sim_draft_to_user()
	_confirm = {}
	_refresh_rows()


func _list_secondary() -> void:
	match list_mode:
		"resign":
			if rows.is_empty():
				return
			var d: Dictionary = rows[sel]
			f.release(f.user_team, d)
			_say("%s hits free agency." % d.n)
		"draft":
			f.sim_draft_to_user()
			_say("You're on the clock!" if f.draft_team_on_clock() == f.user_team else "The draft is over.")
	_refresh_rows()


func _list_tertiary() -> void:
	if list_mode == "draft":
		f.auto_pick_user()
		f.sim_draft_to_user()
		_refresh_rows()


# ================================================================ trades

## Your side of the trade screen (players, or your draft picks with Q / (X)).
func _my_players() -> Array:
	if trade_picks:
		return f.picks_of(f.user_team)
	var l: Array = f.players_of(f.user_team).duplicate()
	l.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	return l


func _their_players() -> Array:
	if trade_picks:
		return f.picks_of(partner)
	var l: Array = f.players_of(partner).duplicate()
	l.sort_custom(func(a, b): return int(a.ovr) > int(b.ovr))
	return l


func _trade_toggle() -> void:
	var list := _my_players() if trade_col == 0 else _their_players()
	if list.is_empty():
		return
	var d: Dictionary = list[clampi(trade_sel[trade_col], 0, list.size() - 1)]
	var bucket := give if trade_col == 0 else get_list
	if bucket.has(d):
		bucket.erase(d)
	elif bucket.size() < 4:
		bucket.append(d)
	else:
		_say("Up to 4 players or picks a side.")


func _propose() -> void:
	var r := f.evaluate_trade(partner, give, get_list)
	if r.ok:
		f.execute_trade(partner, give, get_list)
		give = []
		get_list = []
	_say(r.msg)


func _start_supersim(target: String) -> void:
	_pending_sim = target
	_pending_frames = 0


# ================================================================ league stats

## Rows for the stats table: [player, team abbr, stats], sorted by the category's stat.
func _open_stats() -> void:
	var cat: Array = STAT_CATS[stat_cat]
	var key: String = cat[1]
	rows = []
	var my_abbr := _team().abbr
	for e in f.league_players():
		if stat_mine and e[1] != my_abbr:
			continue
		var st := f.season_stats(e[0], stat_po)
		if LeagueStats.g(st, key) > 0:
			rows.append([e[0], e[1], st])
	rows.sort_custom(func(a, b): return LeagueStats.g(a[2], key) > LeagueStats.g(b[2], key))
	sel = 0
	top = 0


static func _stat_value(st: Dictionary, key: String) -> String:
	if key == "%cmp":
		return "%.1f" % (100.0 * LeagueStats.g(st, "cmp") / maxf(1.0, LeagueStats.g(st, "att")))
	if key == "%fg":
		return "%.1f" % (100.0 * LeagueStats.g(st, "fgm") / maxf(1.0, LeagueStats.g(st, "fga")))
	if key.begins_with("/"):
		var parts := key.split("/")
		return "%.1f" % (LeagueStats.g(st, parts[1]) / maxf(1.0, LeagueStats.g(st, parts[2])))
	var v := LeagueStats.g(st, key)
	if fmod(v, 1.0) != 0.0:
		return "%.1f" % v
	return LeagueStats._comma(v)


func _hof_rows() -> Array:
	return f.hall_of_fame() + f.hof_waiting()


## "MVP (2026, 2028)", "3x All-League", "Pigskin Bowl champion (2027)"...
static func honors_lines(aw: Array) -> Array:
	var by := {}
	for a in aw:
		var sa := str(a)
		var code := sa.substr(5)
		if not by.has(code):
			by[code] = []
		by[code].append(sa.substr(0, 4))
	var out := []
	for code in ["MVP", "SBMVP", "OPOY", "DPOY", "OROY", "DROY", "All-League", "All-Star", "PBMVP", "Champion"]:
		if not by.has(code):
			continue
		var ys: Array = by[code]
		var name: String = {"SBMVP": "Pigskin Bowl MVP", "Champion": "Pigskin Bowl champion", "All-League": "All-League", "PBMVP": "All-Star Game MVP"}.get(code, code)
		if ys.size() > 1:
			name = "%dx %s" % [ys.size(), name]
		out.append("%s (%s)" % [name, ", ".join(ys)])
	return out


# ================================================================ input

func on_command(cmd: Dictionary) -> void:
	if pcard != null:
		if not pcard.command(cmd):
			pcard = null
		return
	if cmd.a == "CARD" and card.is_empty():
		_open_card()
		return
	var dir: String = cmd.get("dir", "")
	var pad: bool = cmd.src == "pad"
	var back: bool = cmd.a == "QUIT" or (pad and cmd.a == "PICK" and cmd.i == 2)
	if back:
		if not card.is_empty():
			card = {}
			return
		if view == "hub" or _pending_sim != "":
			return
		view = "hub"
		sel = _hub_sel
		return
	var nv := Controls.nav(cmd)
	var up: bool = nv == "up"
	var down: bool = nv == "down"
	var left: bool = nv == "left" or (pad and cmd.a == "PREV" and not cmd.get("bumper", false))
	var right: bool = nv == "right" or (pad and cmd.a == "NEXT" and not cmd.get("bumper", false))
	var prev: bool = cmd.a == "PREV" and (not pad or cmd.get("bumper", false))
	var next: bool = cmd.a == "NEXT" and (not pad or cmd.get("bumper", false))
	var select: bool = cmd.a == "CONTINUE" or (cmd.a == "PICK" and cmd.i == 0 and view == "hub")
	match view:
		"hub":
			var n := _hub_items().size()
			if up: sel = wrapi(sel - 1, 0, n)
			elif down: sel = wrapi(sel + 1, 0, n)
			elif select:
				_hub_sel = sel
				_hub_action(_hub_items()[sel][1])
		"list":
			if up: _move_list(-1)
			elif down: _move_list(1)
			elif prev or left:
				filter_i = wrapi(filter_i - 1, 0, FILTERS.size())
				_refresh_rows()
			elif next or right:
				filter_i = wrapi(filter_i + 1, 0, FILTERS.size())
				_refresh_rows()
			elif select: _list_primary()
			elif Controls.is_alt(cmd): _list_secondary()
			elif cmd.a == "PICK" and cmd.i == 0: _list_tertiary()
		"trade":
			if up: trade_sel[trade_col] = maxi(0, trade_sel[trade_col] - 1)
			elif down: trade_sel[trade_col] = mini((_my_players() if trade_col == 0 else _their_players()).size() - 1, trade_sel[trade_col] + 1)
			elif left: trade_col = 0
			elif right: trade_col = 1
			elif prev or next:
				var d := -1 if prev else 1
				partner = wrapi(partner - 1 + d, 0, Teams.COUNT) + 1
				if partner == f.user_team:
					partner = wrapi(partner - 1 + d, 0, Teams.COUNT) + 1
				get_list = []
				trade_sel[1] = 0
			elif select: _trade_toggle()
			elif Controls.is_alt(cmd): _propose()
			elif cmd.a == "PICK" and cmd.i == 0:
				trade_picks = not trade_picks
				trade_sel = [0, 0]
		"supersim":
			var items := _ss_items()
			if _pending_sim != "":
				return
			if up: sel = wrapi(sel - 1, 0, items.size())
			elif down: sel = wrapi(sel + 1, 0, items.size())
			elif (left or right or prev or next) and items[sel][1] == "week":
				ss_week = clampi(ss_week + (-1 if (left or prev) else 1), f.week + 1, Franchise.WEEKS)
			elif select:
				_start_supersim(items[sel][1])
		"stats":
			if not card.is_empty():
				if select or (cmd.a == "PICK" and nv == ""):
					card = {}
				return
			if up: _move_list(-1)
			elif down: _move_list(1)
			elif prev or left:
				stat_cat = wrapi(stat_cat - 1, 0, STAT_CATS.size())
				_open_stats()
			elif next or right:
				stat_cat = wrapi(stat_cat + 1, 0, STAT_CATS.size())
				_open_stats()
			elif select and not rows.is_empty():
				_open_card()
			elif cmd.a == "PICK" and cmd.i == 0:
				stat_po = not stat_po
				_open_stats()
			elif Controls.is_alt(cmd):
				stat_mine = not stat_mine
				_open_stats()
		"honors":
			if not card.is_empty():
				if select or (cmd.a == "PICK" and nv == ""):
					card = {}
				return
			if prev or next:
				honors_tab = wrapi(honors_tab + (-1 if prev else 1), 0, 3)
				sel = 0
				top = 0
			elif (left or right) and honors_tab < 2:
				var years := f.awards.keys().map(func(k): return int(k))
				years.sort()
				var i := years.find(honors_year)
				if not years.is_empty():
					honors_year = years[clampi(i + (-1 if left else 1), 0, years.size() - 1)]
			elif honors_tab == 2:
				var n := _hof_rows().size()
				if up: sel = maxi(0, sel - 1)
				elif down: sel = mini(maxi(0, n - 1), sel + 1)
				elif select and n > 0:
					card = {r = _hof_rows()[sel]}


## Opens the player card on the selected player of the list / trade side / stats on screen.
func _open_card() -> void:
	match view:
		"list":
			if not rows.is_empty():
				pcard = PlayerCard.open(rows, sel)
		"stats":
			if not rows.is_empty():
				pcard = PlayerCard.open(rows.map(func(r): return [r[0], r[1]]), sel, 2)
		"trade":
			if trade_picks:
				return
			var l := _my_players() if trade_col == 0 else _their_players()
			if not l.is_empty():
				var ab := Teams.get_team(f.user_team if trade_col == 0 else partner).abbr
				pcard = PlayerCard.open(l.map(func(d): return [d, ab]), trade_sel[trade_col])


func _move_list(d: int) -> void:
	if rows.is_empty():
		return
	sel = clampi(sel + d, 0, rows.size() - 1)
	_confirm = {}
	var n := _visible_rows()
	if sel < top:
		top = sel
	elif sel >= top + n:
		top = sel - n + 1


func _visible_rows() -> int:
	return maxi(5, int((Layout.height - 300) / ROW_H))


func _input(event: InputEvent) -> void:
	if not visible or main == null or main.fade_amount() > 0.0:
		return
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if view == "list" or view == "stats":
				_move_list(-3 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 3)
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var p := get_local_mouse_position()
		if pcard != null:
			for h in _card_hits:
				if (h[0] as Rect2).has_point(p):
					pcard.tab = h[2]
					return
			pcard = null
			return
		for h in _hits:
			if (h[0] as Rect2).has_point(p):
				match h[1]:
					"hub":
						if sel == h[2]:
							_hub_sel = sel
							_hub_action(_hub_items()[sel][1])
						else:
							sel = h[2]
					"row":
						if sel == h[2]:
							_list_primary()
						else:
							sel = h[2]
							_confirm = {}
					"trade":
						trade_col = h[2][0]
						trade_sel[trade_col] = h[2][1]
						_trade_toggle()
					"ss":
						if sel == h[2]:
							_start_supersim(_ss_items()[sel][1])
						else:
							sel = h[2]
					"srow":
						if sel == h[2]:
							_open_card()
						else:
							sel = h[2]
					"hrow":
						if sel == h[2]:
							card = {r = _hof_rows()[sel]}
						else:
							sel = h[2]
					"card":
						card = {}
				return


# ================================================================ drawing

func render(g: Gfx) -> void:
	_hits.clear()
	var w := float(Layout.WIDTH)
	var h := float(Layout.height)
	MenuStyle.background(g, w, h, _team(), _t)
	_draw_header(g, w)
	match view:
		"hub": _draw_hub(g, w, h)
		"schedule": _draw_schedule(g, w, h)
		"standings": _draw_standings(g, w, h)
		"bracket": _draw_bracket(g, w, h)
		"list": _draw_list(g, w, h)
		"trade": _draw_trade(g, w, h)
		"supersim": _draw_supersim(g, w, h)
		"stats": _draw_stats(g, w, h)
		"honors": _draw_honors(g, w, h)
	if not card.is_empty():
		_draw_card(g, w, h)
	if pcard != null:
		_card_hits = pcard.draw(g, w, h)
	if _pending_sim != "":
		g.rect(0, 0, w, h, Color(0, 0, 0, 0.6))
		g.text_centered(Fonts.bar, "SIMULATING...", w / 2.0, h / 2.0 - 30, Color.WHITE)
	if msg_ms > 0 and msg != "":
		var mf := Fonts.list_bold
		var mw := mf.width(msg) + 40
		g.rrect((w - mw) / 2.0, h - 100, mw, 38, 8, Color(0, 0, 0, 0.85))
		g.text_centered(mf, msg, w / 2.0, h - 90, Color8(255, 210, 90))
	var hint := ""
	match view:
		"hub": hint = MenuStyle.select_cap() + " Select"
		"list": hint = _list_hint()
		"trade":
			var lr := "[LB] [RB]" if Controls.any_pad() else "[A] [D]"
			hint = lr + " Team   " + ("[DPAD-LR]" if Controls.any_pad() else "[←] [→]") + " Side   " + MenuStyle.select_cap() + " Add / remove   " \
					+ _cap_x() + (" Players" if trade_picks else " Draft picks") + "   " + _cap_y() + " Propose   " + MenuStyle.back_cap() + " Back"
		"supersim":
			hint = MenuStyle.select_cap() + " Sim   " + ("[DPAD-LR]" if Controls.any_pad() else "[←] [→]") + " Week   " + MenuStyle.back_cap() + " Back"
		"stats":
			var lr2 := "[LB] [RB]" if Controls.any_pad() else "[A] [D]"
			hint = lr2 + " Category   " + _cap_x() + (" Regular season" if stat_po else " Playoffs") + "   " + _cap_y() \
					+ (" League" if stat_mine else " My team") + "   " + MenuStyle.back_cap() + " Back"
		"honors":
			var lr3 := "[LB] [RB]" if Controls.any_pad() else "[A] [D]"
			hint = lr3 + [" All-Star Game", " Hall of Fame", " Awards"][honors_tab] + "   "
			if honors_tab < 2:
				hint += ("[DPAD-LR]" if Controls.any_pad() else "[←] [→]") + " Season   "
			else:
				hint += MenuStyle.select_cap() + " Career   "
			hint += MenuStyle.back_cap() + " Back"
		_: hint = MenuStyle.back_cap() + " Back"
	if view in ["hub", "list", "trade", "supersim", "stats"] or (view == "honors" and honors_tab == 2):
		hint = Controls.move_cap() + " Move   " + hint
	if view in ["list", "stats"] or (view == "trade" and not trade_picks):
		hint = Controls.card_cap() + " Player card   " + hint
	if not card.is_empty():
		hint = MenuStyle.back_cap() + " Close"
	if pcard != null:
		hint = pcard.hint()
	MenuStyle.hints(g, hint, w - 50, h - 44)


func _draw_header(g: Gfx, w: float) -> void:
	var t := _team()
	var logo := t.logo()
	if logo != null:
		var s := minf(74.0 / logo.get_width(), 74.0 / logo.get_height())
		g.image(logo, 50, 24, logo.get_width() * s, logo.get_height() * s)
	g.text(Fonts.bar, Teams.full_name(t), 140, 26, Color.WHITE)
	var place := _division_place()
	var sub := "%d SEASON   -   %s   -   %s%s" % [f.year, f.week_label().to_upper(), f.record_str(f.user_team), place]
	g.text(Fonts.bar_small, sub, 142, 66, Color8(250, 189, 22))
	var cap := f.cap_space(f.user_team)
	var rt := f.ratings(f.user_team)
	var rx := w - 50
	g.text_right(Fonts.list_bold, "CAP SPACE  $%.1fM" % cap, rx, 30, Color8(120, 230, 140) if cap > 10 else Color8(250, 160, 80))
	g.text_right(Fonts.list, "Roster %d   -   OVR %d   OFF %d   DEF %d" % [f.players_of(f.user_team).size(), rt.ovr, rt.off, rt.def], rx, 58, MenuStyle.MUTED)


func _division_place() -> String:
	var s := f.standings()
	var r: Dictionary = s[f.user_team]
	if int(r.w) + int(r.l) + int(r.t) == 0:
		return ""
	var div := Franchise.division_of(f.user_team)
	var ranked := f._ranked(f.division_teams(div), s)
	var i := ranked.find(f.user_team)
	var names := ["AC North", "AC East", "AC South", "AC West", "NC East", "NC North", "NC South", "NC West"]
	return "   (%s in the %s)" % [["1st", "2nd", "3rd", "4th"][i], names[div]]


func _draw_hub(g: Gfx, w: float, h: float) -> void:
	var items := _hub_items()
	var x := 50.0
	var y := 140.0
	var gap := minf(12.0, (h - 250 - items.size() * MenuStyle.BAR_H) / maxf(1.0, items.size()))
	for i in items.size():
		var r := MenuStyle.bar(g, x, y + i * (MenuStyle.BAR_H + gap), BAR_W, items[i][0], i == sel, Fonts.bar_small, items[i][2])
		_hits.append([r, "hub", i])
	var px := x + BAR_W + 60
	var pw := w - px - 50
	# This week.
	MenuStyle.panel(g, px, 140, pw, 210, "THIS WEEK" if f.phase in ["REGULAR", "PLAYOFFS"] else "OFFSEASON")
	var gm := f.user_game()
	if gm.is_empty() and f.pro_bowl_pending():
		_matchup(g, px + pw / 2.0, 200, Teams.all_star("AC"), Teams.all_star("NC"))
	elif not gm.is_empty():
		var home := Teams.get_team(int(gm.home))
		var away := Teams.get_team(int(gm.away))
		_matchup(g, px + pw / 2.0, 200, away, home)
		var tl := _tv_line(gm)
		var lg := Tv.show_logo(_tv_net(gm), gm.get("day", "SUN"), gm.get("t", ""))
		var tw := Fonts.list_bold.width(tl)
		if lg != null:
			var lw := minf(110.0, 26.0 * lg.get_width() / lg.get_height())
			var lh := lw * lg.get_height() / lg.get_width()
			g.image(lg, px + pw / 2.0 - (tw + lw + 12) / 2.0, 334 - lh / 2.0, lw, lh)
			g.text(Fonts.list_bold, tl, px + pw / 2.0 - (tw + lw + 12) / 2.0 + lw + 12, 324, Color8(250, 189, 22))
		else:
			g.text_centered(Fonts.list_bold, tl, px + pw / 2.0, 324, Color8(250, 189, 22))
	elif f.phase in ["REGULAR", "PLAYOFFS"]:
		var txt := "Bye week" if f.phase == "REGULAR" else ("Your season is over." if not f._user_alive() else "Waiting on the other games.")
		if f.phase == "PLAYOFFS" and f.playoffs.get("round", 1) == 1 and f._user_alive():
			txt = "First-round bye! You're the 1 seed."
		g.text_centered(Fonts.bar_small, txt, px + pw / 2.0, 230, Color.WHITE)
	else:
		var lines := {"RESIGN": "Contracts are up. Re-sign who you want to keep; everyone else hits free agency.",
				"FREE_AGENCY": "Free agency: sign players with your cap space, or make trades.",
				"DRAFT": "The draft: %s on the clock (round %d, pick %d)." % [Teams.get_team(f.draft_team_on_clock()).name if not f.draft_done() else "-", f.draft_round(), f.draft_pick % 32 + 1],
				"PRESEASON": "Training camp: cut down to %d and set your depth chart." % Franchise.ROSTER_MAX}
		var wrapped := Gfx.wrap(Fonts.list, lines.get(f.phase, ""), pw - 40)
		var ly := 190.0
		for l in wrapped:
			g.text(Fonts.list, l, px + 20, ly, Color.WHITE)
			ly += 24
	# Division standings and news.
	var half := (pw - 20) / 2.0
	var py := 366.0
	var ph := h - py - 120
	MenuStyle.panel(g, px, py, half, ph, "DIVISION")
	var s := f.standings()
	var ranked := f._ranked(f.division_teams(Franchise.division_of(f.user_team)), s)
	var ry := py + 44
	for idx in ranked:
		var tm := Teams.get_team(idx)
		var lg := tm.logo()
		if lg != null:
			var sc := 28.0 / maxf(lg.get_width(), lg.get_height())
			g.image(lg, px + 16, ry - 4, lg.get_width() * sc, lg.get_height() * sc)
		var col := Color8(255, 210, 90) if idx == f.user_team else Color.WHITE
		g.text(Fonts.list_bold, tm.name, px + 54, ry, col)
		g.text_right(Fonts.list, f.record_str(idx), px + half - 16, ry, col)
		ry += 38
	MenuStyle.panel(g, px + half + 20, py, half, ph, "NEWS")
	var ny := py + 42
	for n in f.news.slice(0, 12):
		var wl := Gfx.wrap(Fonts.small, n, half - 32)
		for l in wl:
			if ny > py + ph - 18:
				break
			g.text(Fonts.small, l, px + half + 36, ny, Color8(210, 216, 230))
			ny += 16
		ny += 6


## The network a game is on (your broadcast choice overrides the schedule).
func _tv_net(gm: Dictionary) -> String:
	return gm.get("net", Tv.default_net(int(gm.away)))


## "SUNDAY NIGHT FOOTBALL  -  SUN 8:20PM" (short: "SUN 8:20PM  SNF").
func _tv_line(gm: Dictionary, short: bool = false) -> String:
	var net := _tv_net(gm)
	var day: String = gm.get("day", "SUN" if f.phase == "REGULAR" else "")
	var t: String = gm.get("t", "")
	var when := (day + " " + t).strip_edges()
	if short:
		return (when + "   " + Tv.short_name(net, day)).strip_edges()
	return Tv.show_name(net, day, t) + ("  -  " + when if when != "" else "")


func _matchup(g: Gfx, cx: float, cy: float, away: Team, home: Team) -> void:
	for side in [[away, -1.0], [home, 1.0]]:
		var tm: Team = side[0]
		var sx: float = cx + side[1] * 190.0
		var lg := tm.logo()
		if lg != null:
			var sc := minf(110.0 / lg.get_width(), 90.0 / lg.get_height())
			g.image(lg, sx - lg.get_width() * sc / 2.0, cy - 20, lg.get_width() * sc, lg.get_height() * sc)
		g.text_centered(Fonts.list_bold, tm.name.to_upper(), sx, cy + 78, Color.WHITE)
		var rec_s := "All-stars" if tm.abbr in ["AC", "NC"] else f.record_str(f.team_index(tm.name))
		g.text_centered(Fonts.list, rec_s, sx, cy + 102, MenuStyle.MUTED)
	g.text_centered(Fonts.bar, "AT", cx, cy + 20, Color8(250, 189, 22))


func _draw_schedule(g: Gfx, w: float, h: float) -> void:
	MenuStyle.panel(g, 50, 120, w - 100, h - 190, "%d SCHEDULE" % f.year)
	var y := 164.0
	var col_w := (w - 140) / 2.0
	for i in f.schedule.size():
		var x := 70.0 + (i / 9) * col_w
		var yy := y + (i % 9) * 52.0
		var gm: Dictionary = {}
		for gg in f.schedule[i]:
			if int(gg.home) == f.user_team or int(gg.away) == f.user_team:
				gm = gg
		g.text(Fonts.list_bold, "WEEK %d" % (i + 1), x, yy, Color8(250, 189, 22) if i + 1 == f.week and f.phase == "REGULAR" else MenuStyle.MUTED)
		if gm.is_empty():
			g.text(Fonts.list, "BYE", x + 110, yy, Color.WHITE)
			continue
		var home := int(gm.home) == f.user_team
		var opp := Teams.get_team(int(gm.away) if home else int(gm.home))
		var lg := opp.logo()
		if lg != null:
			var sc := 30.0 / maxf(lg.get_width(), lg.get_height())
			g.image(lg, x + 110, yy - 6, lg.get_width() * sc, lg.get_height() * sc)
		g.text(Fonts.list, ("vs " if home else "at ") + opp.name, x + 150, yy, Color.WHITE)
		g.text(Fonts.small, _tv_line(gm, true), x + 470, yy + 4, MenuStyle.MUTED)
		if int(gm.hs) >= 0:
			var mine: int = int(gm.hs) if home else int(gm.aw)
			var theirs: int = int(gm.aw) if home else int(gm.hs)
			var res := "W" if mine > theirs else ("L" if mine < theirs else "T")
			g.text(Fonts.list_bold, "%s %d-%d" % [res, mine, theirs], x + 380, yy, Color8(110, 220, 130) if res == "W" else Color8(240, 120, 100))


func _draw_standings(g: Gfx, w: float, h: float) -> void:
	var s := f.standings()
	var names := ["NORTH", "EAST", "SOUTH", "WEST", "EAST", "NORTH", "SOUTH", "WEST"]
	var afc_seeds := f.seeds("AC")
	var nfc_seeds := f.seeds("NC")
	var col_w := (w - 120) / 2.0
	for conf_i in 2:
		var x := 50.0 + conf_i * (col_w + 20)
		MenuStyle.panel(g, x, 116, col_w, h - 180, "AC" if conf_i == 0 else "NC")
		var seeds_list: Array = afc_seeds if conf_i == 0 else nfc_seeds
		for k in 4:
			var div := conf_i * 4 + k
			var bx := x + 14 + (k % 2) * (col_w / 2.0)
			var by := 156.0 + (k / 2) * ((h - 240) / 2.0)
			g.text(Fonts.stat_header, ("AC " if conf_i == 0 else "NC ") + names[div], bx, by, Color8(250, 189, 22))
			g.text(Fonts.stat_header, "W-L-T    PF    PA", bx + 170, by, MenuStyle.MUTED)
			var ranked := f._ranked(f.division_teams(div), s)
			for j in ranked.size():
				var idx: int = ranked[j]
				var r: Dictionary = s[idx]
				var yy := by + 26 + j * 30
				var seed := seeds_list.find(idx) if f.week > 1 or f.phase != "REGULAR" else -1
				var tag := ("%d " % (seed + 1)) if seed >= 0 else "   "
				var col := Color8(255, 210, 90) if idx == f.user_team else Color.WHITE
				g.text(Fonts.list_bold, tag + Teams.get_team(idx).name, bx, yy, col)
				g.text(Fonts.list, "%d-%d-%d   %3d   %3d" % [r.w, r.l, r.t, r.pf, r.pa], bx + 170, yy, col)


func _draw_bracket(g: Gfx, w: float, h: float) -> void:
	MenuStyle.panel(g, 50, 120, w - 100, h - 190, "PLAYOFFS - " + f.week_label().to_upper())
	var y := 170.0
	for gm in f.playoffs.get("games", []):
		var home := Teams.get_team(int(gm.home))
		var away := Teams.get_team(int(gm.away))
		var res := ""
		if int(gm.hs) >= 0:
			res = "%d - %d" % [int(gm.aw), int(gm.hs)]
		g.text(Fonts.bar_small, "%s  at  %s" % [away.name.to_upper(), home.name.to_upper()], 90, y, Color.WHITE)
		g.text(Fonts.bar_small, res, 640, y, Color8(250, 189, 22))
		y += 44
	y += 20
	for conf in ["AC", "NC"]:
		var alive: Array = f.playoffs.get("alive", {}).get(conf, [])
		var names := alive.map(func(e): return "%d %s" % [int(e[0]), Teams.get_team(int(e[1])).abbr])
		g.text(Fonts.list, conf + " still alive: " + ", ".join(names), 90, y, MenuStyle.MUTED)
		y += 30


func _draw_list(g: Gfx, w: float, h: float) -> void:
	var x := 50.0
	var lw := w - 100
	MenuStyle.panel(g, x, 116, lw, h - 176, _list_title())
	# Filters.
	var fx := x + 220
	for i in FILTERS.size():
		var label: String = FILTERS[i]
		var cw := Fonts.stat_header.width(label) + 16
		g.rrect(fx, 120, cw, 22, 5, MenuStyle.SEL if i == filter_i else Color(1, 1, 1, 0.08))
		g.text(Fonts.stat_header, label, fx + 8, 124, Color.WHITE)
		fx += cw + 4
	# Context on the right of the title bar.
	var ctx := "Cap space $%.1fM   -   Roster %d" % [f.cap_space(f.user_team), f.players_of(f.user_team).size()]
	if list_mode == "draft":
		if f.draft_done():
			ctx = "The draft is over."
		else:
			var on := Teams.get_team(f.draft_team_on_clock())
			var orig := int(f.draft_orig[f.draft_pick]) if f.draft_pick < f.draft_orig.size() else f.draft_team_on_clock()
			var via := "" if orig == f.draft_team_on_clock() else " (via %s)" % Teams.get_team(orig).abbr
			ctx = "Round %d, pick %d%s: %s" % [f.draft_round(), f.draft_pick % 32 + 1, via, "YOU ARE ON THE CLOCK" if f.draft_team_on_clock() == f.user_team else on.name + " on the clock"]
			var mine := []
			for i in range(f.draft_pick, f.draft_order.size()):
				if int(f.draft_order[i]) == f.user_team and mine.size() < 4:
					mine.append("#%d" % (i + 1))
			if not mine.is_empty():
				ctx += "   -   Your picks: " + ", ".join(mine)
	g.text_right(Fonts.stat_header, ctx, x + lw - 14, 125, Color8(250, 189, 22))
	var cols := [["NAME", 0.0], ["POS", 280.0], ["AGE", 360.0], ["OVR", 430.0], ["DEV", 500.0], ["SPD", 600.0], ["STR", 660.0], ["AWR", 720.0]]
	if list_mode == "draft":
		cols.append(["ROOKIE DEAL", 820.0])
	elif list_mode == "fa":
		cols.append(["ASKING", 820.0])
	elif list_mode == "resign":
		cols.append(["CURRENT", 820.0])
		cols.append(["ASKING", 980.0])
	else:
		cols.append(["CONTRACT", 820.0])
	var hy := 156.0
	for c in cols:
		g.text(Fonts.stat_header, c[0], x + 20 + c[1], hy, MenuStyle.MUTED)
	var ry := hy + 26
	var n := _visible_rows()
	for vi in n:
		var i := top + vi
		if i >= rows.size():
			break
		var d: Dictionary = rows[i]
		if i == sel:
			g.rrect(x + 8, ry - 4, lw - 16, ROW_H - 2, 5, MenuStyle.SEL)
		elif vi % 2 == 1:
			g.rect(x + 8, ry - 4, lw - 16, ROW_H - 2, Color(1, 1, 1, 0.03))
		_hits.append([Rect2(x + 8, ry - 4, lw - 16, ROW_H - 2), "row", i])
		var tc := Color.WHITE
		g.text(Fonts.list_bold, d.n, x + 20, ry, tc)
		if Injuries.is_out(d):
			g.text(Fonts.stat_header, Injuries.short_status(d), x + 28 + Fonts.list_bold.width(d.n), ry + 3, PlayerCard.RED)
		g.text(Fonts.list, d.m, x + 300, ry, Color8(150, 190, 255))
		g.text(Fonts.list, str(int(d.age)), x + 380, ry, tc)
		g.text(Fonts.list_bold, str(int(d.ovr)), x + 450, ry, RosterScreen.grade_color(int(d.ovr)))
		g.text(Fonts.list, Franchise.DEV_NAMES.get(d.get("dev", "N"), "Normal"), x + 520, ry, Color8(250, 189, 22) if d.get("dev", "N") != "N" else MenuStyle.MUTED)
		for k in [["SPD", 620.0], ["STR", 680.0], ["AWR", 740.0]]:
			var v := int(d.a.get(k[0], 50))
			g.text(Fonts.list, str(v), x + k[1], ry, RosterScreen.grade_color(v))
		match list_mode:
			"draft":
				g.text(Fonts.list, "4 yrs (rookie scale)", x + 840, ry, MenuStyle.MUTED)
			"fa":
				g.text(Fonts.list, "$%.1fM x %d yrs" % [f.fa_ask(d), _years_for(d)], x + 840, ry, tc)
			"resign":
				g.text(Fonts.list, "$%.1fM" % float(d.sal), x + 840, ry, MenuStyle.MUTED)
				g.text(Fonts.list, "$%.1fM x %d yrs" % [f.resign_ask(d), _years_for(d)], x + 1000, ry, tc)
			_:
				g.text(Fonts.list, "$%.1fM x %d yrs" % [float(d.sal), int(d.yrs)], x + 840, ry, tc)
		ry += ROW_H
	if rows.is_empty():
		g.text(Fonts.list, "Nobody here." if list_mode != "resign" else "No contracts are up.", x + 20, ry, MenuStyle.MUTED)


func _draw_trade(g: Gfx, w: float, h: float) -> void:
	var col_w := (w - 120) / 2.0
	var other := Teams.get_team(partner)
	var lists := [_my_players(), _their_players()]
	var titles := ["YOU GIVE (%s)" % _team().abbr, "YOU GET (%s)  -  %s" % [other.abbr, ("[LB] [RB]" if Controls.any_pad() else "[A] [D]") + " change team"]]
	for c in 2:
		var x := 50.0 + c * (col_w + 20)
		var title: String = ("YOU GIVE (%s)" % _team().name.to_upper()) if c == 0 else "YOU GET (%s)" % other.name.to_upper()
		MenuStyle.panel(g, x, 116, col_w, h - 236, title + ("  -  DRAFT PICKS" if trade_picks else "  -  PLAYERS"))
		if c == trade_col:
			g.rrect(x, 116, col_w, 3, 1, MenuStyle.SEL_EDGE)
		var list: Array = lists[c]
		var bucket := give if c == 0 else get_list
		var n := int((h - 300) / 26.0)
		var first := clampi(trade_sel[c] - n / 2, 0, maxi(0, list.size() - n))
		var ry := 158.0
		for i in range(first, mini(list.size(), first + n)):
			var d: Dictionary = list[i]
			var picked := bucket.has(d)
			if c == trade_col and i == trade_sel[c]:
				g.rrect(x + 8, ry - 3, col_w - 16, 24, 5, MenuStyle.SEL)
			elif picked:
				g.rrect(x + 8, ry - 3, col_w - 16, 24, 5, Color8(40, 110, 60))
			_hits.append([Rect2(x + 8, ry - 3, col_w - 16, 24), "trade", [c, i]])
			if d.has("r"):
				g.text(Fonts.list_bold if picked else Fonts.list, f.pick_label(d), x + 20, ry, Color.WHITE)
				var slot := f.pick_slot(d)
				var proj := ("projected #%d" % slot) if int(d.y) == f.year + 1 else "next year"
				g.text(Fonts.list, "%s   value %.0f" % [proj, f.pick_value(d)], x + 300, ry, Color8(200, 206, 220))
			else:
				g.text(Fonts.list_bold if picked else Fonts.list, d.n, x + 20, ry, Color.WHITE)
				if Injuries.is_out(d):
					g.text(Fonts.stat_header, "INJ", x + 26 + (Fonts.list_bold if picked else Fonts.list).width(d.n), ry + 3, PlayerCard.RED)
				g.text(Fonts.list, "%s  %d  age %d  $%.1fM x%d" % [d.m, int(d.ovr), int(d.age), float(d.sal), int(d.yrs)], x + 240, ry, Color8(200, 206, 220))
			ry += 26
		if list.is_empty():
			g.text(Fonts.list, "No draft picks." if trade_picks else "Nobody.", x + 20, ry, MenuStyle.MUTED)
	# The offer.
	var oy := h - 110
	MenuStyle.panel(g, 50, oy, w - 100, 56, "")
	var gv := give.map(f._trade_name)
	var gt := get_list.map(f._trade_name)
	var vg := 0.0
	var vr := 0.0
	for d in give: vg += f._trade_val(d)
	for d in get_list: vr += f._trade_val(d)
	g.text(Fonts.list, "Give: %s   (value %.0f)" % [", ".join(gv) if not gv.is_empty() else "-", vg], 70, oy + 8, Color.WHITE)
	g.text(Fonts.list, "Get: %s   (value %.0f)" % [", ".join(gt) if not gt.is_empty() else "-", vr], 70, oy + 30, Color.WHITE)


func _cap_x() -> String:
	return "[(X)]" if Controls.any_pad() else "[Q]"


func _cap_y() -> String:
	return Controls.alt_cap()


func _draw_supersim(g: Gfx, w: float, h: float) -> void:
	var items := _ss_items()
	g.text(Fonts.bar_small, "ADVANCE WEEK" if f.phase in ["REGULAR", "PLAYOFFS"] else "ADVANCE TO NEXT SEASON", 54, 126, Color8(250, 189, 22))
	for i in items.size():
		var label: String = items[i][0]
		if items[i][1] == "week":
			label = "TO WEEK %d   < >" % ss_week
		var r := MenuStyle.bar(g, 50, 170 + i * (MenuStyle.BAR_H + 12), BAR_W + 120, label, i == sel, Fonts.bar_small)
		_hits.append([r, "ss", i])
	var px := BAR_W + 240
	MenuStyle.panel(g, px, 170, w - px - 50, 230, "HOW IT WORKS")
	var lines := ["Sims every game, yours included, until the point you pick.",
			"\"To the next season\" also runs the offseason for you: good players re-signed if",
			"they fit, free agents to fill holes, best player available in the draft, and cuts",
			"down to %d." % Franchise.ROSTER_MAX,
			"Stats, awards and the Hall of Fame keep counting along the way."]
	var y := 214.0
	for l in lines:
		g.text(Fonts.list, l, px + 20, y, Color8(210, 216, 230))
		y += 28


func _draw_stats(g: Gfx, w: float, h: float) -> void:
	var cat: Array = STAT_CATS[stat_cat]
	var x := 50.0
	var lw := w - 100
	var title := "%d %s - %s%s" % [f.year, "PLAYOFFS" if stat_po else "REGULAR SEASON", cat[0], ("  -  " + _team().name.to_upper()) if stat_mine else ""]
	MenuStyle.panel(g, x, 116, lw, h - 176, title)
	# Category tabs.
	var tx := x + 520
	for i in STAT_CATS.size():
		var label: String = STAT_CATS[i][0]
		var cw := Fonts.stat_header.width(label) + 16
		g.rrect(tx, 120, cw, 22, 5, MenuStyle.SEL if i == stat_cat else Color(1, 1, 1, 0.08))
		g.text(Fonts.stat_header, label, tx + 8, 124, Color.WHITE)
		tx += cw + 4
	var hy := 156.0
	var cx := x + 470
	g.text(Fonts.stat_header, "#", x + 20, hy, MenuStyle.MUTED)
	g.text(Fonts.stat_header, "PLAYER", x + 60, hy, MenuStyle.MUTED)
	g.text(Fonts.stat_header, "TEAM", x + 330, hy, MenuStyle.MUTED)
	g.text(Fonts.stat_header, "POS", x + 400, hy, MenuStyle.MUTED)
	for c in cat[2]:
		g.text_right(Fonts.stat_header, c[0], cx + float(c[2]) + 40, hy, Color8(250, 189, 22) if c[1] == cat[1] else MenuStyle.MUTED)
	var ry := hy + 26
	var my_abbr := _team().abbr
	for vi in _visible_rows():
		var i := top + vi
		if i >= rows.size():
			break
		var e: Array = rows[i]
		var d: Dictionary = e[0]
		if i == sel:
			g.rrect(x + 8, ry - 4, lw - 16, ROW_H - 2, 5, MenuStyle.SEL)
		elif vi % 2 == 1:
			g.rect(x + 8, ry - 4, lw - 16, ROW_H - 2, Color(1, 1, 1, 0.03))
		_hits.append([Rect2(x + 8, ry - 4, lw - 16, ROW_H - 2), "srow", i])
		var col := Color8(255, 210, 90) if e[1] == my_abbr and i != sel else Color.WHITE
		g.text(Fonts.list, str(i + 1), x + 20, ry, MenuStyle.MUTED if i != sel else Color.WHITE)
		g.text(Fonts.list_bold, d.n, x + 60, ry, col)
		g.text(Fonts.list, e[1], x + 330, ry, col)
		g.text(Fonts.list, d.m, x + 400, ry, Color8(150, 190, 255) if i != sel else Color.WHITE)
		for c in cat[2]:
			g.text_right(Fonts.list_bold if c[1] == cat[1] else Fonts.list, _stat_value(e[2], c[1]), cx + float(c[2]) + 40, ry, col)
		ry += ROW_H
	if rows.is_empty():
		var why := "No playoff games yet." if stat_po else "No games played yet."
		g.text(Fonts.list, why, x + 20, ry, MenuStyle.MUTED)


func _draw_honors(g: Gfx, w: float, h: float) -> void:
	var x := 50.0
	var lw := w - 100
	if honors_tab == 0:
		var aw: Dictionary = f.awards.get(str(honors_year), {})
		MenuStyle.panel(g, x, 116, lw, h - 176, "%d SEASON AWARDS" % honors_year)
		if aw.is_empty():
			g.text(Fonts.list, "Awards are handed out after the regular season.", x + 20, 160, MenuStyle.MUTED)
			return
		var y := 160.0
		for code in ["MVP", "OPOY", "DPOY", "OROY", "DROY", "SBMVP"]:
			if not aw.has(code):
				continue
			var e: Dictionary = aw[code]
			g.text(Fonts.stat_header, LeagueStats.AWARD_NAMES[code].to_upper(), x + 20, y, Color8(250, 189, 22))
			g.text(Fonts.list_bold, "%s  (%s, %s)" % [e.n, e.m, e.t], x + 20, y + 18, Color.WHITE)
			g.text(Fonts.list, e.line, x + 20, y + 40, Color8(200, 206, 220))
			y += 72
		if aw.has("Champion"):
			g.text(Fonts.stat_header, "PIGSKIN BOWL CHAMPION", x + 20, y, Color8(250, 189, 22))
			g.text(Fonts.list_bold, str(aw.Champion), x + 20, y + 18, Color.WHITE)
			y += 50
		if aw.has("ProBowlGame"):
			var pg: Dictionary = aw.ProBowlGame
			g.text(Fonts.stat_header, "ALL-STAR GAME", x + 20, y, Color8(250, 189, 22))
			g.text(Fonts.list_bold, "AC %d, NC %d" % [pg.afc, pg.nfc] + (("   -   MVP %s (%s, %s)" % [pg.mvp.n, pg.mvp.m, pg.mvp.t]) if pg.has("mvp") else ""), x + 20, y + 18, Color.WHITE)
		# All-League team.
		var ax := x + lw * 0.45
		g.text(Fonts.stat_header, "ALL-LEAGUE FIRST TEAM", ax, 160, Color8(250, 189, 22))
		var team: Array = aw.get("All-League", [])
		var per_col := int(ceil(team.size() / 2.0))
		for i in team.size():
			var e: Dictionary = team[i]
			var cxx := ax + (i / per_col) * (lw * 0.27)
			var yy := 186.0 + (i % per_col) * 26.0
			g.text(Fonts.list, e.m, cxx, yy, Color8(150, 190, 255))
			g.text(Fonts.list_bold, "%s  %s" % [e.n, e.t], cxx + 60, yy, Color.WHITE)
		return
	if honors_tab == 1:
		_draw_pro_bowl(g, x, lw, h)
		return
	# Hall of Fame.
	MenuStyle.panel(g, x, 116, lw, h - 176, "HALL OF FAME  -  retired players are eligible after %d seasons" % LeagueStats.HOF_WAIT)
	var hy := 156.0
	for c in [["PLAYER", 0], ["POS", 280], ["LAST TEAM", 360], ["RETIRED", 480], ["STATUS", 580], ["TOP HONOR", 900]]:
		g.text(Fonts.stat_header, c[0], x + 20 + c[1], hy, MenuStyle.MUTED)
	var list := _hof_rows()
	var ry := hy + 26
	var n := _visible_rows()
	var first := clampi(sel - n / 2, 0, maxi(0, list.size() - n))
	for i in range(first, mini(list.size(), first + n)):
		var r: Dictionary = list[i]
		if i == sel:
			g.rrect(x + 8, ry - 4, lw - 16, ROW_H - 2, 5, MenuStyle.SEL)
		_hits.append([Rect2(x + 8, ry - 4, lw - 16, ROW_H - 2), "hrow", i])
		var inducted := int(r.ind) > 0
		var col := Color8(255, 215, 110) if inducted else Color.WHITE
		g.text(Fonts.list_bold, r.n, x + 20, ry, col)
		g.text(Fonts.list, r.m, x + 300, ry, Color8(150, 190, 255))
		g.text(Fonts.list, r.t, x + 380, ry, Color.WHITE)
		g.text(Fonts.list, str(int(r.ret)), x + 500, ry, Color.WHITE)
		var status := ("Class of %d" % int(r.ind)) if inducted else ("Eligible %d  -  %s" % [int(r.ret) + LeagueStats.HOF_WAIT + 1, LeagueStats.hof_label(float(r.hof))])
		g.text(Fonts.list_bold if inducted else Fonts.list, status, x + 600, ry, col)
		var hl := honors_lines(r.aw)
		g.text(Fonts.list, hl[0] if not hl.is_empty() else "-", x + 920, ry, Color8(200, 206, 220))
		ry += ROW_H
	if list.is_empty():
		g.text(Fonts.list, "No one yet. Great players who retire show up here; after %d seasons the voters decide." % LeagueStats.HOF_WAIT, x + 20, ry, MenuStyle.MUTED)


## A player's career: honors, season-by-season lines and totals.
func _draw_card(g: Gfx, w: float, h: float) -> void:
	g.rect(0, 0, w, h, Color(0, 0, 0, 0.55))
	var cw := minf(1100.0, w - 120)
	var ch := h - 200
	var x := (w - cw) / 2.0
	var y := 100.0
	_hits.append([Rect2(0, 0, w, h), "card", 0])
	g.rrect(x, y, cw, ch, 10, Color8(14, 22, 44))
	g.rrect(x, y, cw, 4, 2, MenuStyle.ORANGE)
	var r: Dictionary = card.get("r", {})
	var d: Dictionary = card.get("d", {})
	var src := r if not r.is_empty() else d
	g.text(Fonts.bar, src.n, x + 30, y + 20, Color.WHITE)
	var sub := ""
	if not r.is_empty():
		sub = "%s  -  retired %d (%s)  -  %s" % [r.m, int(r.ret), r.t, ("Hall of Fame, Class of %d" % int(r.ind)) if int(r.ind) > 0 else LeagueStats.hof_label(float(r.hof))]
	else:
		sub = "%s  -  %s  -  age %d  -  %d OVR  -  %s  -  %d yrs pro  -  Hall of Fame track: %s" % [d.m, card.get("t", ""), int(d.age), int(d.ovr),
				Franchise.DEV_NAMES.get(d.get("dev", "N"), "Normal"), int(d.yp), LeagueStats.hof_label(float(d.get("hof", 0.0)))]
	g.text(Fonts.list, sub, x + 32, y + 64, Color8(250, 189, 22))
	var hl := honors_lines(src.get("aw", []))
	var hy := y + 96
	g.text(Fonts.stat_header, "HONORS", x + 30, hy, MenuStyle.MUTED)
	g.text(Fonts.list, "  -  ".join(hl) if not hl.is_empty() else ("None" if not r.is_empty() else "None yet"), x + 110, hy - 2, Color.WHITE)
	# Career table.
	var cols := _career_cols(src.p)
	var ty := hy + 36
	g.text(Fonts.stat_header, "SEASON", x + 30, ty, MenuStyle.MUTED)
	g.text(Fonts.stat_header, "TEAM", x + 110, ty, MenuStyle.MUTED)
	for i in cols.size():
		g.text_right(Fonts.stat_header, cols[i][0], x + 260 + i * 80, ty, MenuStyle.MUTED)
	var ry := ty + 24
	var lines := []
	if not d.is_empty():
		for c in d.get("car", []):
			lines.append([str(int(c.y)), c.t, c.s])
		if f.phase in ["REGULAR", "PLAYOFFS"] and not d.get("s", {}).is_empty():
			lines.append([str(f.year) + "*", card.get("t", ""), d.s])
	var max_lines := int((ch - (ry - y) - 70) / 24)
	for l in lines.slice(maxi(0, lines.size() - max_lines)):
		g.text(Fonts.list, l[0], x + 30, ry, Color.WHITE)
		g.text(Fonts.list, l[1], x + 110, ry, Color.WHITE)
		for i in cols.size():
			g.text_right(Fonts.list, _stat_value(l[2], cols[i][1]), x + 260 + i * 80, ry, Color.WHITE)
		ry += 24
	var tot: Dictionary = r.get("tot", {}) if not r.is_empty() else Franchise.career_totals(d)
	if not d.is_empty() and f.phase in ["REGULAR", "PLAYOFFS"]:
		LeagueStats.add(tot, d.get("s", {}))
	g.rect(x + 24, ry, cw - 48, 1, Color(1, 1, 1, 0.2))
	ry += 8
	g.text(Fonts.list_bold, "TOTAL", x + 30, ry, Color8(250, 189, 22))
	for i in cols.size():
		g.text_right(Fonts.list_bold, _stat_value(tot, cols[i][1]), x + 260 + i * 80, ry, Color8(250, 189, 22))
	if not d.is_empty():
		var po := Franchise.career_totals(d, true)
		LeagueStats.add(po, d.get("ps", {}))
		if not po.is_empty():
			ry += 26
			g.text(Fonts.list_bold, "PLAYOFFS", x + 30, ry, Color8(200, 206, 220))
			for i in cols.size():
				g.text_right(Fonts.list, _stat_value(po, cols[i][1]), x + 260 + i * 80, ry, Color8(200, 206, 220))
	g.text(Fonts.small, "Career stats count from the 2026 season (when this franchise began).", x + 30, y + ch - 30, MenuStyle.MUTED)


static func _career_cols(p: String) -> Array:
	match p:
		"QB": return [["GP", "gp"], ["CMP", "cmp"], ["ATT", "att"], ["PCT", "%cmp"], ["YDS", "py"], ["TD", "ptd"], ["INT", "pi"], ["RUSH", "ry"], ["RTD", "rtd"]]
		"RB", "FB": return [["GP", "gp"], ["ATT", "ra"], ["YDS", "ry"], ["AVG", "/ry/ra"], ["TD", "rtd"], ["REC", "rec"], ["RCYD", "rcy"], ["RCTD", "rctd"]]
		"WR", "TE": return [["GP", "gp"], ["REC", "rec"], ["YDS", "rcy"], ["AVG", "/rcy/rec"], ["TD", "rctd"]]
		"K": return [["GP", "gp"], ["FGM", "fgm"], ["FGA", "fga"], ["PCT", "%fg"], ["XPM", "xpm"], ["XPA", "xpa"]]
		"OL", "P": return [["GP", "gp"]]
	return [["GP", "gp"], ["TKL", "tk"], ["SACK", "sk"], ["INT", "di"]]


## The season's All-Star Game rosters, AC and NC side by side, and the game.
func _draw_pro_bowl(g: Gfx, x: float, lw: float, h: float) -> void:
	var aw: Dictionary = f.awards.get(str(honors_year), {})
	var title := "%d ALL-STAR GAME" % honors_year
	if aw.has("ProBowlGame"):
		var pg: Dictionary = aw.ProBowlGame
		title += "  -  AC %d, NC %d" % [pg.afc, pg.nfc]
		if pg.has("mvp"):
			title += "  -  MVP: %s (%s, %s)" % [pg.mvp.n, pg.mvp.m, pg.mvp.t]
	elif aw.has("ProBowl"):
		title += "  -  the game is played the week before the Pigskin Bowl"
	MenuStyle.panel(g, x, 116, lw, h - 176, title)
	var pb: Dictionary = aw.get("ProBowl", {})
	if pb.is_empty():
		g.text(Fonts.list, "All-Star Game rosters are picked after the regular season.", x + 20, 160, MenuStyle.MUTED)
		return
	var my_abbr := _team().abbr
	var rows_avail := int((h - 330) / 21.0)
	for ci in 2:
		var conf: String = ["AC", "NC"][ci]
		var list: Array = pb.get(conf, [])
		var cx := x + 20 + ci * (lw / 2.0)
		var logo := Teams.all_star(conf).logo()
		if logo != null:
			g.image(logo, cx, 148, 36, 36)
		g.text(Fonts.bar_small, conf, cx + 44, 152, Color.WHITE)
		var per := maxi(1, rows_avail)
		for i in list.size():
			var e: Dictionary = list[i]
			var col_i := i / per
			var ex := cx + col_i * (lw / 4.0)
			var ey := 196.0 + (i % per) * 21.0
			var c := Color8(255, 210, 90) if e.t == my_abbr else Color.WHITE
			g.text(Fonts.small, e.m, ex, ey + 2, Color8(150, 190, 255))
			g.text(Fonts.small, "%s  %s" % [e.n, e.t], ex + 44, ey + 2, c)
