extends Node
## Plays a scripted session through the real screens and saves screenshots.
##   Godot --path . -- --shots=/some/dir [--pads=1]

var main
var out_dir := ""
var _steps := []
var _i := 0
var _wait := 0.0
var _busy := false
var _had_depth := true


var _depth_before: PackedStringArray = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	_depth_before = DirAccess.get_files_at("user://depth") if DirAccess.dir_exists_absolute("user://depth") else PackedStringArray()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--pads="):
			Controls.fake_pads = int(a.trim_prefix("--pads="))
	var pad := Controls.fake_pads > 0
	Session.broadcast = "ESPN"
	# Scripted runs skip the jersey step (its own scenario, --kits, shows it).
	Session.kit_step = OS.get_cmdline_user_args().has("--kits")
	if Session.kit_step:
		var args := OS.get_cmdline_user_args()
		for a in args:
			if a.begins_with("--teams="):
				var parts := a.trim_prefix("--teams=").split(",")
				Session.home_num = int(parts[0])
				Session.away_num = int(parts[1])
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900); _shot("k0_teams")
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1200); _shot("k1_kits")
		_cmd({p = 0, a = "NEXT", src = "key"}); _add("wait", 400); _shot("k2_next")
		_cmd({p = 0, a = "NEXT", src = "key"}); _add("wait", 400); _shot("k3_next")
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500); _shot("k4_coin")
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--wasd"):
		Franchise.save_path = "user://franchise/test_franchise.json"
		var w := {p = 0, a = "PICK", i = 1, src = "key"}
		var sk := {p = 0, a = "TAB", src = "key"}
		var ok := {p = -1, a = "CONTINUE", src = "key"}
		_add("wait", 5000)
		_cmd(sk); _add("wait", 300); _cmd(sk); _add("wait", 300); _shot("k01_main_s_s")
		_cmd(w); _add("wait", 300); _shot("k02_main_w")          # GAME MODES
		_cmd(ok); _add("wait", 400); _cmd(ok); _add("wait", 400)    # -> franchise menu
		_cmd(sk); _add("wait", 200); _cmd(ok); _add("wait", 400)   # NEW FRANCHISE -> picker
		_cmd(sk); _add("wait", 200); _cmd(sk); _add("wait", 200); _cmd(w); _add("wait", 300); _shot("k03_picker")
		_cmd(ok); _add("wait", 300); _cmd(ok); _add("wait", 1500)
		_cmd(sk); _add("wait", 200); _cmd(sk); _add("wait", 200); _cmd(sk); _add("wait", 300); _shot("k04_hub_s_s_s")
		_add("hub", "stats"); _add("wait", 300)
		_cmd(sk); _add("wait", 200); _cmd(sk); _add("wait", 300); _shot("k05_stats")
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--card"):
		# Player cards: a franchise 2+ seasons in, from the roster screen and league stats.
		Franchise.save_path = "user://franchise/test_franchise.json"
		var ck := {p = -1, a = "CARD", src = "key"}
		var nx := {p = 0, a = "NEXT", src = "key"}
		_add("wait", 3000)
		_add("franchise", "card_setup"); _add("wait", 1200)
		_add("hub", "roster"); _add("wait", 900)
		_add("franchise", "pick_hurt"); _add("wait", 300); _shot("c01_roster_injured")
		_cmd(ck); _add("wait", 300); _shot("c02_card_overview_hurt")
		_cmd(nx); _cmd(nx); _cmd(nx); _add("wait", 300); _shot("c03_card_injuries_hurt")
		_cmd(ck); _add("franchise", "pick_vet"); _cmd(ck); _add("wait", 300); _shot("c04_card_overview_vet")
		_cmd(nx); _add("wait", 300); _shot("c05_card_ratings")
		_cmd(nx); _add("wait", 300); _shot("c06_card_stats")
		_cmd(nx); _add("wait", 300); _shot("c07_card_injuries")
		_cmd(nx); _add("wait", 300); _shot("c08_card_history")
		_cmd({p = 0, a = "TAB", src = "key"}); _add("wait", 300); _shot("c09_card_next_player")
		_cmd(ck); _cmd({p = -1, a = "QUIT", src = "key"}); _add("wait", 900)
		_add("hub", "stats"); _add("wait", 400)
		_cmd(ck); _add("wait", 300); _shot("c10_stats_card")
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--bugs"):
		# Every network's scorebug in a live game (exhibition: Chiefs vs Eagles).
		_had_depth = Roster.has_saved_depth("Smoke")
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		for k in 2:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1500)
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1500)
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 6000)
		_add("late", 0)
		for n in Tv.NETS:
			_add("net", n); _add("wait", 250); _shot("b_" + n.to_lower())
		_add("late", 1)
		_add("net", "NETFLIX"); _add("wait", 250); _shot("b_netflix_urgent")
		_add("net", "NBC"); _add("wait", 250); _shot("b_nbc_late")
		_add("late", 2)
		for n in ["FOX", "ESPN"]:
			_add("net", n); _add("wait", 250); _shot("b_final_" + n.to_lower())
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--two"):
		# 2 players in action mode (run with --pads=1: keyboard = P1, controller = P2): menus,
		# then live snaps with a human on each side (no stick input: their men play it out).
		Session.action = true
		_add("wait", 1200); _shot("t0_menu")
		_add("two_go", 0); _add("wait", 1200); _shot("t1_teams")
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _cmd({p = 1, a = "PICK", i = 0, src = "pad"}); _add("wait", 2200)
		_cmd({p = 1, a = "PICK", i = 0, src = "pad"}); _add("wait", 2600)
		for k in 2:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _cmd({p = 1, a = "PICK", i = 0, src = "pad"}); _add("wait", 900)
		_shot("t2_coin")
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500); _shot("t2b_kick_call")
		for k in 4:
			_add("two_until_presnap", 60000); _add("wait", 700); _shot("t3_pre_%d" % k)
			_add("two_snap", 0); _add("live_at", 1.3); _shot("t4_live_%d" % k)
			_add("live_at", 2.4); _shot("t5_live_%d" % k)
			_add("two_settle", 30000)
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--action"):
		# Action mode: a live snap (throw to receiver 1), shot along the way.
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		# A field goal with the kick meter first.
		_add("force_fg", 30000); _add("wait", 600); _shot("k0_meter_power")
		_add("press_space", 0); _add("wait", 500); _shot("k1_meter_accuracy")
		_add("press_space", 0); _add("wait", 700); _shot("k2_kick")
		_add("wait", 1200); _shot("k3_kick_air")
		for k in 3:
			_add("live_wait", 0)
			_add("call_until_presnap", 30000)
			_add("wait", 1200); _shot("a%d_0_presnap" % k)
			_add("call_and_snap", 30000)                         # the CPU calls P1's play; snap it
			_add("live_at", 0.4); _shot("a%d_1_snap" % k)
			_add("live_at", 1.6); _shot("a%d_2_drop" % k)
			_cmd({p = -1, a = "MODE", i = 1, src = "key"})       # throw to receiver 1
			_add("live_at", 2.2); _shot("a%d_3_air" % k)
			_add("live_at", 3.2); _shot("a%d_4_after" % k)
			_add("wait", 2500); _shot("a%d_5_result" % k)
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--ballfx"):
		# The football and the play effects: the kickoff on the tee and in the air, then passes
		# shot in bursts (the ball in flight, receivers going up for it, catches / break-ups /
		# picks, tackles).
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		_add("force_fg", 30000); _add("wait", 400); _shot("f0_set")
		_add("press_space", 0); _add("wait", 450); _add("press_space", 0)
		for j in 10:
			_add("wait", 160); _shot("f1_kick_%02d" % j)
		for k in 6:
			_add("live_wait", 0)
			_add("call_until_presnap", 30000)
			_add("call_and_snap", 30000)
			_add("live_at", 1.5)
			_cmd({p = -1, a = "MODE", i = 1 + k % 3, src = "key"})
			for j in 16:
				_add("wait", 170); _shot("p%d_%02d" % [k, j])
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--rig"):
		# Forces each pass outcome (through the sim's own paths) to check how it looks:
		# an interception, a pass broken up, a drop.
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		for how in ["int", "pbu", "drop"]:
			_add("live_wait", 0)
			if how == "int":
				_add("rig_pass", {how = "", ms = 60000.0})      # just until the ball is in the air
				for j in 4:
					_shot("air_%d" % j); _add("wait", 90)
			_add("rig_pass", {how = how, ms = 60000.0})
			for j in 14:
				_add("wait", 150); _shot("%s_%02d" % [how, j])
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--rush"):
		# The pass rush: a called line stunt (its play art), then the user's defensive tackle
		# working his moves on the guard.
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		for k in 3:
			_add("settle", 40000)
			_add("situation", {pb = false, down = 3, dist = 9, yl = 40})
			_add("def_presnap", {stunt = ["TE", "ET", "TWIST"][k], ms = 30000.0})
			_add("wait", 700); _shot("s%d_stunt_art" % k)
			_add("until_live", 20000)
			for j in 10:
				_add("rush_moves", 0); _add("wait", 160); _shot("s%d_%02d" % [k, j])
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--flags"):
		# Penalties: a false start (dead ball), defensive pass interference with the user
		# choosing (accept), offensive holding the CPU decides; plus catches along the way.
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		_add("settle", 40000)
		_add("situation", {pb = true, down = 2, dist = 7, yl = 40})
		_add("force_foul", "FALSE_START")
		_add("call_until_presnap", 30000); _add("wait", 300)
		_cmd({p = -1, a = "CONTINUE", src = "key"})           # snap -> the flag
		_add("wait", 700); _shot("f0_false_start")
		_add("settle", 40000)
		_add("situation", {pb = true, down = 3, dist = 6, yl = 45})
		_add("force_foul", "DPI")
		_add("rig_pass", {how = "", ms = 60000.0})
		for j in 5:
			_add("wait", 120); _shot("f1_catch_%d" % j)
		_add("until_flag", 20000); _add("wait", 3200); _shot("f2_dpi_choice")
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 600); _shot("f3_dpi_accepted")
		_add("settle", 40000)
		_add("situation", {pb = false, down = 1, dist = 10, yl = 30})
		_add("force_foul", "HOLDING")
		_add("def_presnap", {stunt = "NONE", ms = 30000.0})
		_add("until_live", 20000); _add("live_wait", 0); _add("wait", 2400); _shot("f4_holding_cpu")
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--throw"):
		# The quarterback's throw (pocket, windup, release, follow-through) and the tackle after.
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		for k in 3:
			_add("settle", 40000)
			_add("situation", {pb = true, down = 1, dist = 10, yl = 35})
			_add("throw_now", 60000)
			for j in 8:
				_shot("t%d_%02d" % [k, j]); _add("wait", 70)
			for j in 10:
				_add("wait", 200); _shot("t%d_after_%02d" % [k, j])
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--motion"):
		# Pre-snap motion: the picked man (ring), running across, his defender going with him.
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		for k in 2:
			_add("settle", 40000)
			_add("situation", {pb = true, down = 1, dist = 10, yl = 35})
			_add("call_until_presnap", 30000); _add("wait", 600); _shot("m%d_0_set" % k)
			_cmd({p = 0, a = "NEXT", src = "pad"}); _add("wait", 300); _shot("m%d_1_dpad" % k)
			_add("run_motion", 700.0); _shot("m%d_2_motion" % k)
			_add("run_motion", 700.0); _shot("m%d_3_motion" % k)
			_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 500); _shot("m%d_4_snap" % k)
			_add("live_wait", 0)
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--menus"):
		_add("wait", 1500); _shot("menu_0")
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 1200); _shot("menu_1")
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--kickoff"):
		# The opening kickoff, start to finish (the call, the meter, the kick, the return).
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"})
		for j in 6:
			_add("wait", 450); _shot("open_%d" % j)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"})
		for j in 40:
			_add("wait", 350); _add("meter_space", 0); _shot("ko_%02d" % j)
		# Then the user kicking off.
		_add("settle", 40000)
		_add("user_kickoff", 0); _add("wait", 1500); _shot("uk_call")
		_cmd({p = 0, a = "PICK", i = 0, src = "key"})
		_add("meter_good", {stage = 0, ms = 30000.0}); _shot("uk_meter1")
		_add("meter_good", {stage = 1, ms = 30000.0}); _shot("uk_meter2")
		_add("meter_good", {stage = 2, ms = 30000.0})
		for j in 30:
			_add("wait", 110); _shot("uk_%02d" % j)
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--returns"):
		# Coach suggestions on both sides of the ball, then a punt return with the camera
		# turned around (the user's returner running up the screen).
		Session.action = true
		_add("wait", 1200)
		_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
		for i in 13:
			_cmd({p = 0, a = "NEXT", src = "key"})
		for i in 17:
			_cmd({p = 1, a = "NEXT", src = "key"})
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 5000)
		for i in 3:
			_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
		_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 2500)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800)
		_add("until_snap", 12000); _add("wait", 9000)
		_add("settle", 40000)
		_add("situation", {pb = true, down = 3, dist = 8, yl = 42}); _add("wait", 900); _shot("c0_coach_offense")
		_add("situation", {pb = false, down = 3, dist = 2, yl = 55}); _add("wait", 3500); _shot("c1_coach_defense")
		_add("situation", {pb = false, down = 4, dist = 8, yl = 35})
		_add("p1_coach_until_live", 30000)
		_add("wait", 300); _shot("r0_snap")
		for t in [1.6, 3.2, 4.2, 5.2, 6.4]:
			_add("live_at", t); _shot("r_%.1f" % t)
		_add("wait", 2500); _shot("r9_after")
		_add("quit", 0)
		return
	if OS.get_cmdline_user_args().has("--supersim"):
		_supersim_steps()
		return
	if OS.get_cmdline_user_args().has("--franchise"):
		Franchise.save_path = "user://franchise/test_franchise.json"
		_franchise_steps()
		return
	_add("wait", 1200); _shot("01_title")
	_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
	for i in 13:
		_cmd({p = 0, a = "NEXT", src = "key"})       # P1 -> Chiefs
	for i in 17:
		_cmd({p = 0, a = "NEXT", src = "pad", bumper = true} if pad else {p = 1, a = "NEXT", src = "key"})   # opponent -> Eagles
	_add("wait", 300); _shot("02_team_select")
	# Roster & depth chart (the depth change is undone with "best first" and the saved
	# file removed at the end if it didn't exist before).
	_had_depth = Roster.has_saved_depth("Smoke")
	_cmd({p = 0, a = "PICK", i = 1, src = "key"}); _add("wait", 900); _shot("03a_roster_all")
	_cmd({p = -1, a = "SCROLL", dir = "left", src = "key"})
	_cmd({p = 0, a = "PICK", i = 1, src = "key"}); _add("wait", 200); _shot("03b_roster_sorted_age")
	for i in 4:
		_cmd({p = 0, a = "NEXT", src = "key"})      # -> WR
	_add("wait", 200); _shot("03c_roster_wr")
	_cmd({p = -1, a = "BOX", src = "key"}); _add("wait", 200); _shot("03d_depth_wr")
	_cmd({p = 0, a = "NEXT", src = "key"}); _cmd({p = 0, a = "NEXT", src = "key"})   # -> OL
	_cmd({p = -1, a = "SCROLL", dir = "down", src = "key"}); _cmd({p = -1, a = "SCROLL", dir = "down", src = "key"})
	_cmd({p = -1, a = "CONTINUE", src = "key"}); _cmd({p = -1, a = "SCROLL", dir = "up", src = "key"})
	_add("wait", 200); _shot("03e_depth_ol_moving")
	_cmd({p = -1, a = "CONTINUE", src = "key"})
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 200); _shot("03f_depth_ol_reset")
	for i in 9:
		_cmd({p = 0, a = "NEXT", src = "key"})      # -> KR
	_add("wait", 200); _shot("03g_depth_kr")
	_cmd({p = -1, a = "BOX", src = "key"})
	_cmd({p = -1, a = "QUIT", src = "key"}); _add("wait", 900); _shot("03h_back_to_teams")
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1300); _shot("03_coin_cpu_calling")
	_add("wait", 3600); _shot("04_coin_result")
	for i in 3:
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
	_shot("05_coin_ready")
	_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 900); _shot("06_kickoff")
	_add("wait", 2500)
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 800); _shot("07a_ko_lineup")
	_add("until_snap", 12000); _add("wait", 2500); _shot("07b_ko_air")
	_add("wait", 2300); _shot("07c_ko_return")
	_add("wait", 2000); _shot("07d_ko_after")
	_add("wait", 1500)
	for k in 5:
		_add("wait", 400); _shot("1%d_a_formations" % k)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 2200); _shot("1%d_b_plays" % k)
		_cmd({p = 0, a = "PICK", i = 1, src = "key"}); _add("wait", 2600); _shot("1%d_c_presnap" % k)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1100); _shot("1%d_d_adjust" % k)
		_cmd({p = 0, a = "PICK", i = 2, src = "key"}); _add("wait", 1300); _shot("1%d_e_play" % k)
		_add("until_snap", 12000); _add("wait", 900); _shot("1%d_f_play" % k)
		_add("wait", 4500); _shot("1%d_g_after" % k)
	# Goal-line snaps to catch a touchdown celebration.
	for k in 3:
		_add("goal", 0)
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1500)
		_cmd({p = 0, a = "PICK", i = 1, src = "key"}); _add("wait", 6000)
		_cmd({p = 0, a = "PICK", i = 2, src = "key"}); _add("wait", 4200); _shot("3%d_a_goal_play" % k)
		_add("wait", 1800); _shot("3%d_b_goal_after" % k)
		_add("wait", 2500)
	_cmd({p = -1, a = "BOX", src = "key"}); _add("wait", 300); _shot("20_box_score")
	_cmd({p = -1, a = "BOX", src = "key"}); _cmd({p = -1, a = "QUIT", src = "key"}); _add("wait", 300); _shot("21_quit_prompt")
	_add("quit", 0)


## Main menu and franchise mode: menus, a new franchise, the hub screens, a played game
## (ended right away), supersim, stats, awards, the Hall of Fame, pick trades and the draft.
func _franchise_steps() -> void:
	var key := func(a: String, extra: Dictionary = {}) -> void:
		var c := {p = -1, a = a, src = "key"}
		c.merge(extra)
		_cmd(c)
	var hub := func(action: String, shot: String, wait: float = 400.0) -> void:
		_add("hub", action); _add("wait", wait); _shot(shot)
	_add("wait", 3000); _shot("f01_main")
	key.call("SCROLL", {dir = "down"}); _add("wait", 300); key.call("CONTINUE"); _add("wait", 400)
	key.call("CONTINUE"); _add("wait", 300); _shot("f04_franchise_menu")
	key.call("SCROLL", {dir = "down"})
	key.call("CONTINUE"); _add("wait", 300); _shot("f05_pick_team")
	key.call("CONTINUE"); key.call("CONTINUE"); _add("wait", 1200); _shot("f06_hub")
	hub.call("schedule", "f07_schedule"); key.call("QUIT")
	# Play the week's game: coin toss, a few seconds, then end it.
	hub.call("play", "f08_coin", 1300)
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 4000)
	for i in 3:
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
	key.call("CONTINUE"); _add("wait", 2500)
	_add("franchise", "end_game"); _add("wait", 500); _shot("f09_final")
	key.call("CONTINUE"); _add("wait", 1200); _shot("f10_hub_after_game")
	# Supersim to week 8.
	hub.call("supersim", "f11_supersim")
	for i in 5:
		key.call("SCROLL", {dir = "right"})
	_add("wait", 200); _shot("f12_supersim_week")
	key.call("CONTINUE"); _add("wait", 3000); _shot("f13_after_supersim")
	hub.call("stats", "f14_stats_passing")
	key.call("NEXT", {p = 0}); key.call("NEXT", {p = 0}); _add("wait", 200); _shot("f15_stats_receiving")
	key.call("CONTINUE"); _add("wait", 200); _shot("f16_player_card")
	key.call("QUIT"); key.call("QUIT")
	hub.call("trade", "f17_trade_players")
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 200)
	key.call("CONTINUE"); key.call("SCROLL", {dir = "right"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"})
	key.call("CONTINUE"); _add("wait", 200); _shot("f18_trade_picks")
	_cmd({p = 0, a = "PICK", i = 1, src = "key"}); _add("wait", 300); _shot("f19_trade_result")
	key.call("QUIT")
	# Rest of the season and playoffs.
	_add("franchise", "season"); _add("wait", 300); _shot("f20_playoffs_hub")
	hub.call("stats", "f21_stats_playoffs"); key.call("QUIT")
	_add("franchise", "to_sb"); _add("wait", 300); _shot("f21b_pro_bowl_hub")
	hub.call("pro_bowl", "f21c_pro_bowl_coin", 1300)
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 4000)
	for i in 3:
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
	key.call("CONTINUE"); _add("wait", 2500); _shot("f21d_pro_bowl_game")
	key.call("SIM"); _add("wait", 300); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"}); key.call("SCROLL", {dir = "down"})
	key.call("CONTINUE"); _cmd({p = 0, a = "PICK", i = 0, src = "key"}); _cmd({p = 0, a = "PICK", i = 0, src = "key"})
	_add("wait", 4000); _shot("f21e_pro_bowl_simming")
	_add("until_over", 60000); _add("wait", 600); _shot("f21f_pro_bowl_final")
	key.call("CONTINUE"); _add("wait", 1200); _shot("f21g_hub_after_pro_bowl")
	hub.call("honors", "f21h_awards"); key.call("NEXT", {p = 0}); _add("wait", 200); _shot("f21i_pro_bowl_tab")
	key.call("QUIT")
	_add("franchise", "offseason"); _add("wait", 300); _shot("f22_offseason_hub")
	hub.call("honors", "f23_awards")
	key.call("NEXT", {p = 0}); _add("wait", 200); _shot("f24_hof")
	key.call("CONTINUE"); _add("wait", 200); _shot("f25_hof_card")
	key.call("QUIT"); key.call("QUIT")
	_add("franchise", "draft"); _add("wait", 300)
	hub.call("draft", "f26_draft_room", 600)
	key.call("QUIT")
	_add("franchise", "years"); _add("wait", 300)
	hub.call("honors", "f27_awards_later")
	key.call("NEXT", {p = 0}); _add("wait", 200); _shot("f28_hof_later")
	key.call("CONTINUE"); _add("wait", 200); _shot("f29_hof_card_later")
	_add("quit", 0)


## Play Now vs the CPU, then the in-game supersim: menu, simming (normal / fast), a stop.
func _supersim_steps() -> void:
	_add("wait", 1200)
	_cmd({p = -1, a = "MODE", i = 1, src = "key"}); _add("wait", 900)
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1300)
	_add("wait", 3600)
	for i in 3:
		_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1600)
	_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 1500)
	_cmd({p = -1, a = "SIM", src = "key"}); _add("wait", 300); _shot("s01_menu")
	for i in 3:
		_cmd({p = -1, a = "SCROLL", dir = "down", src = "key"})
	_cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 1800); _shot("s02_simming")
	_add("wait", 2500); _shot("s03_simming")
	_add("wait", 2500); _shot("s04_simming")
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 2000); _shot("s05_fast")
	_add("wait", 2500); _shot("s06_fast")
	_cmd({p = 0, a = "PICK", i = 1, src = "key"}); _add("wait", 300); _shot("s07_jumped")
	_cmd({p = -1, a = "QUIT", src = "key"}); _add("wait", 2500); _shot("s07b_cancelled")
	_cmd({p = -1, a = "SIM", src = "key"}); _cmd({p = -1, a = "CONTINUE", src = "key"}); _add("wait", 300)
	_add("until_stop", 90000); _add("wait", 400); _shot("s07c_key_moment")
	_cmd({p = -1, a = "SIM", src = "key"}); _cmd({p = -1, a = "SCROLL", dir = "up", src = "key"})
	_cmd({p = -1, a = "CONTINUE", src = "key"})
	_cmd({p = 0, a = "PICK", i = 0, src = "key"}); _cmd({p = 0, a = "PICK", i = 0, src = "key"}); _add("wait", 1500); _shot("s08_instant")
	_add("until_over", 60000); _add("wait", 600); _shot("s09_final")
	_add("quit", 0)


var _p2_coach: CpuCoach


func _add(kind: String, v) -> void:
	_steps.append([kind, v])


func _cmd(c: Dictionary) -> void:
	_steps.append(["cmd", c])
	_steps.append(["wait", 60])


func _shot(n: String) -> void:
	_steps.append(["shot", n])


func _process(delta: float) -> void:
	if _busy or _i >= _steps.size():
		return
	if _wait > 0:
		_wait -= delta * 1000.0
		return
	var s: Array = _steps[_i]
	_i += 1
	match s[0]:
		"wait": _wait = s[1]
		"cmd": main.dispatch(s[1])
		"until_snap":
			var gm2: Game = main.screens["game"].game
			if not gm2.animating() and s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1      # keep waiting on this step
		"until_stop":
			var gm5: Game = main.screens["game"].game
			if gm5.supersim != "" and s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1
		"until_over":
			var gm4: Game = main.screens["game"].game
			if not gm4.clock.game_over and s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1
		"goal":
			var gm: Game = main.screens["game"].game
			if gm.play_filter == "ALL" and not gm.trigger_kickoff:
				gm.yardline = 97
				gm.down = 1
				gm.distance = 3
		"shot": _capture(s[1])
		"rig_pass":
			var gr: Game = main.screens["game"].game
			var st: Dictionary = s[1]
			if st.ms > 0:
				st.ms -= delta * 1000.0
				_i -= 1
				var sm := gr.live_sim
				if sm == null:
					if gr.presnap != null and gr.player_ball:
						gr.presnap.snap()
					elif gr.presnap == null and not gr.animating() and not gr.lineup:
						gr.sim_coach.update(delta * 1000.0)
				else:
					if gr.player_ball and sm.can_throw() and sm.t > 1.5:
						sm.human_pass(0)
					if st.how == "" and sm.ball_state == "air" and sm.air.get("kind", "") == "pass" and sm.t - float(sm.air.t0) > 0.25:
						st.ms = 0.0
					elif st.how != "" and sm.ball_state == "air" and sm.air.get("kind", "") == "pass" and float(sm.air.t1) - sm.t < 0.07:
						var d: SimAgent = sm._nearest(sm.air.to, sm.defense)
						match st.how:
							"int": sm._intercept(d)
							"pbu": sm._whistle("incomplete", {target = sm.air.target, broken_up = d})
							"drop": sm._whistle("incomplete", {target = sm.air.target, dropped = true})
						st.ms = 0.0
		"def_presnap":
			var gd: Game = main.screens["game"].game
			if gd.live_sim != null and gd.live_sim.wait_meter and gd.live_sim.kick_input.is_empty():
				gd.live_sim.kick_input = {power = 0.85, aim = 0.0, acc = 0.9}
			var sd: Dictionary = s[1]
			if (gd.presnap == null or gd.player_ball) and sd.ms > 0:
				sd.ms -= delta * 1000.0
				_i -= 1
				if gd.presnap != null and gd.player_ball:
					gd.presnap.snap()
				elif not gd.animating() and not gd.lineup and gd.live_sim == null:
					gd.sim_coach.update(delta * 1000.0)
			elif gd.presnap != null:
				gd.presnap.set_stunt(sd.stunt)
				gd.presnap._cpu_off_snap_ms = 2500.0       # time for the shot
				var best := -1
				for i in gd.play_view.actors.size():
					var a: PlayView.Actor = gd.play_view.actors[i]
					if not a.off and a.role == "DL" and (best < 0 or absf(a.pos.x) < absf(gd.play_view.actors[best].pos.x)):
						best = i
				gd.presnap_pick = best
		"until_live":
			var gu: Game = main.screens["game"].game
			if gu.live_sim == null and s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1
		"rush_moves":
			var gm9: Game = main.screens["game"].game
			var sm9 := gm9.live_sim
			if sm9 != null and sm9.can_rush_move():
				sm9.human_rush_move(["swim", "spin", "bull", "cross_chop"][randi() % 4])
		"throw_now":
			var gt: Game = main.screens["game"].game
			var smt := gt.live_sim
			if s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1
				if smt == null:
					if gt.live_sim == null and gt.presnap != null and gt.player_ball:
						gt.presnap.snap()
					elif gt.presnap == null and not gt.animating() and not gt.lineup:
						gt.sim_coach.update(delta * 1000.0)
				elif not smt.windup.is_empty():
					s[1] = 0.0                       # winding up: start shooting
				elif smt.can_throw() and smt.t > 1.3:
					smt.human_pass(0)
		"run_motion":
			var gmo: Game = main.screens["game"].game
			if gmo.presnap != null and gmo.offense_pick >= 0 and s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1
				var am: PlayView.Actor = gmo.play_view.actors[gmo.offense_pick]
				var hx: float = am.home.x
				gmo.move_offense_pick(-signf(hx) if hx != 0.0 else 1.0, delta)
		"force_foul":
			main.screens["game"].game.penalties.force = s[1]
		"until_flag":
			var gq: Game = main.screens["game"].game
			if gq.live_sim != null and gq.live_sim.wait_meter and gq.live_sim.kick_input.is_empty():
				gq.live_sim.kick_input = {power = 0.85, aim = 0.0, acc = 0.9}
			if gq.pending_penalty.is_empty() and gq.penalty_notice.is_empty() and s[1] > 0:
				s[1] -= delta * 1000.0
				_i -= 1
		"settle":
			var g0: Game = main.screens["game"].game
			if g0.live_sim != null and g0.live_sim.wait_meter and g0.live_sim.kick_input.is_empty():
				g0.live_sim.kick_input = {power = 0.85, aim = 0.0, acc = 0.9}
			var busy: bool = g0.live_sim != null or g0.animating() or g0.lineup or g0.presnap != null or g0.trigger_kickoff \
					or g0.play_filter != "ALL" or g0.clock.quarter_transition
			if busy and s[1] > 0:
				s[1] -= delta * 1000.0
				if not g0.animating() and not g0.lineup and g0.live_sim == null:
					if g0.presnap != null:
						g0.presnap.snap()
					else:
						g0.sim_coach.update(delta * 1000.0)
				_i -= 1
		"situation":
			var g1: Game = main.screens["game"].game
			var st: Dictionary = s[1]
			g1.player_ball = st.pb
			g1.cpu_ball = not st.pb
			g1.down = st.down
			g1.distance = st.dist
			g1.yardline = st.yl
			g1.selector(0).clear()
			g1.selector(1).clear()
			g1.cpu_coach = CpuCoach.new(g1)
			g1.sim_coach = CpuCoach.new(g1, Controls.P1)
		"p1_coach_until_live":
			var g2: Game = main.screens["game"].game
			if g2.live_sim == null and s[1] > 0:
				s[1] -= delta * 1000.0
				if not g2.animating() and not g2.lineup and g2.presnap == null:
					g2.sim_coach.update(delta * 1000.0)
				_i -= 1
		"two_go":
			Session.vs_cpu = false
			main.go("teams")
		"two_until_presnap", "two_settle":
			var gt: Game = main.screens["game"].game
			if gt.clock.quarter_transition:
				gt.clock.skip_transition()
			if not gt.pending_penalty.is_empty():
				gt.decide_penalty(true)
			if gt.live_sim != null and gt.live_sim.wait_meter and gt.live_sim.kick_input.is_empty():
				gt.live_sim.kick_input = {power = 0.8, aim = 0.0, acc = 0.9}
			var done: bool = (gt.presnap != null and not gt.lineup) if s[0] == "two_until_presnap" \
					else (gt.live_sim == null and not gt.animating())
			if not done and s[1] > 0:
				s[1] -= delta * 1000.0
				if gt.live_sim == null and not gt.animating() and not gt.lineup and gt.presnap == null:
					if _p2_coach == null:
						_p2_coach = CpuCoach.new(gt, Controls.P2)
					gt.sim_coach.update(delta * 1000.0)
					_p2_coach.update(delta * 1000.0)
				_i -= 1
		"two_snap":
			var gs: Game = main.screens["game"].game
			if gs.presnap != null:
				gs.presnap.snap()
		"live_at":
			var gl2: Game = main.screens["game"].game
			if gl2.live_sim != null and gl2.live_sim.t < s[1]:
				_i -= 1
		"force_fg":
			var gf: Game = main.screens["game"].game
			if (gf.live_sim == null or not gf.live_sim.wait_meter) and s[1] > 0:
				s[1] -= delta * 1000.0
				if gf.live_sim == null and gf.player_ball and not gf.animating() and not gf.lineup and gf.presnap == null \
						and not gf.trigger_kickoff and gf.play_filter == "ALL" and not gf.selector(0).is_locked():
					gf.yardline = 72
					gf.selector(0).ai_lock(gf.sim_coach._special("FIELD GOAL", Option.FIELD_GOAL))
				elif gf.live_sim == null and not gf.player_ball and not gf.animating() and not gf.lineup and gf.presnap == null:
					gf.sim_coach.update(delta * 1000.0)
				elif gf.presnap != null and gf.player_ball:
					gf.presnap.snap()
				_i -= 1
		"user_kickoff":
			var gk: Game = main.screens["game"].game
			gk.player_ball = true
			gk.cpu_ball = false
			gk.selector(0).clear()
			gk.selector(1).clear()
			gk.set_trigger_kickoff(true)
		"meter_good":
			# Waits for the kick meter, then locks a power in the landing zone and a true needle.
			var scr = main.screens["game"]
			var mg: Dictionary = s[1]
			var m: Dictionary = scr.meter
			var press := false
			if mg.ms > 0 and not m.is_empty():
				if mg.stage == 0:
					mg.ms = 0.0
				elif mg.stage == 1 and m.stage == 1 and absf(scr._meter_power() - 0.55) < 0.03:
					press = true
				elif mg.stage == 2 and m.stage == 2 and absf(scr._meter_needle()) < 0.12:
					press = true
			if press:
				var evg := InputEventKey.new()
				evg.physical_keycode = KEY_SPACE
				evg.keycode = KEY_SPACE
				evg.pressed = true
				scr._input(evg)
			elif mg.ms > 0:
				mg.ms -= delta * 1000.0
				_i -= 1
		"meter_space":
			var gms: Game = main.screens["game"].game
			if gms.live_sim != null and gms.live_sim.wait_meter and gms.live_sim.kick_input.is_empty() \
					and not main.screens["game"].meter.is_empty():
				var evm := InputEventKey.new()
				evm.physical_keycode = KEY_SPACE
				evm.keycode = KEY_SPACE
				evm.pressed = true
				main.screens["game"]._input(evm)
		"press_space":
			var ev := InputEventKey.new()
			ev.physical_keycode = KEY_SPACE
			ev.keycode = KEY_SPACE
			ev.pressed = true
			main.screens["game"]._input(ev)
		"call_until_presnap":
			var gp: Game = main.screens["game"].game
			if gp.presnap == null and gp.live_sim == null and s[1] > 0:
				s[1] -= delta * 1000.0
				if not gp.animating() and not gp.lineup:
					gp.sim_coach.update(delta * 1000.0)
				_i -= 1
		"call_and_snap":
			var gc: Game = main.screens["game"].game
			if gc.live_sim == null and s[1] > 0:
				s[1] -= delta * 1000.0
				if gc.presnap != null and gc.player_ball:
					gc.presnap.snap()
				elif not gc.animating() and not gc.lineup and gc.presnap == null:
					gc.sim_coach.update(delta * 1000.0)
				_i -= 1
		"live_wait":
			var gl3: Game = main.screens["game"].game
			if gl3.live_sim != null or gl3.animating():
				_i -= 1
		"intro_at":
			var it = main.screens["intro"]
			if main.current == it and it._t < s[1]:
				_i -= 1
		"net":
			Session.network = s[1]
			Session.tv_day = {"NBC": "SUN", "ESPN": "MON", "PRIME": "THU"}.get(s[1], "SUN")
		"late":
			var gl: Game = main.screens["game"].game
			gl.clock.running = false
			gl.player_score = 17
			gl.cpu_score = 20
			if s[1] == 1:
				gl.clock.quarter = 4
				gl.clock.game_seconds = 95 * GameClock.UNITS_PER_SECOND
				gl.clock.play_clock = 4 * GameClock.UNITS_PER_SECOND
			elif s[1] == 2:
				gl.clock.game_over = true
		"hub":
			var fs = main.screens["franchise"]
			var items: Array = fs._hub_items()
			for k in items.size():
				if items[k][1] == s[1]:
					fs.sel = k
			main.dispatch({p = -1, a = "CONTINUE", src = "key"})
		"franchise":
			var f := Franchise.current
			match s[1]:
				"card_setup":
					f = Franchise.create(14)
					Franchise.in_use = true
					f.supersim("next_season")
					f.supersim("next_season")
					f.supersim("week", 9)
					main.go("franchise")
				"pick_hurt", "pick_vet":
					var rs = main.screens["roster"]
					var best := -1
					var bs := -1.0
					for k in rs._rows.size():
						var pl: Player = rs._rows[k]
						var dd := PlayerCard.dict_for(pl, rs.team.name)
						var sc: float = float(pl.inj_weeks > 0) * 1000.0 + pl.ovr if s[1] == "pick_hurt" else float(dd.get("ih", []).size()) * 10.0 + dd.get("car", []).size() * 5.0 + pl.ovr * 0.1
						if sc > bs:
							bs = sc
							best = k
					rs._sel = best
					rs._scroll_to_sel()
				"to_sb":
					while not (f.phase == "PLAYOFFS" and int(f.playoffs.round) == 4):
						f.sim_week(false)
				"years":
					for i in 6:
						f.supersim("next_season")
				"end_game":
					var gm3: Game = main.screens["game"].game
					gm3.clock.game_over = true
					print("franchise game: ", Session.away_team.abbr, " at ", Session.home_team.abbr, " ", gm3.away_score(), "-", gm3.home_score())
				"season":
					while f.phase == "REGULAR":
						f.sim_week(false)
				"offseason":
					while f.phase == "PLAYOFFS":
						f.sim_week(false)
				"draft":
					f.advance_from_resign()
					f.advance_from_free_agency()
		"quit":
			for fname in (DirAccess.get_files_at("user://depth") if DirAccess.dir_exists_absolute("user://depth") else PackedStringArray()):
				if not _depth_before.has(fname):
					DirAccess.remove_absolute("user://depth/" + fname)     # test runs leave depth charts alone
			if not _had_depth:
				Roster.clear_saved_depth("Smoke")
			Session.roster_depth_mode = false
			get_tree().quit()


func _capture(n: String) -> void:
	_busy = true
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(n + ".png"))
	print("shot ", n, " ", img.get_size())
	_busy = false
