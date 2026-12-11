class_name DefensivePlaybook
extends RefCounted
## The defensive playbook: formations grouped into base, sub (nickel/dime/quarter),
## heavy (goal line/bear) and special teams. Each call plays like one of the coverage
## families in DefensiveCall; the formation's package adds the personnel matchup.

static var _formations: Array = []


static func formations() -> Array:
	if _formations.is_empty():
		_build()
	return _formations


## Formations in a group ("" = every non-special group).
static func by_group(group: String) -> Array:
	var out := []
	for f in formations():
		if (group == "" and f.group != "SPECIAL") or f.group == group:
			out.append(f)
	return out


static func _f(n: String, pkg_id: String, group: String) -> DefFormation:
	var f := DefFormation.new(n, DefPackage.of(pkg_id), group)
	_formations.append(f)
	return f


static func _build() -> void:
	_f("4-3 Over", "BASE_43", "BASE") \
		.call_play("Cover 3 Sky", "COVER_3").call_play("Cover 1 Robber", "COVER_1_ROBBER") \
		.call_play("Cover 2 Sink", "COVER_2").call_play("Tampa 2", "TAMPA_2") \
		.call_play("Cover 4 Quarters", "COVER_4").call_play("Mike Blitz 1", "COVER_1") \
		.call_play("Strong Run Blitz", "RUN_BLITZ")
	_f("4-3 Under", "BASE_43", "BASE") \
		.call_play("Cover 3 Buzz", "COVER_3").call_play("Cover 6", "COVER_6") \
		.call_play("Will Fire Zone", "FIRE_ZONE").call_play("2 Man Under", "COVER_2_MAN") \
		.call_play("Cover 0 Blitz", "COVER_0")
	_f("3-4 Odd", "BASE_34", "BASE") \
		.call_play("Cover 3 Match", "COVER_3").call_play("Cover 1 Lurk", "COVER_1_ROBBER") \
		.call_play("Cover 2 Invert", "COVER_2").call_play("Cover 6", "COVER_6") \
		.call_play("OLB Fire Zone", "FIRE_ZONE").call_play("Edge Blitz 0", "COVER_0")
	_f("Nickel 4-2-5", "NICKEL", "SUB") \
		.call_play("Cover 3 Match", "COVER_3").call_play("Cover 1 Robber", "COVER_1_ROBBER") \
		.call_play("2 Man Under", "COVER_2_MAN").call_play("Tampa 2", "TAMPA_2") \
		.call_play("Cover 4 Quarters", "COVER_4").call_play("Cover 6", "COVER_6") \
		.call_play("Nickel Fire Zone", "FIRE_ZONE").call_play("Slot Blitz 0", "COVER_0")
	_f("Nickel 3-3-5", "NICKEL_335", "SUB") \
		.call_play("Cover 3 Sky", "COVER_3").call_play("Cover 1 Man", "COVER_1") \
		.call_play("Stack Fire Zone", "FIRE_ZONE").call_play("Mug Blitz 0", "COVER_0")
	_f("Dime 4-1-6", "DIME", "SUB") \
		.call_play("2 Man Under", "COVER_2_MAN").call_play("Cover 4 Quarters", "COVER_4") \
		.call_play("Cover 6", "COVER_6").call_play("Cover 1 Double", "COVER_1_ROBBER") \
		.call_play("Dime Fire Zone", "FIRE_ZONE")
	_f("Quarter 3-1-7", "QUARTER", "SUB") \
		.call_play("Prevent", "PREVENT").call_play("Cover 4 Drop", "COVER_4").call_play("Cover 3 Deep", "COVER_3")
	_f("46 Bear", "BEAR", "HEAVY") \
		.call_play("Bear Cover 1", "COVER_1").call_play("Bear Run Blitz", "RUN_BLITZ") \
		.call_play("Bear Cover 3", "COVER_3").call_play("Bear Zero", "COVER_0")
	_f("Goal Line 5-3", "GOAL_LINE", "HEAVY") \
		.call_play("GL Man", "GOAL_LINE").call_play("GL Run Stuff", "RUN_BLITZ") \
		.call_play("GL Zone", "COVER_2").call_play("Jam Blitz 0", "COVER_0")
	_f("Special Teams", "SPECIAL", "SPECIAL") \
		.call_play("FG Block", "FG_BLOCK").call_play("Punt Return", "PUNT_RETURN").call_play("Punt Block", "PUNT_BLOCK")


static func play_count() -> int:
	var n := 0
	for f in formations():
		n += f.plays.size()
	return n
