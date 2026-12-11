class_name Fonts
extends RefCounted
## The game's fonts (macOS system fonts, with fallbacks in order).

static var heading: UiFont         # yard-line numbers on the field
static var scorebug: UiFont
static var scorebug_num: UiFont
static var runpass: UiFont         # small labels, stats
static var stat_header: UiFont
static var safety: UiFont
static var playname: UiFont
static var message: UiFont         # big centered alerts
static var pbp: UiFont             # play-by-play text
static var title: UiFont           # menu screen headings
static var menu: UiFont            # menu screen body text
static var small: UiFont           # card descriptions
static var endzone: UiFont         # team names painted in the endzones
static var banner: UiFont          # big overlay banners (halftime, final)
static var coin: UiFont            # lettering around the coin rim
static var bar: UiFont             # menu bars (bold condensed italic)
static var bar_small: UiFont
static var wordmark: UiFont        # the game's name on the menus
static var list: UiFont            # table rows
static var list_bold: UiFont
# Broadcast scorebugs (scorebug.gd).
static var bug_heavy_xl: UiFont
static var bug_heavy_l: UiFont
static var bug_heavy: UiFont        # big scores (heavy grotesque)
static var bug_heavy_xs: UiFont
static var bug_sans_xs: UiFont
static var bug_heavy_m: UiFont
static var bug_heavy_s: UiFont
static var bug_cond: UiFont         # condensed bold
static var bug_cond_m: UiFont
static var bug_cond_s: UiFont
static var bug_sans: UiFont         # clean bold sans
static var bug_sans_m: UiFont
static var bug_sans_s: UiFont
static var _loaded := false


static func _sys(names: PackedStringArray, weight: int) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = names
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	f.hinting = TextServer.HINTING_LIGHT
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return f


static func load_all() -> void:
	if _loaded:
		return
	_loaded = true
	var cond := _sys(["Franklin Gothic Medium", "Avenir Next Condensed", "DIN Condensed", "Arial Narrow"], 700)
	var field := _sys(["Century", "Century Schoolbook", "Rockwell", "Georgia"], 700)
	var sans_bold := _sys(["Helvetica Neue", "Arial"], 700)
	var sans := _sys(["Helvetica Neue", "Arial"], 400)
	var bold := _sys(["Arial", "Helvetica Neue"], 700)
	var coin_f := _sys(["Copperplate", "Rockwell", "Georgia"], 700)
	heading = UiFont.new(field, 38)
	scorebug = UiFont.new(cond, 24)
	scorebug_num = UiFont.new(cond, 36)
	runpass = UiFont.new(sans_bold, 13)
	stat_header = UiFont.new(sans_bold, 12)
	safety = UiFont.new(sans_bold, 11)
	playname = UiFont.new(sans_bold, 17)
	message = UiFont.new(bold, 44)
	pbp = UiFont.new(sans, 16)
	title = UiFont.new(cond, 44)
	menu = UiFont.new(sans_bold, 22)
	small = UiFont.new(sans, 11)
	endzone = UiFont.new(cond, 44)
	banner = UiFont.new(cond, 64)
	coin = UiFont.new(coin_f, 15)
	var cond_italic := _sys(["Franklin Gothic Medium", "Avenir Next Condensed", "DIN Condensed", "Arial Narrow"], 800)
	cond_italic.font_italic = true
	bar = UiFont.new(cond_italic, 34)
	bar_small = UiFont.new(cond_italic, 24)
	wordmark = UiFont.new(cond_italic, 64)
	list = UiFont.new(sans, 17)
	list_bold = UiFont.new(sans_bold, 17)
	var heavy := _sys(["Arial Black", "Helvetica Neue", "Arial"], 900)
	var bcond := _sys(["DIN Condensed", "Avenir Next Condensed", "Franklin Gothic Medium", "Arial Narrow"], 700)
	var bsans := _sys(["Avenir Next", "Helvetica Neue", "Arial"], 700)
	bug_heavy_xl = UiFont.new(heavy, 46)
	bug_heavy_l = UiFont.new(heavy, 36)
	bug_heavy = UiFont.new(heavy, 30)
	bug_heavy_xs = UiFont.new(heavy, 10)
	bug_sans_xs = UiFont.new(bsans, 10)
	bug_heavy_m = UiFont.new(heavy, 20)
	bug_heavy_s = UiFont.new(heavy, 13)
	bug_cond = UiFont.new(bcond, 32)
	bug_cond_m = UiFont.new(bcond, 23)
	bug_cond_s = UiFont.new(bcond, 16)
	bug_sans = UiFont.new(bsans, 28)
	bug_sans_m = UiFont.new(bsans, 18)
	bug_sans_s = UiFont.new(bsans, 12)
