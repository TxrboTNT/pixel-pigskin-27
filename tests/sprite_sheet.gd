extends SceneTree
## Dev tool: writes every player view/run frame to a PNG contact sheet.
##   godot --headless --path . --script res://tests/sprite_sheet.gd -- <out.png>

func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "user://sheet.png"
	var t := Teams.get_team(14)
	var rows := []
	if OS.get_cmdline_user_args().has("--catch"):
		var cposes := ["catch_high", "catch_chest", "catch_low", "onehand", "down"]
		for v in ["front", "front34", "side", "back34", "back"]:
			var crow := []
			for pz in cposes:
				var tmc := Teams.get_team(14)
				crow.append(PixelSprites.frame(tmc, "COLOR", 2, v, PixelSprites.stand_legs(v), PixelSprites.arm_prefix(v) + "_" + pz,
						2 if pz == "catch_low" else 0, false, false).get_image())
			rows.append(crow)
		_save(rows, out, cposes.size())
		return
	if OS.get_cmdline_user_args().has("--line"):
		# The line poses: the rusher from the front and 3/4, the blocker from behind and 3/4.
		var poses := ["punch", "swim", "rip", "club", "chop", "cross", "bull", "longarm"]
		for v in ["front", "front34", "back", "back34"]:
			var row := []
			var pre := PixelSprites.arm_prefix(v)
			var legs := "fb_crouch" if v == "back" else PixelSprites.stand_legs(v)
			for pz in poses:
				var tm := Teams.get_team(14 if v.begins_with("front") else 19)
				row.append(PixelSprites.frame(tm, "COLOR" if v.begins_with("front") else "WHITE", 1, v, legs, pre + "_" + pz, 2 if pz == "bull" else 1, false, false).get_image())
			rows.append(row)
		_save(rows, out, poses.size())
		return
	for v in PixelSprites.VIEWS:
		for flip in [false, true]:
			if flip and not PixelSprites.mirrored(v):
				continue
			var row := []
			for cyc in 6:
				var r := PixelSprites.run_frame(v, cyc)
				row.append(PixelSprites.frame(t, "COLOR", cyc % 3, v, r[0], r[1], r[2], cyc == 5, flip).get_image())
			rows.append(row)
	_save(rows, out, 6)


func _save(rows: Array, out: String, cols: int) -> void:
	var cw := PixelSprites.W * PixelSprites.UP + 8
	var ch := PixelSprites.H * PixelSprites.UP + 8
	var sheet := Image.create(cw * cols, ch * rows.size(), false, Image.FORMAT_RGBA8)
	sheet.fill(Color8(60, 120, 60))
	for y in rows.size():
		for x in rows[y].size():
			var im: Image = rows[y][x]
			sheet.blend_rect(im, Rect2i(Vector2i.ZERO, im.get_size()), Vector2i(x * cw + 4, y * ch + 4))
	sheet.save_png(out)
	print("sheet ", out)
	quit()
