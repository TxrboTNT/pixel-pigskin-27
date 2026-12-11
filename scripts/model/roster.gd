class_name Roster
extends RefCounted
## A team's players and depth chart, loaded from data/rosters/<team>.txt (
## ratings). The depth chart order can be changed on the Roster screen; it is saved to
## user://depth/<team>.json and applied every time the roster is loaded.

## Depth chart groups, in screen order. KR/PR hold players from other groups.
const GROUPS := ["QB", "RB", "FB", "WR", "TE", "OL", "DE", "DT", "LB", "CB", "FS", "SS", "K", "P", "KR", "PR"]
const RETURN_POSITIONS := ["RB", "WR", "CB", "FS", "SS", "TE", "FB"]
## detailed positions that fill the first slots of a group, in order.
const SLOT_ORDER := {"OL": ["LT", "LG", "C", "RG", "RT"], "DE": ["LEDG", "REDG"], "LB": ["MIKE", "WILL", "SAM"]}
## How many starters each group has (base personnel).
const STARTERS := {"QB": 1, "RB": 1, "FB": 1, "WR": 3, "TE": 1, "OL": 5, "DE": 2, "DT": 2, "LB": 3, "CB": 2,
		"FS": 1, "SS": 1, "K": 1, "P": 1, "KR": 1, "PR": 1}

var team_name := ""
var all_players: Array[Player] = []
var qbs: Array[Player] = []
var rbs: Array[Player] = []
var fbs: Array[Player] = []
var wrs: Array[Player] = []
var ols: Array[Player] = []
var tes: Array[Player] = []
var cbs: Array[Player] = []
var ss_list: Array[Player] = []
var fs_list: Array[Player] = []
var lbs: Array[Player] = []
var des: Array[Player] = []
var dts: Array[Player] = []
var ks: Array[Player] = []
var ps: Array[Player] = []
var krs: Array[Player] = []
var prs: Array[Player] = []
var fb: Player
var k: Player
var p: Player
var kr: Player
var pr: Player
## Franchise: injured players, kept off the depth chart until they're back.
var injured: Array[Player] = []
## Where each injured player sits in the saved depth chart: {group: [[index, name], ...]}.
var _inj_slots := {}


## The depth chart list for a group ("QB", "OL", "KR", ...).
func group(g: String) -> Array[Player]:
	match g:
		"QB": return qbs
		"RB": return rbs
		"FB": return fbs
		"WR": return wrs
		"TE": return tes
		"OL": return ols
		"DE": return des
		"DT": return dts
		"LB": return lbs
		"CB": return cbs
		"FS": return fs_list
		"SS": return ss_list
		"K": return ks
		"P": return ps
		"KR": return krs
		"PR": return prs
	var none: Array[Player] = []
	return none


## Name of a depth slot: "QB1", "LT", "MIKE", "KR2", ...
static func slot_label(g: String, index: int) -> String:
	var slots: Array = SLOT_ORDER.get(g, [])
	if index < slots.size():
		return {"LEDG": "LE", "REDG": "RE"}.get(slots[index], slots[index])
	return g + str(index + 1)


## The player at a depth-chart slot (1 = starter). If the team doesn't have that many
## players at the position, falls back to the deepest one available.
static func get_at(list: Array[Player], depth: int) -> Player:
	if list.is_empty():
		return null
	var i := clampi(depth, 1, list.size())
	return list[i - 1]


func qb(d: int) -> Player: return get_at(qbs, d)
func rb(d: int) -> Player: return get_at(rbs, d)
func wr(d: int) -> Player: return get_at(wrs, d)
func te(d: int) -> Player: return get_at(tes, d)
func cb(d: int) -> Player: return get_at(cbs, d)
func fs(d: int) -> Player: return get_at(fs_list, d)
func ss(d: int) -> Player: return get_at(ss_list, d)
func lb(d: int) -> Player: return get_at(lbs, d)
func de(d: int) -> Player: return get_at(des, d)
func dt(d: int) -> Player: return get_at(dts, d)


# ---------------------------------------------------------------- leaders / box score

func players_where(pred: Callable) -> Array[Player]:
	var out: Array[Player] = []
	for pl in all_players:
		if pred.call(pl):
			out.append(pl)
	return out


func rushers() -> Array[Player]:
	var l := players_where(func(pl: Player) -> bool: return pl.rush_att >= 1)
	l.sort_custom(func(a: Player, b: Player) -> bool: return a.rush_yds > b.rush_yds)
	return l


func receivers() -> Array[Player]:
	var l := players_where(func(pl: Player) -> bool: return pl.targets >= 1)
	l.sort_custom(func(a: Player, b: Player) -> bool: return a.rec_yds > b.rec_yds)
	return l


func tacklers() -> Array[Player]:
	var l := players_where(func(pl: Player) -> bool: return pl.total_tackles() >= 1)
	l.sort_custom(func(a: Player, b: Player) -> bool: return a.total_tackles() > b.total_tackles())
	return l


func pickers() -> Array[Player]:
	var l := players_where(func(pl: Player) -> bool: return pl.ints >= 1)
	l.sort_custom(func(a: Player, b: Player) -> bool: return a.ints > b.ints)
	return l


func kick_returners() -> Array[Player]:
	var l := players_where(func(pl: Player) -> bool: return pl.kr_att >= 1)
	l.sort_custom(func(a: Player, b: Player) -> bool: return a.kr_yds > b.kr_yds)
	return l


func punt_returners() -> Array[Player]:
	var l := players_where(func(pl: Player) -> bool: return pl.pr_att >= 1)
	l.sort_custom(func(a: Player, b: Player) -> bool: return a.pr_yds > b.pr_yds)
	return l


func rush_leader() -> Player:
	var l := rushers()
	return null if l.is_empty() else l[0]


func receiving_leader() -> Player:
	var l := receivers()
	return null if l.is_empty() else l[0]


func tackle_leader() -> Player:
	var l := tacklers()
	return null if l.is_empty() else l[0]


# ---------------------------------------------------------------- depth chart

## Re-reads the single-player slots after the depth chart changed.
func refresh_starters() -> void:
	fb = fbs[0] if not fbs.is_empty() else (rbs[1] if rbs.size() > 1 else rb(1))
	k = ks[0] if not ks.is_empty() else null
	p = ps[0] if not ps.is_empty() else k
	if k == null:
		k = p
	kr = krs[0] if not krs.is_empty() else rb(1)
	pr = prs[0] if not prs.is_empty() else wr(1)


## Best-first default order for a group: OVR, with the first OL/DE/LB slots filled by the
## matching detailed position (LT, LG, C, RG, RT / LE, RE / MIKE, WILL, SAM).
func auto_order(g: String) -> void:
	var list := group(g)
	if g == "KR" or g == "PR":
		list.sort_custom(func(a: Player, b: Player) -> bool:
			return a.returner() > b.returner() if a.returner() != b.returner() else a.name < b.name)
		return
	list.sort_custom(func(a: Player, b: Player) -> bool:
		return a.ovr > b.ovr if a.ovr != b.ovr else a.name < b.name)
	var slots: Array = SLOT_ORDER.get(g, [])
	if slots.is_empty():
		return
	var rest := list.duplicate()
	var front: Array[Player] = []
	for mp in slots:
		var pick: Player = null
		for pl in rest:
			if pl.mpos == mp:
				pick = pl
				break
		if pick == null and not rest.is_empty():
			# Nobody at that exact spot: the best player at a spot whose own starter is
			# already set, otherwise simply the best left.
			for pl in rest:
				if not (pl.mpos in slots) or front.any(func(f: Player) -> bool: return f.mpos == pl.mpos):
					pick = pl
					break
			if pick == null:
				pick = rest[0]
		if pick != null:
			front.append(pick)
			rest.erase(pick)
	list.clear()
	list.append_array(front)
	list.append_array(rest)


func auto_order_all() -> void:
	for g in GROUPS:
		auto_order(g)
	refresh_starters()


## Moves a player within a group's depth chart.
func move(g: String, from: int, to: int) -> void:
	var list := group(g)
	if from < 0 or from >= list.size():
		return
	to = clampi(to, 0, list.size() - 1)
	var pl: Player = list[from]
	list.remove_at(from)
	list.insert(to, pl)
	refresh_starters()


## Takes injured players off the depth chart (they keep their spot for when they're back;
## a group is never left empty).
func set_aside_injured() -> void:
	_inj_slots = {}
	for g in GROUPS:
		var list := group(g)
		var slots := []
		for i in range(list.size() - 1, -1, -1):
			if list[i].inj_weeks > 0 and list.size() > 1:
				slots.push_front([i, list[i].name])
				list.remove_at(i)
		if not slots.is_empty():
			_inj_slots[g] = slots
	injured = []
	for pl in all_players.duplicate():
		if pl.inj_weeks > 0 and not group(pl.position).has(pl):
			injured.append(pl)
			all_players.erase(pl)
	refresh_starters()


static func depth_path(team: String) -> String:
	return "user://depth/" + team.to_lower() + ".json"


func save_depth() -> void:
	var d := {}
	for g in GROUPS:
		var names: Array = group(g).map(func(pl: Player) -> String: return pl.name)
		for slot in _inj_slots.get(g, []):
			names.insert(mini(int(slot[0]), names.size()), slot[1])
		d[g] = names
	if Franchise.in_use and Franchise.current != null:
		Franchise.current.set_depth(team_name, d)
		return
	DirAccess.make_dir_recursive_absolute("user://depth")
	var f := FileAccess.open(depth_path(team_name), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "  "))


## Applies a saved depth chart (players not in it keep their default order after it).
func load_depth() -> bool:
	var d
	if Franchise.in_use and Franchise.current != null:
		d = Franchise.current.depth_of(team_name)
	else:
		var path := depth_path(team_name)
		if not FileAccess.file_exists(path):
			return false
		d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not d is Dictionary or d.is_empty():
		return false
	for g in GROUPS:
		var names: Array = d.get(g, [])
		if names.is_empty():
			continue
		var list := group(g)
		var by_name := {}
		for pl in list:
			by_name[pl.name] = pl
		var ordered: Array[Player] = []
		for n in names:
			if by_name.has(n):
				ordered.append(by_name[n])
				by_name.erase(n)
		for pl in list:
			if by_name.has(pl.name):
				ordered.append(pl)
		list.clear()
		list.append_array(ordered)
	refresh_starters()
	return true


static func has_saved_depth(team: String) -> bool:
	return FileAccess.file_exists(depth_path(team))


static func clear_saved_depth(team: String) -> void:
	if FileAccess.file_exists(depth_path(team)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(depth_path(team)))


# ---------------------------------------------------------------- team ratings

static func _avg_ovr(list: Array, n: int) -> float:
	var total := 0.0
	var c := 0
	for i in mini(n, list.size()):
		total += list[i].ovr
		c += 1
	return total / c if c > 0 else 50.0


## Starters' ratings like console football games team ratings: {ovr, off, def, st}.
func team_ratings() -> Dictionary:
	var off := (_avg_ovr(qbs, 1) * 4 + _avg_ovr(rbs, 1) * 1.5 + _avg_ovr(wrs, 3) * 3 + _avg_ovr(tes, 1) * 1.5
			+ _avg_ovr(ols, 5) * 5) / 15.0
	var def := (_avg_ovr(des, 2) * 2.5 + _avg_ovr(dts, 2) * 2 + _avg_ovr(lbs, 3) * 2.5 + _avg_ovr(cbs, 3) * 3
			+ _avg_ovr(fs_list, 1) * 1 + _avg_ovr(ss_list, 1) * 1) / 12.0
	var st := (_avg_ovr(ks, 1) + _avg_ovr(ps, 1)) / 2.0
	return {ovr = roundi(off * 0.5 + def * 0.44 + st * 0.06), off = roundi(off), def = roundi(def), st = roundi(st)}


# ---------------------------------------------------------------- loading

static var _cache := {}


## Loads "data/rosters/<team name lowercased>.txt" and applies the saved depth chart
## (use_saved = false gives the default, best-first depth chart).
static func load_team(team_name: String, use_saved: bool = true) -> Roster:
	if Franchise.in_use and Franchise.current != null:
		return Franchise.current.roster(team_name)
	var r := Roster.new()
	r.team_name = team_name
	var path := "res://data/rosters/" + team_name.to_lower() + ".txt"
	var text: String = _cache.get(path, "")
	if text.is_empty():
		text = FileAccess.get_file_as_string(path)
		_cache[path] = text
	if text.is_empty():
		push_error("Could not find team file " + path)
		return r
	var cols := PackedStringArray()
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		var data := line.split(",")
		if cols.is_empty():
			cols = data
			continue
		if data.size() < cols.size():
			continue
		var pl := Player.new(data[2].strip_edges(), data[0].strip_edges().to_upper())
		pl.mpos = data[1]
		pl.number = data[3].to_int()
		pl.age = data[4].to_int()
		pl.height = data[5].to_int()
		pl.weight = data[6].to_int()
		pl.years_pro = data[7].to_int()
		pl.archetype = data[8].get_slice(" - ", 0)
		pl.ovr = data[9].to_int()
		for i in range(10, cols.size()):
			pl.attr[cols[i]] = data[i].to_int()
		if not (pl.position in GROUPS):
			continue
		r.group(pl.position).append(pl)
		r.all_players.append(pl)
		if pl.position in RETURN_POSITIONS:
			r.krs.append(pl)
			r.prs.append(pl)
	r.auto_order_all()
	if use_saved:
		r.load_depth()
	return r
