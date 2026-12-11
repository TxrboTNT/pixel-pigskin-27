class_name OffensivePlaybook
extends RefCounted
## The offensive playbook: formations by personnel, and the plays in each.
##
## Each play names an outcome engine (one of the original tuned play tables) and a
## concept (what it's good/bad against, see Matchup). Routes are role:code pairs drawn by PlayArt.
##
## Route codes:  go fade seam slant quick_out out dig curl hitch comeback post corner
##               flat wheel drag shallow cross sit swing screen bubble texas block
## Run codes:    dive iz oz power counter toss draw iso trap jet read qbdraw sneak fake lead
## QB:           boot (bootleg)

const WIDE := 20.0
const SLOT := 11.0
const TE := 6.0
const WING := 8.0
const ON := -0.4
const OFF := -1.2

static var _formations: Array = []


static func formations() -> Array:
	if _formations.is_empty():
		_build()
	return _formations


## "" = all groups.
static func by_group(group: String) -> Array:
	var out := []
	for f in formations():
		if group == "" or f.group == group:
			out.append(f)
	return out


static func all_plays() -> Array:
	var out := []
	for f in formations():
		out.append_array(f.plays)
	return out


static func play_count() -> int:
	return all_plays().size()


static func _formation(n: String, group: String, p: String) -> OffFormation:
	var f := OffFormation.new(n, group, Personnel.of(p))
	_formations.append(f)
	return f


static func _pass(f: OffFormation, n: String, engine: String, concept: String, primary: String, routes: String) -> void:
	f.plays.append(OffPlay.new(f, n, "PASS", engine, concept, "", primary, 1, routes))


static func _pa(f: OffFormation, n: String, engine: String, concept: String, primary: String, side: int, routes: String) -> void:
	f.plays.append(OffPlay.new(f, n, "PLAY_ACTION", engine, concept, "", primary, side, routes))


static func _screen(f: OffFormation, n: String, engine: String, concept: String, primary: String, routes: String) -> void:
	f.plays.append(OffPlay.new(f, n, "SCREEN", engine, concept, "", primary, 1, routes))


static func _run(f: OffFormation, n: String, engine: String, concept: String, carrier: String, side: int, routes: String) -> void:
	var primary := "RB" if carrier == "" or carrier == "RB" else ("QB" if carrier == "QB" else "Z")
	f.plays.append(OffPlay.new(f, n, "RUN", engine, concept, carrier, primary, side, routes))


static func _build() -> void:
	# ================= SHOTGUN =================
	var trips := _formation("Gun Trips TE", "SHOTGUN", "P11") \
		.at("X", -WIDE, ON).at("Y", TE, -0.5).at("H", SLOT, OFF).at("Z", WIDE - 2, ON) \
		.at("QB", 0, -5).at("RB", -2.5, -5)
	_pass(trips, "Stick", "DoubleSlants", "Stick", "Y", "X:slant Y:sit H:flat Z:go RB:block")
	_pass(trips, "Trips Flood", "Smash", "Flood", "H", "X:post Y:flat H:out Z:go RB:block")
	_pass(trips, "Y-Cross", "Dagger", "YCross", "Y", "X:dig Y:cross H:seam Z:post RB:swing")
	_screen(trips, "Trips Bubble", "WRScreen", "Bubble", "H", "X:hitch Y:block H:bubble Z:block RB:block")
	_run(trips, "Inside Zone", "InsideZone", "InsideZone", "RB", 1, "X:block Y:block H:block Z:block RB:iz")
	_run(trips, "HB Draw", "InsideZone", "Draw", "RB", 1, "X:go Y:block H:seam Z:go RB:draw")

	var doubles := _formation("Gun Doubles", "SHOTGUN", "P11") \
		.at("X", -WIDE, ON).at("H", -SLOT, OFF).at("Y", SLOT, OFF).at("Z", WIDE, ON) \
		.at("QB", 0, -5).at("RB", 2.5, -5)
	_pass(doubles, "Mesh", "Mesh", "Mesh", "H", "X:go H:drag Y:drag Z:corner RB:flat")
	_pass(doubles, "Smash", "Smash", "Smash", "H", "X:hitch H:corner Y:corner Z:hitch RB:block")
	_pass(doubles, "Four Verticals", "FourVerts", "FourVerts", "Y", "X:go H:seam Y:seam Z:go RB:block")
	_pass(doubles, "Double Slants", "DoubleSlants", "DoubleSlants", "X", "X:slant H:flat Y:sit Z:slant RB:swing")
	_pass(doubles, "Spacing", "Mesh", "Spacing", "Y", "X:hitch H:sit Y:sit Z:hitch RB:flat")
	_screen(doubles, "HB Screen", "HBScreen", "HBScreen", "RB", "X:go H:block Y:block Z:go RB:screen")
	_run(doubles, "Duo", "Duo", "Duo", "RB", -1, "X:block H:block Y:block Z:block RB:iz")

	var bunch := _formation("Gun Bunch", "SHOTGUN", "P11") \
		.at("X", -WIDE, ON).at("Y", 9, -0.6).at("H", 11, -1.6).at("Z", 10, -2.8) \
		.at("QB", 0, -5).at("RB", -2.5, -5)
	_pass(bunch, "Snag", "Mesh", "Snag", "Y", "X:go Y:sit H:corner Z:flat RB:block")
	_pass(bunch, "Dagger", "Dagger", "Dagger", "H", "X:go Y:flat H:dig Z:seam RB:block")
	_pass(bunch, "Bunch Drive", "Mesh", "Drive", "Y", "X:post Y:shallow H:dig Z:corner RB:flat")
	_screen(bunch, "Tunnel Screen", "WRScreen", "Tunnel", "Z", "X:go Y:block H:block Z:screen RB:block")
	_run(bunch, "Outside Zone", "OutsideZone", "OutsideZone", "RB", 1, "X:block Y:block H:block Z:block RB:oz")
	_run(bunch, "Counter", "PowerO", "Counter", "RB", 1, "X:block Y:block H:block Z:block RB:counter")

	var spread := _formation("Gun Spread", "SHOTGUN", "P10") \
		.at("X", -WIDE, ON).at("H", -SLOT, OFF).at("Y", SLOT, OFF).at("Z", WIDE, ON) \
		.at("QB", 0, -5).at("RB", -2.5, -5)
	_pass(spread, "Seattle", "FourVerts", "Seattle", "H", "X:hitch H:seam Y:seam Z:hitch RB:block")
	_pass(spread, "Mills", "Dagger", "Mills", "Z", "X:curl H:seam Y:dig Z:post RB:block")
	_pass(spread, "Slant Flat", "DoubleSlants", "SlantFlat", "X", "X:slant H:flat Y:flat Z:slant RB:block")
	_pass(spread, "Quick Outs", "DoubleSlants", "QuickOut", "Y", "X:quick_out H:quick_out Y:quick_out Z:quick_out RB:block")
	_run(spread, "QB Draw", "InsideZone", "QBDraw", "QB", 1, "X:go H:block Y:block Z:go RB:block QB:qbdraw")
	_run(spread, "Read Option", "OutsideZone", "ReadOption", "QB", -1, "X:block H:block Y:block Z:block RB:iz QB:read")

	var empty := _formation("Gun Empty", "SHOTGUN", "P10") \
		.at("X", -WIDE, ON).at("H", -12, OFF).at("A", 6, OFF).at("Y", 13, OFF).at("Z", WIDE, ON) \
		.at("QB", 0, -5)
	_screen(empty, "WR Screen", "WRScreen", "WRScreen", "Z", "X:hitch H:block A:sit Y:block Z:screen")
	_pass(empty, "Empty Levels", "Dagger", "Levels", "Y", "X:go H:dig A:sit Y:dig Z:go")
	_pass(empty, "Empty Shallow", "Mesh", "Shallow", "A", "X:go H:shallow A:drag Y:dig Z:comeback")
	_pass(empty, "Hail Mary", "HailMary", "HailMary", "Z", "X:go H:go A:seam Y:go Z:go")

	var twins := _formation("Gun Ace Twins", "SHOTGUN", "P12") \
		.at("X", -WIDE, ON).at("Y", -TE, -0.5).at("H", TE, -0.5).at("Z", WIDE, ON) \
		.at("QB", 0, -5).at("RB", 2.5, -5)
	_pa(twins, "PA Read", "PARead", "PARead", "Y", 1, "X:post Y:cross H:block Z:go RB:fake")
	_pass(twins, "Texas", "Mesh", "Texas", "RB", "X:dig Y:seam H:flat Z:go RB:texas")
	_pass(twins, "Curl Flats", "Smash", "CurlFlat", "X", "X:curl Y:flat H:flat Z:curl RB:block")
	_run(twins, "Power O", "PowerO", "PowerO", "RB", 1, "X:block Y:block H:block Z:block RB:power")
	_run(twins, "Pin Pull Sweep", "OutsideZone", "Stretch", "RB", -1, "X:block Y:block H:block Z:block RB:oz")

	var pistol := _formation("Pistol Strong", "SHOTGUN", "P12") \
		.at("X", -WIDE, ON).at("Y", TE, -0.5).at("H", WING, -1.6).at("Z", WIDE, OFF) \
		.at("QB", 0, -4).at("RB", 0, -7)
	_pa(pistol, "PA Boot", "PASlide", "PABoot", "Y", -1, "X:cross Y:flat H:corner Z:post RB:fake QB:boot")
	_pa(pistol, "PA Deep Shot", "PARead", "PAShot", "Z", 1, "X:go Y:seam H:block Z:post RB:fake")
	_run(pistol, "Pistol Zone Read", "OutsideZone", "ReadOption", "QB", 1, "X:block Y:block H:block Z:block RB:iz QB:read")
	_run(pistol, "Pistol Power", "PowerO", "PowerO", "RB", 1, "X:block Y:block H:block Z:block RB:power")
	_run(pistol, "HB Toss", "StrongToss", "Pitch", "RB", 1, "X:block Y:block H:block Z:block RB:toss")

	# ================= UNDER CENTER =================
	var ace := _formation("Singleback Ace", "UNDER_CENTER", "P12") \
		.at("X", -WIDE, ON).at("Y", -TE, -0.5).at("H", TE, -0.5).at("Z", WIDE, OFF) \
		.at("QB", 0, -1.3).at("RB", 0, -6.5)
	_run(ace, "Jet Sweep", "JetSweepPlay", "JetSweepPlay", "WR", -1, "X:block Y:block H:block Z:jet RB:block")
	_run(ace, "Ace Inside Zone", "InsideZone", "InsideZone", "RB", -1, "X:block Y:block H:block Z:block RB:iz")
	_run(ace, "Ace Counter", "PowerO", "Counter", "RB", 1, "X:block Y:block H:block Z:block RB:counter")
	_pa(ace, "PA Crossers", "PARead", "PACross", "Y", 1, "X:post Y:cross H:shallow Z:go RB:fake")
	_pass(ace, "Ace Stick", "DoubleSlants", "Stick", "H", "X:slant Y:flat H:sit Z:go RB:block")

	var sb_doubles := _formation("Singleback Doubles", "UNDER_CENTER", "P11") \
		.at("X", -WIDE, ON).at("H", -SLOT, OFF).at("Y", TE, -0.5).at("Z", WIDE, OFF) \
		.at("QB", 0, -1.3).at("RB", 0, -6.5)
	_run(sb_doubles, "HB Dive", "HBDive", "HBDive", "RB", 1, "X:block H:block Y:block Z:block RB:dive")
	_run(sb_doubles, "Stretch", "OutsideZone", "Stretch", "RB", 1, "X:block H:block Y:block Z:block RB:oz")
	_pa(sb_doubles, "PA Slide", "PASlide", "PASlide", "Y", -1, "X:go H:corner Y:flat Z:cross RB:fake QB:boot")
	_pass(sb_doubles, "Scissors", "FourVerts", "Scissors", "H", "X:post H:corner Y:seam Z:post RB:block")
	_pass(sb_doubles, "Doubles Levels", "Dagger", "Levels", "Y", "X:go H:dig Y:sit Z:dig RB:flat")

	var sb_bunch := _formation("Singleback Bunch", "UNDER_CENTER", "P11") \
		.at("X", -WIDE, ON).at("Y", 6, -0.6).at("H", 8, -1.6).at("Z", 7, -2.8) \
		.at("QB", 0, -1.3).at("RB", 0, -6.5)
	_pass(sb_bunch, "Bunch Flood", "Smash", "Flood", "H", "X:post Y:flat H:out Z:go RB:block")
	_pass(sb_bunch, "Bunch Spacing", "Mesh", "Spacing", "Y", "X:hitch Y:sit H:sit Z:flat RB:block")
	_screen(sb_bunch, "Bunch Jailbreak", "WRScreen", "Bubble", "Z", "X:go Y:block H:block Z:screen RB:block")
	_run(sb_bunch, "Bunch Duo", "Duo", "Duo", "RB", 1, "X:block Y:block H:block Z:block RB:iz")

	var i_pro := _formation("I-Form Pro", "UNDER_CENTER", "P21") \
		.at("X", -WIDE, ON).at("Y", TE, -0.5).at("Z", WIDE, OFF) \
		.at("QB", 0, -1.3).at("F", 0, -4).at("RB", 0, -7)
	_run(i_pro, "Iso", "Duo", "Iso", "RB", 1, "X:block Y:block Z:block F:lead RB:iso")
	_run(i_pro, "HB Toss", "StrongToss", "StrongToss", "RB", 1, "X:block Y:block Z:block F:lead RB:toss")
	_run(i_pro, "I-Form Power", "PowerO", "PowerO", "RB", 1, "X:block Y:block Z:block F:lead RB:power")
	_pa(i_pro, "PA Boot Over", "PASlide", "PABoot", "Y", -1, "X:cross Y:flat Z:post F:flat RB:fake QB:boot")
	_pa(i_pro, "PA Post", "PARead", "PAShot", "X", 1, "X:post Y:block Z:go F:block RB:fake")
	_pass(i_pro, "Pro Curl Flat", "Smash", "CurlFlat", "Z", "X:curl Y:seam Z:curl F:flat RB:block")

	var i_tight := _formation("I-Form Tight", "UNDER_CENTER", "P22") \
		.at("Y", -TE, -0.5).at("H", TE, -0.5).at("Z", WIDE, OFF) \
		.at("QB", 0, -1.3).at("F", 0, -4).at("RB", 0, -7)
	_run(i_tight, "Iso Lead", "Duo", "Iso", "RB", -1, "Y:block H:block Z:block F:lead RB:iso")
	_run(i_tight, "Trap", "HBDive", "Trap", "RB", 1, "Y:block H:block Z:block F:block RB:trap")
	_run(i_tight, "Counter Trey", "PowerO", "Counter", "RB", 1, "Y:block H:block Z:block F:block RB:counter")
	_run(i_tight, "Toss Crack", "StrongToss", "Pitch", "RB", 1, "Y:block H:block Z:block F:lead RB:toss")
	_pa(i_tight, "PA Y Corner", "PARead", "PAShot", "H", 1, "Y:block H:corner Z:post F:flat RB:fake")

	var strong_i := _formation("Strong I", "UNDER_CENTER", "P21") \
		.at("X", -WIDE, ON).at("Y", TE, -0.5).at("Z", WIDE, OFF) \
		.at("QB", 0, -1.3).at("F", 2, -4).at("RB", 0, -7)
	_run(strong_i, "Strong Power", "PowerO", "PowerO", "RB", 1, "X:block Y:block Z:block F:lead RB:power")
	_run(strong_i, "Off Tackle Stretch", "OutsideZone", "Stretch", "RB", 1, "X:block Y:block Z:block F:lead RB:oz")
	_run(strong_i, "Weak Iso", "Duo", "Iso", "RB", -1, "X:block Y:block Z:block F:lead RB:iso")
	_run(strong_i, "Strong I Draw", "InsideZone", "Draw", "RB", 1, "X:go Y:block Z:go F:block RB:draw")
	_pa(strong_i, "PA Flood", "PASlide", "PABoot", "Y", 1, "X:cross Y:flat Z:out F:block RB:fake QB:boot")

	var goal := _formation("Goal Line", "UNDER_CENTER", "P23") \
		.at("Y", -TE, -0.5).at("H", TE, -0.5).at("A", WING, -1.5) \
		.at("QB", 0, -1.3).at("F", 0, -4).at("RB", 0, -7)
	_run(goal, "QB Sneak", "QBSneak", "QBSneak", "QB", 1, "Y:block H:block A:block F:block RB:block QB:sneak")
	_run(goal, "GL Dive", "HBDive", "HBDive", "RB", -1, "Y:block H:block A:block F:lead RB:dive")
	_run(goal, "GL Power", "PowerO", "PowerO", "RB", 1, "Y:block H:block A:block F:lead RB:power")
	_run(goal, "GL Toss", "StrongToss", "Pitch", "RB", 1, "Y:block H:block A:block F:lead RB:toss")
	_pa(goal, "GL PA TE Flat", "PASlide", "PABoot", "H", 1, "Y:block H:flat A:corner F:block RB:fake QB:boot")
