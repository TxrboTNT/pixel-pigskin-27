class_name PlaySelector
extends RefCounted
## One player's play-calling state.
##
## Offense and defense call plays in two steps, like a coaching game: pick a FORMATION
## (with its personnel), then a PLAY from that formation. The COACH tab (first) skips that:
## the coach's three suggestions for the situation, picked straight from the list. The tab key switches formation
## groups, goes back from the play list, or unlocks a call. Locked calls are hidden from
## the other player until the snap.

enum Role { OFFENSE, DEFENSE, KICKING, RECEIVING, PAT, WAITING, NONE }

const ROLE_LABEL := {
	Role.OFFENSE: "OFFENSE", Role.DEFENSE: "DEFENSE", Role.KICKING: "KICKING", Role.RECEIVING: "RECEIVING",
	Role.PAT: "POINT AFTER", Role.WAITING: "WAITING", Role.NONE: "",
}

var g  # Game (untyped to avoid a cyclic class reference)
var player: int
var role: Role = Role.NONE
var tab := 0
var page := 0
## Page we were on in the formation list (restored when backing out of a formation).
var formation_page := 0
## Non-null while browsing the plays of one formation.
var off_formation: OffFormation
var def_formation: DefFormation
var locked: Option


func _init(game, p: int) -> void:
	g = game
	player = p


func role_label() -> String:
	return ROLE_LABEL[role]


func is_locked() -> bool:
	return locked != null


## Inside a formation (picking the play) rather than picking the formation.
func in_formation() -> bool:
	return off_formation != null or def_formation != null


func formation_name() -> String:
	if off_formation != null:
		return off_formation.name
	return def_formation.name if def_formation != null else ""


## Personnel the offense has sent onto the field (visible to the defense), or null.
func shown_personnel() -> Personnel:
	if role != Role.OFFENSE:
		return null
	if locked != null and locked.off_play != null:
		return locked.off_play.formation.personnel
	return off_formation.personnel if off_formation != null else null


## What the other side can see coming onto the field: "12 PERSONNEL", "PUNT UNIT",
## "FIELD GOAL UNIT", or "" if nothing has been sent out yet.
func shown_unit() -> String:
	if role != Role.OFFENSE:
		return ""
	if locked != null and locked.kind == Option.Kind.SPECIAL:
		match locked.code:
			Option.FIELD_GOAL, Option.FAKE_FG_PASS, Option.FAKE_FG_RUN:
				return "FIELD GOAL UNIT"
			Option.PUNT, Option.FAKE_PUNT_PASS, Option.FAKE_PUNT_RUN:
				return "PUNT UNIT"
			_:
				return "HURRY-UP OFFENSE"
	var p := shown_personnel()
	return "" if p == null else p.code() + " PERSONNEL"


# ---------------------------------------------------------------- CPU control

## CPU: walk out a formation (its personnel becomes visible) without locking a play yet.
func ai_show_formation(f: OffFormation) -> void:
	off_formation = f
	def_formation = null
	locked = null


## CPU: lock in a call.
func ai_lock(o: Option) -> void:
	if o.off_play != null:
		off_formation = o.off_play.formation
	elif o.def_play != null and o.def_play.formation.group != "SPECIAL":
		def_formation = o.def_play.formation
	locked = o


## CPU: take back a locked call (e.g. to re-sub after the offense changes personnel).
func ai_unlock() -> void:
	locked = null
	def_formation = null


## Needs no input this snap (e.g. the defense during an extra point).
func is_passive() -> bool:
	return role == Role.WAITING or role == Role.NONE


## Switches sheets; any locked call is dropped when the situation changes.
func set_role(new_role: Role) -> void:
	if new_role != role:
		role = new_role
		tab = 0
		page = 0
		formation_page = 0
		off_formation = null
		def_formation = null
		locked = null


## After a snap: unlock and go back to the formation list (tab is kept).
func after_snap() -> void:
	locked = null
	off_formation = null
	def_formation = null
	page = formation_page
	tab = mini(tab, tabs().size() - 1)
	page = mini(page, page_count() - 1)


func clear() -> void:
	role = Role.NONE
	tab = 0
	page = 0
	formation_page = 0
	off_formation = null
	def_formation = null
	locked = null


# ---------------------------------------------------------------- input

func pick(slot: int) -> void:
	if is_passive() or is_locked():
		return
	var opts := options()
	var i := page * 3 + slot
	if i >= opts.size():
		return
	var o: Option = opts[i]
	if o.kind == Option.Kind.OFF_FORMATION:
		formation_page = page
		off_formation = o.off_formation
		page = 0
	elif o.kind == Option.Kind.DEF_FORMATION:
		formation_page = page
		def_formation = o.def_formation
		page = 0
	else:
		locked = o


func next_page() -> void:
	if is_locked():
		return
	page = (page + 1) % page_count()


func prev_page() -> void:
	if is_locked():
		return
	page = (page + page_count() - 1) % page_count()


## Unlock a call / back out of a formation / switch formation group.
func tab_or_unlock() -> void:
	if is_locked():
		locked = null
		return
	if in_formation():
		off_formation = null
		def_formation = null
		page = formation_page
		return
	tab = (tab + 1) % tabs().size()
	page = 0


# ---------------------------------------------------------------- sheets

func page_count() -> int:
	return maxi(1, int((options().size() + 2) / 3.0))


## The (up to) 3 options on the current page; null where the page runs out.
func visible_options() -> Array:
	var opts := options()
	var out := [null, null, null]
	for i in 3:
		var idx := page * 3 + i
		if idx < opts.size():
			out[i] = opts[idx]
	return out


func _two_point() -> bool:
	return g.play_filter == "TWO POINT"


func tabs() -> Array:
	match role:
		Role.OFFENSE:
			return ["COACH", "ALL", "SHOTGUN", "UNDER CENTER"] if _two_point() else ["COACH", "ALL", "SHOTGUN", "UNDER CENTER", "SPECIAL"]
		Role.DEFENSE:
			return ["COACH", "ALL", "BASE", "SUB", "HEAVY"] if _two_point() else ["COACH", "ALL", "BASE", "SUB", "HEAVY", "SPECIAL"]
		Role.KICKING:
			return ["KICKOFF"]
		Role.RECEIVING:
			return ["RETURN"]
		Role.PAT:
			return ["PAT"]
	return [""]


func _tab_name() -> String:
	var t := tabs()
	return t[mini(tab, t.size() - 1)]


func options() -> Array:
	var out := []
	if (role == Role.OFFENSE or role == Role.DEFENSE) and not in_formation() and _tab_name() == "COACH":
		return g.coach_for(player).suggestions()      # the coach's picks: they lock straight in
	match role:
		Role.OFFENSE:
			if off_formation != null:
				var best: Dictionary = g.coach_for(player).best_in(off_formation.name)
				for p in off_formation.plays:
					var o := Option.of_off_play(p)
					if p.name == best.get("name", ""):
						o.coach = best.why
					out.append(o)
			elif _tab_name() == "SPECIAL":
				out.append_array(_special_teams_offense())
			else:
				var grp := ""
				match _tab_name():
					"SHOTGUN": grp = "SHOTGUN"
					"UNDER CENTER": grp = "UNDER_CENTER"
				for f in OffensivePlaybook.by_group(grp):
					out.append(Option.of_off_formation(f))
		Role.DEFENSE:
			if def_formation != null:
				var best: Dictionary = g.coach_for(player).best_in(def_formation.name)
				for p in def_formation.plays:
					var o := Option.of_def_play(p)
					if p.name == best.get("name", ""):
						o.coach = best.why
					out.append(o)
			else:
				var grp := ""
				match _tab_name():
					"BASE": grp = "BASE"
					"SUB": grp = "SUB"
					"HEAVY": grp = "HEAVY"
					"SPECIAL": grp = "SPECIAL"
				if grp == "SPECIAL":
					# Special-teams calls are picked directly.
					for f in DefensivePlaybook.by_group(grp):
						for p in f.plays:
							out.append(Option.of_def_play(p))
				else:
					for f in DefensivePlaybook.by_group(grp):
						out.append(Option.of_def_formation(f))
		Role.KICKING:
			if g.safety_kickoff:
				out.append(Option.of(Option.Kind.KICK, "SAFETY KICK", "KICK", "Punt it away from your own 20.", Option.SAFETY_KICK))
				out.append(Option.of(Option.Kind.KICK, "ONSIDE KICK", "KICK", "Try to get the ball right back.", Option.ONSIDE))
			else:
				out.append(Option.of(Option.Kind.KICK, "KICKOFF", "KICK", "Deep kick. Touchback or return.", Option.KICKOFF))
				out.append(Option.of(Option.Kind.KICK, "ONSIDE KICK", "KICK", "25% to recover vs a normal return, 7% vs the hands team.", Option.ONSIDE))
				out.append(Option.of(Option.Kind.KICK, "SQUIB KICK", "KICK", "No touchback, no big return.", Option.SQUIB))
		Role.RECEIVING:
			out.append(Option.of(Option.Kind.RETURN, "KICK RETURN", "RETURN", "Normal return unit.", Option.RETURN))
			out.append(Option.of(Option.Kind.RETURN, "HANDS TEAM", "RETURN", "Stops onside kicks; short returns on deep kicks.", Option.HANDS_TEAM))
		Role.PAT:
			out.append(Option.of(Option.Kind.PAT, "EXTRA POINT", "KICK", "Kick for 1 point.", Option.EXTRA_POINT))
			out.append(Option.of(Option.Kind.PAT, "GO FOR TWO", "2-PT", "Run a play from the 2 for 2 points.", Option.GO_FOR_TWO))
	return out


static func _special_teams_offense() -> Array:
	var K := Option.Kind.SPECIAL
	return [
		Option.of(K, "FIELD GOAL", "KICK", "Block unit makes it riskier.", Option.FIELD_GOAL),
		Option.of(K, "PUNT", "KICK", "Flip the field.", Option.PUNT),
		Option.of(K, "QB SPIKE", "CLOCK", "Stop the clock, lose a down.", Option.SPIKE),
		Option.of(K, "FAKE SPIKE", "PASS", "Quick throw while they wait for a spike.", Option.FAKE_SPIKE),
		Option.of(K, "QB KNEEL", "CLOCK", "Lose a yard, keep the clock running.", Option.KNEEL),
		Option.of(K, "FAKE FG PASS", "FAKE", "Beats a block/return unit.", Option.FAKE_FG_PASS),
		Option.of(K, "FAKE FG RUN", "FAKE", "Beats a block/return unit.", Option.FAKE_FG_RUN),
		Option.of(K, "FAKE PUNT PASS", "FAKE", "Beats a block/return unit.", Option.FAKE_PUNT_PASS),
		Option.of(K, "FAKE PUNT RUN", "FAKE", "Beats a block/return unit.", Option.FAKE_PUNT_RUN),
	]
