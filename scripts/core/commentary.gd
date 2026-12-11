class_name Commentary
extends RefCounted
## The broadcast booth: a play-by-play voice and an analyst, spoken with the Mac's text-to-speech
## (DisplayServer.tts_*) and shown as closed captions.
##
## It watches the game (GameScreen calls update() every frame) and talks about what happens:
## the open, each snap ("Allen drops back..."), the result ("...caught by Kincaid, first down"),
## the analyst's follow-up (stat lines, why a play worked), situations (third and long, the red
## zone, the two-minute warning), scores, quarter breaks and the final.
##
## Voices: the best installed English voices (Enhanced / Premium ones if you have downloaded them
## in System Settings > Accessibility > Spoken Content), a different one for each announcer.
## Each TV slot has its own (made-up) booth.
##
## Session.commentary: 0 voice + captions, 1 voice only, 2 captions only, 3 off ("C" cycles).

const MODES := ["VOICE + CAPTIONS", "VOICE ONLY", "CAPTIONS ONLY", "OFF"]
const PBP := 0
const ANALYST := 1
## Each network's lead booth for the 2026 season: [play-by-play, analyst].
const BOOTHS := {
	"CBS": ["Gary Pell", "Marcus Dunn"], "FOX": ["Dale Whitford", "Reggie Sloan"],
	"NBC": ["Tom Kessler", "Chris Albano"], "ESPN": ["Jack Morrow", "Devin Price"],
	"PRIME": ["Al Brennan", "Kirk Holloway"], "NETFLIX": ["Nate Rowe", "Luke Carver"],
}
const PBP_VOICES := ["Evan", "Nathan", "Tom", "Aaron", "Alex", "Reed", "Fred", "Daniel", "Samantha"]
const ANALYST_VOICES := ["Nathan", "Tom", "Evan", "Rocko", "Eddy", "Ralph", "Albert", "Daniel", "Rishi", "Samantha"]
const QUEUE_MAX := 3

var g: Game
var voices := ["", ""]
var _queue: Array = []          # [speaker, text, priority, expires_at]
var _speaking := false
var _caption := ["", ""]        # [speaker name, text]
var _caption_ms := 0.0
var _now := 0.0
var _last_snap := -1
var _was_animating := false
var _quarter := 1
var _two_min := 0
var _over := false
var _opened := false
var _said_red := false
var _situation_snap := -1
var _recent := {}               # line -> time last used (avoid repeating ourselves)
var _rng := RandomNumberGenerator.new()
var _est_end := 0.0             # when the current line should be done (captions-only timing)
## Tests: keep talking during supersim, and record every line ([speaker, text]).
var ignore_sim := false
var said: Array = []


func _init(game: Game) -> void:
	g = game
	_rng.randomize()
	_pick_voices()


static func enabled_voice() -> bool:
	return Session.commentary in [0, 1] and _tts_ok()


static func enabled_captions() -> bool:
	return Session.commentary in [0, 2]


static func _tts_ok() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	return not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master"))


func _pick_voices() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var all := DisplayServer.tts_get_voices()
	var en := all.filter(func(v): return str(v.language).begins_with("en"))
	voices[PBP] = _best(en, PBP_VOICES, "")
	voices[ANALYST] = _best(en, ANALYST_VOICES, voices[PBP])


## The best voice from a preference list (Premium > Enhanced > the rest, US English first).
static func _best(list: Array, names: Array, not_id: String) -> String:
	var best := ""
	var bs := -1.0
	for v in list:
		var id := str(v.id)
		if id == not_id:
			continue
		var nm := str(v.name)
		var rank := -1
		for i in names.size():
			if nm.begins_with(names[i]):
				rank = i
				break
		if rank < 0:
			continue
		var sc := 100.0 - rank * 5.0
		var low := id.to_lower() + nm.to_lower()
		if "premium" in low:
			sc += 60
		elif "enhanced" in low:
			sc += 40
		if str(v.language) == "en-US":
			sc += 8
		if sc > bs:
			bs = sc
			best = id
	return best


func booth() -> Array:
	return BOOTHS.get(Session.network, BOOTHS.CBS)


func stop() -> void:
	_queue.clear()
	if _speaking and _tts_ok():
		DisplayServer.tts_stop()
	_speaking = false


# ================================================================ speaking

## Queues a line. priority 2 = the call of the play (cuts off chatter), 1 = normal, 0 = filler.
func say(who: int, text: String, priority: int = 1, life_ms: float = 6000.0) -> void:
	if Session.commentary == 3 or text == "":
		return
	said.append([who, text])
	if priority >= 2:
		_queue = _queue.filter(func(q): return q[2] >= 2)
		if _speaking and _current_priority < 2:
			_cut()
	if _queue.size() >= QUEUE_MAX:
		if priority == 0:
			return
		_queue = _queue.filter(func(q): return q[2] > 0)
	_queue.append([who, text, priority, _now + life_ms])


var _current_priority := 0


func _cut() -> void:
	if _tts_ok():
		DisplayServer.tts_stop()
	_speaking = false


func _busy() -> bool:
	if enabled_voice():
		return DisplayServer.tts_is_speaking()
	return _now < _est_end


func _pump() -> void:
	if _busy():
		return
	_speaking = false
	while not _queue.is_empty():
		var q: Array = _queue.pop_front()
		if q[3] < _now:
			continue
		_speak(q[0], q[1], q[2])
		return


func _speak(who: int, text: String, priority: int) -> void:
	_current_priority = priority
	_caption = [booth()[who], text]
	_caption_ms = 900.0 + text.length() * 62.0
	_est_end = _now + 300.0 + text.length() * 58.0
	_speaking = true
	if enabled_voice():
		var excited := text.contains("!")
		var rate := (1.12 if who == PBP else 1.02) * (1.08 if excited else 1.0)
		var pitch := (1.0 if who == PBP else 0.92) * (1.06 if excited and who == PBP else 1.0)
		DisplayServer.tts_speak(_spoken(text), voices[who], 80, pitch, rate, 0, false)


## Text tuned for the speech engine (no symbols it would spell out).
static func _spoken(t: String) -> String:
	return t.replace("&", "and").replace(" - ", ", ").replace("...", ", ")


# ================================================================ watching the game

func update(delta_ms: float) -> void:
	_now += delta_ms
	_caption_ms = maxf(0.0, _caption_ms - delta_ms)
	if g.supersim != "" and not ignore_sim:
		if _speaking or not _queue.is_empty():
			stop()
		_last_snap = g.snap_count
		_was_animating = false
		_quarter = g.clock.quarter
		return
	if not _opened and g.snap_count == 0:
		_opened = true
		_open()
	# Action mode: the snap is being played live; call it now, the result comes after.
	if g.live_sim != null:
		if _live_snap != g.snap_count:
			_live_snap = g.snap_count
			_call_live(g.live_sim)
		_pump()
		return
	# A snap: the call as the ball is put in play.
	if g.snap_count != _last_snap:
		_last_snap = g.snap_count
		if not g.last_play.is_empty() and _live_snap != g.snap_count:
			_call_snap(g.last_play)
			if not g.animating():
				_call_result(g.last_play)        # nothing to watch (no play view)
	# The play is over (the animation reached the result).
	var anim := g.animating()
	if _was_animating and not anim and not g.last_play.is_empty():
		_call_result(g.last_play)
	_was_animating = anim
	# Quarters, the two-minute warning, the final.
	var c := g.clock
	if c.game_over and not _over:
		_over = true
		_final()
	elif c.quarter != _quarter and not c.game_over:
		_quarter_break(_quarter)
		_quarter = c.quarter
	if c.two_minute != _two_min:
		_two_min = c.two_minute
		say(PBP, _pick(["We're at the two-minute warning.", "And that brings us to the two-minute warning.",
				"Two minutes to go in the %s." % ("half" if c.quarter == 2 else "game")]), 1)
		if c.quarter >= 4:
			say(ANALYST, _late_take(), 0)
	# Before the snap: the situation (third and long, red zone ...).
	if not anim and g.presnap != null and _situation_snap != g.snap_count and not c.game_over:
		_situation_snap = g.snap_count
		_situation()
	_pump()


# ================================================================ lines

func _pick(lines: Array) -> String:
	var options := lines.filter(func(l): return _now - float(_recent.get(l, -1e9)) > 90000.0)
	if options.is_empty():
		options = lines
	var l: String = options[_rng.randi_range(0, options.size() - 1)]
	_recent[l] = _now
	return l


func _chance(p: float) -> bool:
	return _rng.randf() < p


static func _last(pl) -> String:
	if pl == null or not pl is Player:
		return ""
	var parts := (pl as Player).name.split(" ")
	var l := parts[parts.size() - 1]
	if l in ["Jr.", "Jr", "Sr.", "II", "III", "IV"] and parts.size() > 1:
		l = parts[parts.size() - 2]
	return l


static func _full(pl) -> String:
	return (pl as Player).name if pl is Player else ""


## "GEHA FIELD AT ARROWHEAD STADIUM" -> "GEHA Field at Arrowhead Stadium".
static func _proper(s: String) -> String:
	const KEEP := {"GEHA": "GEHA", "NRG": "NRG", "AT&T": "AT&T", "U.S.": "U.S.", "SOFI": "SoFi", "AT": "at",
			"M&T": "M&T", "EVERBANK": "EverBank", "LEVI'S": "Levi's", "OF": "of"}
	var out := []
	for w in s.split(" ", false):
		out.append(KEEP.get(w, w.substr(0, 1) + w.substr(1).to_lower()))
	return " ".join(out)


static func _city(t: Team) -> String:
	var c := Teams.city(t).capitalize()
	return c if c != "" else t.name


static func _ordinal(n: int) -> String:
	return ["first", "second", "third", "fourth"][clampi(n, 1, 4) - 1]


## "the Kansas City 35", "midfield", "the 8 yard line" (yl from the offense's own goal).
func _where(yl: int, off: Team, def: Team) -> String:
	if yl == 50:
		return "midfield"
	if yl < 50:
		return "the %s %d" % [_city(off), yl]
	if yl >= 90:
		return "the %d yard line" % (100 - yl)
	return "the %s %d" % [_city(def), 100 - yl]


func _score_line() -> String:
	var at := Session.away_team
	var ht := Session.home_team
	var a := g.away_score()
	var h := g.home_score()
	if a == h:
		return "We're tied at %d." % a if a > 0 else "Still scoreless."
	var lead := at if a > h else ht
	var trail := ht if a > h else at
	return "%s %d, %s %d." % [_city(lead), maxi(a, h), _city(trail), mini(a, h)]


func _team_of_off(lp: Dictionary) -> Team:
	return lp.get("off_team")


func _open() -> void:
	var at := Session.away_team
	var ht := Session.home_team
	var st: Array = Teams.STADIUM.get(ht.abbr, ["the stadium", ""])
	var b := booth()
	var place := _proper(str(st[0]))
	var open := ""
	match Session.network:
		"NBC":
			open = "Good evening everybody, and welcome to the Sunday Night Showdown. We're at %s, the %s and the %s. I'm %s, with %s." % [place, at.name, ht.name, b[0], b[1]]
		"ESPN":
			open = "Good evening, and welcome to the Monday Night Matchup from %s. The %s visit the %s tonight. %s here, alongside %s." % [place, at.name, ht.name, b[0], b[1]]
		"PRIME":
			open = "Hi everybody, %s here with %s, and welcome to Thursday Night Kickoff. It's the %s and the %s at %s." % [b[0], b[1], at.name, ht.name, place]
		_:
			open = "Hello everybody, and welcome to %s, where the %s take on the %s. I'm %s, alongside %s." % [place, at.name, ht.name, b[0], b[1]]
	say(PBP, open, 1, 20000)
	var aq: Player = (g.player_roster if at == g.player_team else g.cpu_roster).qb(1)
	var hq: Player = (g.player_roster if ht == g.player_team else g.cpu_roster).qb(1)
	if aq != null and hq != null:
		say(ANALYST, _pick([
			"It's a great quarterback matchup today. %s against %s. Whoever protects the football wins this one." % [_full(aq), _full(hq)],
			"For me it starts up front. If the %s can keep %s clean, they can move the ball on anybody." % [at.name, _last(aq)],
			"The key for the %s is getting %s into a rhythm early. Get him some easy completions and let him go." % [ht.name, _last(hq)],
		]), 1, 25000)


var _live_snap := -1


## A live snap: the call as the ball is put in play (the result isn't known yet).
func _call_live(sim: PlaySim) -> void:
	match sim.kind:
		"KICKOFF":
			say(PBP, _pick(["Here's the kickoff...", "And we're underway... the kick is in the air..."]), 2, 4000)
			return
		"PUNT":
			say(PBP, _pick(["Snap to the punter...", "They'll punt it away..."]), 2, 4000)
			return
		"FG", "XP":
			say(PBP, _pick(["The snap, the hold...", "Here's the kick..."]), 2, 4000)
			return
	var qb := _last(sim.qb.player) if sim.qb != null else "The quarterback"
	if sim.is_run and sim.runner != null and sim.runner != sim.qb:
		say(PBP, _pick(["Handoff, %s..." % _last(sim.runner.player), "Give to %s..." % _last(sim.runner.player)]), 2, 3000)
	else:
		say(PBP, _pick(["%s takes the snap..." % qb, "%s drops back..." % qb, "Snap to %s..." % qb]), 2, 3000)


func _call_snap(lp: Dictionary) -> void:
	var kind: String = lp.get("kind", "")
	var qb := _last(lp.get("passer"))
	match kind:
		"catch", "inc", "drop", "int":
			if lp.get("two_pt", false):
				say(PBP, "Two-point try... %s drops back..." % qb, 2, 3000)
			else:
				say(PBP, _pick(["%s drops back..." % qb, "%s, in the shotgun... takes the snap..." % qb,
						"Snap to %s, he looks..." % qb, "%s sets up to throw..." % qb, "%s back to pass..." % qb]), 2, 3000)
		"sack":
			say(PBP, _pick(["%s drops back... pressure!" % qb, "%s back to throw... here they come!" % qb]), 2, 3000)
		"run":
			var c := _last(lp.get("carrier"))
			if c == "":
				say(PBP, "The snap...", 2, 3000)
			elif c == qb:
				say(PBP, _pick(["%s takes the snap..." % qb, "Shotgun snap, %s..." % qb]), 2, 3000)
			else:
				say(PBP, _pick(["Handoff, %s..." % c, "Give to %s..." % c, "%s takes the handoff..." % c, "%s gets the carry..." % c]), 2, 3000)
		"kickoff", "onside":
			var k: Player = (g.offense_roster_of(lp.off_team == g.player_team)).k
			say(PBP, ("%s puts it in the air..." % _last(k)) if kind == "kickoff" else "Here's the onside kick!", 2, 3000)
		"punt":
			say(PBP, "Snap to the punter...", 2, 3000)
		"fg":
			say(PBP, "%d yards for the field goal... the snap, the hold, the kick..." % (100 - int(lp.start) + 17), 2, 3500)


func _call_result(lp: Dictionary) -> void:
	var kind: String = lp.get("kind", "")
	var off: Team = lp.get("off_team")
	var def: Team = lp.get("def_team")
	var gain: int = lp.get("gain", 0)
	var qb := _last(lp.get("passer"))
	var c := _last(lp.get("carrier"))
	if qb == "":
		qb = "The quarterback"
	if c == "":
		c = "The ball carrier"
	var text: String = lp.get("text", "")
	var td: bool = lp.get("td", false)
	var first: bool = lp.get("first_down", false)
	var spot := _where(g.yardline if not lp.get("changed", false) else 100 - g.yardline, off, def)
	var line := ""
	var analyst := ""
	match kind:
		"run":
			if td:
				line = _pick(["%s... he's in! TOUCHDOWN %s!" % [c, _city(off).to_upper()], "%s up the middle... he scores! Touchdown!" % c,
						"%s... finds the end zone! Touchdown %s!" % [c, off.name]])
				if gain >= 20:
					line = "%s breaks free... nobody's gonna catch him... TOUCHDOWN! %d yards!" % [c, gain]
			elif lp.get("turnover", false):
				line = "FUMBLE! The ball is out... and the defense recovers!" if lp.head == "FUMBLE!" else _pick(["They don't get it! Turnover on downs.", "Stopped short! The %s take over on downs." % def.name])
				analyst = _pick(["Huge play for the %s defense." % def.name, "You just can't put the ball on the ground in a game like this."])
			elif gain <= -1:
				line = _pick(["%s is dropped for a loss of %d." % [c, -gain], "Nowhere to go for %s, he loses %d." % [c, -gain], "Stuffed in the backfield!"])
				analyst = _pick(["The defensive line won that one. Got great penetration.", "They read that one all the way.", ""])
			elif gain <= 2:
				line = _pick(["%s up the middle, picks up %s." % [c, "a couple" if gain == 2 else ("a yard" if gain == 1 else "nothing")],
						"%s is stopped at %s." % [c, spot], "Not much there for %s." % c])
			elif gain <= 9:
				line = _pick(["%s finds a crease, gain of %d." % [c, gain], "%s for %d, down to %s." % [c, gain, spot], "%s runs for %d." % [c, gain]])
			elif gain <= 19:
				line = _pick(["%s breaks into the secondary! Gain of %d!" % [c, gain], "%s bounces it outside, and he picks up %d!" % [c, gain]])
				analyst = _pick(["Great blocking on the edge to spring that one.", "%s is running hard today." % c, ""])
			else:
				line = "%s has room! He's still going... finally brought down at %s! A %d yard run!" % [c, spot, gain]
				analyst = _pick(["That's a home run swing in the run game. Look at that hole.", "Somebody missed an assignment there and %s made them pay." % c])
			if first and not td and gain < 20 and gain > 0:
				line += _pick([" And that's a first down.", " First down %s." % off.name, " Moves the chains."])
		"catch":
			var air := "fires" if gain >= 12 else "throws"
			if td:
				line = _pick(["%s %s to the end zone... CAUGHT! %s! TOUCHDOWN!" % [qb, air, c.to_upper()],
						"%s looking... finds %s in the end zone! Touchdown %s!" % [qb, c, off.name]])
				if gain >= 30:
					line = "%s lets it fly... deep for %s... he's got it! He's gonna score! TOUCHDOWN %s!" % [qb, c, _city(off).to_upper()]
			elif lp.get("turnover", false):
				line = "Caught... but it's FUMBLED! And the defense has it!" if lp.head == "FUMBLE!" else "The pass is complete... but short of the sticks! Turnover on downs."
			elif gain >= 25:
				line = "%s lets it fly... deep for %s... CAUGHT! What a play! %d yards!" % [qb, c, gain]
				analyst = _pick(["Perfect throw. He dropped it right in the bucket.", "That's just a great route by %s. Nobody was near him." % c])
			elif gain >= 10:
				line = _pick(["%s %s... caught by %s at %s." % [qb, air, c, spot], "%s finds %s over the middle for %d." % [qb, c, gain]])
			elif gain <= 0:
				line = "%s dumps it off to %s... and he's dropped right there." % [qb, c]
			else:
				line = _pick(["%s, quick throw to %s, gain of %d." % [qb, c, gain], "%s checks it down to %s for %d." % [qb, c, gain], "Complete to %s for %d." % [c, gain]])
			if first and not td:
				line += _pick([" First down.", " That'll move the chains.", " And he's got the first down."])
		"inc":
			if text.contains("throws it away"):
				line = _pick(["%s has nothing, throws it away." % qb, "%s throws it out of bounds." % qb])
			elif text.contains("broken up"):
				var who := text.get_slice("broken up by ", 1).get_slice("!", 0).get_slice(" (", 0).strip_edges()
				line = _pick(["Knocked away by %s!" % who, "Incomplete! Great defense by %s!" % who])
			else:
				var tg := _last(lp.get("target"))
				if tg == "":
					line = _pick(["%s's pass falls incomplete." % qb, "Incomplete."])
				else:
					line = _pick(["%s looking for %s... incomplete." % [qb, tg], "The pass for %s... falls incomplete." % tg, "Incomplete, intended for %s." % tg])
		"drop":
			var dt := _last(lp.get("target"))
			line = _pick(["Right in his hands... and he drops it!", ("%s can't hang on!" % dt) if dt != "" else "And it's dropped!"])
			analyst = _pick(["He'll want that one back. That's a catch you have to make.", "Great throw. That has to be caught."])
		"sack":
			var s := _last(lp.get("sacker"))
			line = _pick(["%s is SACKED by %s! Loss of %d." % [qb, s, -gain], "%s gets home! %s goes down!" % [s, qb], "Sacked! %s brings him down." % s])
			analyst = _sack_take(lp.get("sacker"))
		"int":
			var picker := _last(lp.get("carrier"))
			line = "%s throws... INTERCEPTED! %s with the pick!" % [qb, picker]
			if td:
				line = "%s throws... PICKED OFF by %s! He's got blockers... he's gonna score! PICK SIX!" % [qb, picker]
			analyst = _pick(["He stared that receiver down the whole way. You can't do that against this defense.",
					"%s read it all the way. Jumped the route." % picker, "Bad decision. He tried to force it in there."])
		"fg":
			var dist := 100 - int(lp.start) + 17
			line = ("It's GOOD! From %d yards." % dist) if lp.good else _pick(["It's NO GOOD! Wide right!", "No good! Hooks it wide left!"])
		"xp":
			line = "The extra point is good." if lp.good else "The extra point... is NO GOOD!"
			if lp.good and _chance(0.5):
				line = ""
		"punt":
			var r: int = lp.get("ret", 0)
			line = ("A good punt, and it's returned %d yards." % r) if r > 0 else "A good punt, and it's downed there."
			if td:
				line = "He takes it... he's got a seam... he's GONE! Punt return touchdown!"
		"kickoff":
			var r2: int = lp.get("ret", 0)
			if td:
				line = "He brings it out... he's got room... he's GONE! Kickoff return for a touchdown!"
			elif lp.get("carrier") == null:
				line = _pick(["Into the end zone. Touchback.", "Through the end zone for a touchback."])
			else:
				line = "%s brings it out... returned %d yards to %s." % [c, r2, _where(g.yardline, g.offense_team(), g.defense_team())]
		"onside":
			line = "And the %s recover the onside kick!" % (off.name if not lp.get("changed", false) else def.name)
		"kneel":
			line = _pick(["%s takes a knee." % qb, "And they'll kneel it."])
		"spike":
			line = "Spiked to stop the clock."
	if line != "":
		say(PBP, line, 2, 7000)
	# Scoring: who and the new score.
	var pts: int = lp.get("pts_off", 0)
	if td and kind != "int":
		say(ANALYST, _td_take(lp), 1)
	elif kind == "fg" and lp.good:
		say(PBP, _score_line(), 1)
	elif analyst != "" and _chance(0.75):
		say(ANALYST, analyst, 1)
	elif kind in ["catch", "run"] and not td and _chance(0.22):
		var st := _stat_line(lp)
		if st != "":
			say(ANALYST, st, 0)
	if kind == "xp" or (td and pts >= 6 and _chance(0.4)):
		if kind == "xp":
			say(PBP, _score_line(), 1)


func _stat_line(lp: Dictionary) -> String:
	var kind: String = lp.kind
	var c: Player = lp.get("carrier")
	var q: Player = lp.get("passer")
	if kind == "catch" and c != null and c.catches >= 3:
		return "%s now has %d catches for %d yards. He's been their go-to guy today." % [_last(c), c.catches, c.rec_yds]
	if kind == "catch" and q != null and q.attempts >= 8:
		return "%s is %d of %d for %d yards so far." % [_last(q), q.completions, q.attempts, q.pass_yds]
	if kind == "run" and c != null and c.rush_att >= 5:
		return "That's %d yards on %d carries for %s." % [c.rush_yds, c.rush_att, _last(c)]
	return ""


func _td_take(lp: Dictionary) -> String:
	var c: Player = lp.get("carrier")
	var q: Player = lp.get("passer")
	var off: Team = lp.off_team
	if lp.kind == "catch" and q != null and q.pass_tds >= 2:
		return "That's touchdown pass number %d for %s today. He's in total command." % [q.pass_tds, _last(q)]
	if lp.kind == "run" and c != null and c.rush_tds >= 2:
		return "%s with his %s touchdown of the day. They just keep feeding him." % [_last(c), _ordinal(c.rush_tds)]
	return _pick(["What a drive by the %s. They made it look easy." % off.name,
			"You can't say enough about the offensive line on that drive.",
			"That's a big-time play in a big-time moment.",
			"The %s needed that one. Great execution." % off.name])


func _sack_take(sacker) -> String:
	if sacker is Player:
		var p := sacker as Player
		if p.sacks >= 2.0:
			return "That's %s sacks for %s today. They cannot block him." % [str(int(p.sacks)), _last(p)]
		return _pick(["%s just beat his man off the edge. Way too quick." % _last(p), "The coverage held up and %s got home." % _last(p)])
	return "Great pressure by the defense."


func _situation() -> void:
	if g.trigger_kickoff or g.pat or g.play_filter != "ALL":
		return
	var off := g.offense_team()
	var d := g.down
	var dist := g.distance
	var yl := g.yardline
	if yl >= 80 and not _said_red:
		_said_red = true
		say(PBP, _pick(["The %s are in the red zone." % off.name, "Inside the 20 now for the %s." % off.name]), 0)
		return
	if yl < 80:
		_said_red = false
	if d == 1 and yl + dist >= 100 and _chance(0.6):
		say(PBP, "First and goal from the %d." % (100 - yl), 0)
	elif d == 3 and dist >= 7 and _chance(0.6):
		say(PBP, _pick(["Third and %d. They need a big one here." % dist, "Third and long for the %s." % off.name, "Third and %d, %s." % [dist, _where(yl, off, g.defense_team())]]), 0)
		if _chance(0.4):
			say(ANALYST, _pick(["This is where you see the blitz. They're gonna bring pressure.", "You've got to get the ball past the sticks here."]), 0)
	elif d == 3 and dist <= 2 and _chance(0.5):
		say(PBP, _pick(["Third and short.", "Third and %d. A big play coming up." % dist]), 0)
	elif d == 4 and dist <= 3 and yl >= 40 and _chance(0.8):
		say(PBP, _pick(["Fourth and %d, and the %s are staying out there!" % [dist, off.name], "They're going for it on fourth down!"]), 0)
	elif d == 1 and dist == 10 and _chance(0.12):
		say(PBP, "First and ten %s, at %s." % [off.name, _where(yl, off, g.defense_team())], 0)


func _late_take() -> String:
	var diff := absi(g.home_score() - g.away_score())
	if diff <= 8:
		return _pick(["This is a one-score game. Every snap matters now.", "Here's where you find out who these teams really are."])
	return "This one is just about wrapped up."


func _quarter_break(q: int) -> void:
	match q:
		1:
			say(PBP, "That'll do it for the first quarter. " + _score_line(), 1, 15000)
		2:
			say(PBP, "And that's halftime here. " + _score_line(), 1, 15000)
			say(ANALYST, _pick(["Both teams have a lot to talk about in the locker room.", "A good half of football. Let's see what the adjustments look like."]), 0, 15000)
		3:
			say(PBP, "We'll head to the fourth quarter. " + _score_line(), 1, 15000)
		4:
			say(PBP, "We're heading to overtime!", 1, 15000)


func _final() -> void:
	var a := g.away_score()
	var h := g.home_score()
	if a == h:
		say(PBP, "And that's how it ends. A tie, %d to %d." % [a, h], 1, 20000)
		return
	var w := Session.away_team if a > h else Session.home_team
	say(PBP, "And that's the ballgame! The %s win it, %d to %d." % [w.name, maxi(a, h), mini(a, h)], 1, 20000)
	say(ANALYST, _pick(["What a football game.", "A complete team win for the %s." % w.name]), 0, 20000)


# ================================================================ captions

## Closed captions at the top of the field: "SPEAKER: text" (two lines at most).
func draw_captions(gfx: Gfx, cx: float, y: float, max_w: float) -> void:
	if not enabled_captions() or _caption_ms <= 0 or _caption[1] == "":
		return
	var f := Fonts.pbp
	var lines := Gfx.wrap(f, str(_caption[0]).to_upper() + ":  " + str(_caption[1]), max_w - 40)
	lines = lines.slice(0, 2)
	var w := 0.0
	for l in lines:
		w = maxf(w, f.width(l))
	var lh := f.height() + 4
	var a := clampf(_caption_ms / 300.0, 0.0, 1.0)
	gfx.rect(cx - w / 2.0 - 12, y, w + 24, lh * lines.size() + 10, Color(0, 0, 0, 0.78 * a))
	for i in lines.size():
		gfx.text(f, lines[i], cx - w / 2.0, y + 5 + i * lh, Color(1, 1, 1, a))
