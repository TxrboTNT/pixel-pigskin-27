class_name Main
extends Node
## Root of the app: switches screens with a fade, routes keyboard/controller input to the
## active screen, plays music, and keeps the layout matched to the window.

const FADE_MS := 220.0

var screens := {}
var current: Screen
var _pending := ""
var _fade := 0.0          # 0 = clear, 1 = black
var _fade_dir := 0        # -1 fading in, +1 fading out
var _overlay: Node2D
var music: AudioStreamPlayer
var sfx: AudioStreamPlayer
var _music_name := ""
var _sfx_fade: Tween


func _ready() -> void:
	Fonts.load_all()
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()
	music = AudioStreamPlayer.new()
	add_child(music)
	sfx = AudioStreamPlayer.new()
	add_child(sfx)
	screens = {
		"title": MainMenu.new(),
		"franchise": FranchiseScreen.new(),
		"teams": TeamSelectScreen.new(),
		"coin": CoinTossScreen.new(),
		"game": GameScreen.new(),
		"roster": RosterScreen.new(),
	}
	for s in screens.values():
		s.main = self
		s.visible = false
		s.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(s)
	_overlay = FadeOverlay.new()
	_overlay.main = self
	_overlay.z_index = 100
	add_child(_overlay)
	_show("title")
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots = a.trim_prefix("--shots=")
	if shots != "" or OS.get_cmdline_user_args().has("--mute"):
		AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)   # silent while testing
	if shots != "":
		var runner: Node = load("res://tests/shot_runner.gd").new()
		runner.set("main", self)
		runner.set("out_dir", shots)
		add_child(runner)


func _on_resize() -> void:
	Layout.update(get_viewport().get_visible_rect().size.y)


## Fades to another screen ("title", "franchise", "teams", "coin", "game", "roster").
func go(screen_name: String) -> void:
	if _fade_dir == 1:
		return
	_pending = screen_name
	_fade_dir = 1


func _show(screen_name: String) -> void:
	if current != null:
		current.leave()
		current.visible = false
		current.process_mode = Node.PROCESS_MODE_DISABLED
	current = screens[screen_name]
	current.visible = true
	current.process_mode = Node.PROCESS_MODE_INHERIT
	current.enter()


func _process(delta: float) -> void:
	if _fade_dir != 0:
		_fade += _fade_dir * delta * 1000.0 / FADE_MS
		if _fade_dir == 1 and _fade >= 1.0:
			_fade = 1.0
			_show(_pending)
			_fade_dir = -1
		elif _fade_dir == -1 and _fade <= 0.0:
			_fade = 0.0
			_fade_dir = 0
	_overlay.queue_redraw()


func fade_amount() -> float:
	return _fade


func _input(event: InputEvent) -> void:
	for cmd in Controls.translate(event):
		dispatch(cmd)


## Sends a command to the active screen (also used by the screenshot test runner).
func dispatch(cmd: Dictionary) -> void:
	match cmd.a:
		"DEBUG":
			Session.debug = not Session.debug
			return
		"FULLSCREEN":
			var w := get_window()
			w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			return
	if _fade_dir == 0 and current != null:
		current.on_command(cmd)


# ---------------------------------------------------------------- audio

func play_music(file: String) -> void:
	if _music_name == file and music.playing:
		return
	_music_name = file
	var st := Assets.sound(file)
	if st is AudioStreamWAV:
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_begin = 0
		st.loop_end = st.data.size() / 2
	music.stream = st
	if st != null:
		music.play()


func stop_music() -> void:
	_music_name = ""
	music.stop()


func play_sound(sound_name: String) -> void:
	match sound_name:
		"third_down":
			if _sfx_fade != null:
				_sfx_fade.kill()
			sfx.volume_db = -6.0
			sfx.stream = Assets.sound("thirdDown.wav")
			sfx.play(randf_range(0.0, 0.6))
		"stop_third_down":
			if sfx.playing:
				# Fade out over a beat instead of cutting dead.
				if _sfx_fade != null:
					_sfx_fade.kill()
				_sfx_fade = create_tween()
				_sfx_fade.tween_property(sfx, "volume_db", -40.0, 0.6)
				_sfx_fade.tween_callback(sfx.stop)


## Black overlay for the screen-change fade.
class FadeOverlay:
	extends Node2D
	var main

	func _draw() -> void:
		var a: float = main.fade_amount()
		if a > 0.0:
			draw_rect(Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size), Color(0, 0, 0, a))
