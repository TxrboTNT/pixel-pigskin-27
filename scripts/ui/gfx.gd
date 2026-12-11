class_name Gfx
extends RefCounted
## Immediate-mode drawing helper over a CanvasItem's _draw(), with a transform stack
## (like Slick's Graphics). Text is positioned by its TOP edge, as in the original.

var ci: CanvasItem
var xf := Transform2D.IDENTITY
var _stack: Array[Transform2D] = []
var _sb := StyleBoxFlat.new()


func _init(canvas_item: CanvasItem) -> void:
	ci = canvas_item
	_sb.anti_aliasing = true
	_sb.corner_detail = 6


func begin() -> void:
	xf = Transform2D.IDENTITY
	_stack.clear()
	ci.draw_set_transform_matrix(xf)


# ---------------------------------------------------------------- transforms

func push() -> void:
	_stack.push_back(xf)


func pop() -> void:
	xf = _stack.pop_back()
	ci.draw_set_transform_matrix(xf)


func translate(x: float, y: float) -> void:
	xf = xf * Transform2D(0.0, Vector2(x, y))
	ci.draw_set_transform_matrix(xf)


func scale(sx: float, sy: float) -> void:
	xf = xf * Transform2D(0.0, Vector2(sx, sy), 0.0, Vector2.ZERO)
	ci.draw_set_transform_matrix(xf)


## Rotate by `degrees` around (cx, cy).
func rotate_about(cx: float, cy: float, degrees: float) -> void:
	xf = xf * Transform2D(0.0, Vector2(cx, cy)) * Transform2D(deg_to_rad(degrees), Vector2.ZERO) * Transform2D(0.0, Vector2(-cx, -cy))
	ci.draw_set_transform_matrix(xf)


# ---------------------------------------------------------------- shapes

func rect(x: float, y: float, w: float, h: float, c: Color) -> void:
	if w <= 0 or h <= 0:
		return
	ci.draw_rect(Rect2(x, y, w, h), c)


func rrect(x: float, y: float, w: float, h: float, radius: float, c: Color) -> void:
	if w <= 0 or h <= 0:
		return
	_sb.bg_color = c
	_sb.set_corner_radius_all(int(radius))
	ci.draw_style_box(_sb, Rect2(x, y, w, h))


## Rounded rectangle with its own radius per corner (top-left, top-right, bottom-right, bottom-left).
func rrect4(x: float, y: float, w: float, h: float, tl: float, tr: float, br: float, bl: float, c: Color) -> void:
	if w <= 0 or h <= 0:
		return
	_sb.bg_color = c
	_sb.corner_radius_top_left = int(tl)
	_sb.corner_radius_top_right = int(tr)
	_sb.corner_radius_bottom_right = int(br)
	_sb.corner_radius_bottom_left = int(bl)
	ci.draw_style_box(_sb, Rect2(x, y, w, h))


func _oval_points(x: float, y: float, w: float, h: float, segs: int = 48) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var cx := x + w / 2.0
	var cy := y + h / 2.0
	for i in segs:
		var a := TAU * i / segs
		pts.append(Vector2(cx + cos(a) * w / 2.0, cy + sin(a) * h / 2.0))
	return pts


func oval(x: float, y: float, w: float, h: float, c: Color) -> void:
	if w <= 0.5 or h <= 0.5:
		return
	ci.draw_colored_polygon(_oval_points(x, y, w, h), c)


func oval_outline(x: float, y: float, w: float, h: float, c: Color, width: float = 1.0) -> void:
	var pts := _oval_points(x, y, w, h)
	pts.append(pts[0])
	ci.draw_polyline(pts, c, width, true)


func circle(cx: float, cy: float, r: float, c: Color) -> void:
	ci.draw_circle(Vector2(cx, cy), r, c, true, -1.0, true)


## Filled polygon from a flat [x1, y1, x2, y2, ...] array.
func poly(flat: Array, c: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(0, flat.size(), 2):
		pts.append(Vector2(flat[i], flat[i + 1]))
	poly_v(pts, c)


func poly_v(pts: PackedVector2Array, c: Color) -> void:
	if pts.size() < 3 or absf(_area(pts)) < 0.05:
		return
	if pts.size() > 3 and Geometry2D.triangulate_polygon(pts).is_empty():
		# Self-crossing (a shape pushed off screen): fill it as a fan of triangles instead.
		for i in range(1, pts.size() - 1):
			var tri := PackedVector2Array([pts[0], pts[i], pts[i + 1]])
			if absf(_area(tri)) >= 0.05:
				ci.draw_colored_polygon(tri, c)
		return
	ci.draw_colored_polygon(pts, c)


func poly_outline(flat: Array, c: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in range(0, flat.size(), 2):
		pts.append(Vector2(flat[i], flat[i + 1]))
	pts.append(pts[0])
	ci.draw_polyline(pts, c, width, true)


static func _area(pts: PackedVector2Array) -> float:
	var a := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return a / 2.0


## A thick straight segment.
func line(x1: float, y1: float, x2: float, y2: float, c: Color, width: float) -> void:
	if is_equal_approx(x1, x2) and is_equal_approx(y1, y2):
		return
	ci.draw_line(Vector2(x1, y1), Vector2(x2, y2), c, width, true)


# ---------------------------------------------------------------- images

func image(tex: Texture2D, x: float, y: float, w: float, h: float, modulate: Color = Color.WHITE) -> void:
	if tex == null:
		return
	ci.draw_texture_rect(tex, Rect2(x, y, w, h), false, modulate)


# ---------------------------------------------------------------- text

## Draws text with its top-left corner at (x, y).
func text(f: UiFont, s: String, x: float, y: float, c: Color) -> void:
	ci.draw_string(f.font, Vector2(x, y + f.ascent()), s, HORIZONTAL_ALIGNMENT_LEFT, -1, f.size, c)


func text_centered(f: UiFont, s: String, cx: float, y: float, c: Color) -> void:
	text(f, s, cx - f.width(s) / 2.0, y, c)


func text_right(f: UiFont, s: String, rx: float, y: float, c: Color) -> void:
	text(f, s, rx - f.width(s), y, c)


## Draws text one letter at a time with extra spacing.
func text_spaced(f: UiFont, s: String, x: float, y: float, spacing: float, c: Color) -> void:
	var cx := x
	for i in s.length():
		var ch := s.substr(i, 1)
		text(f, ch, cx, y, c)
		cx += f.width(ch) + spacing


static func spaced_width(f: UiFont, s: String, spacing: float) -> float:
	var w := 0.0
	for i in s.length():
		w += f.width(s.substr(i, 1))
	return w + spacing * maxi(0, s.length() - 1)


## Word-wraps text to a pixel width, also honoring explicit newlines.
static func wrap(f: UiFont, s: String, max_w: float) -> PackedStringArray:
	var out := PackedStringArray()
	for para in s.split("\n"):
		var words := para.strip_edges().split(" ", false)
		if words.is_empty():
			continue
		var line_s := ""
		for word in words:
			var cand := word if line_s.is_empty() else line_s + " " + word
			if f.width(cand) > max_w and not line_s.is_empty():
				out.append(line_s)
				line_s = word
			else:
				line_s = cand
		if not line_s.is_empty():
			out.append(line_s)
	return out


# ---------------------------------------------------------------- colors

static func luminance(c: Color) -> float:
	return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b


## `preferred` if it stands out on `bg`, otherwise black or white, whichever reads better.
static func readable_on(bg: Color, preferred: Color) -> Color:
	if absf(luminance(preferred) - luminance(bg)) >= 0.35:
		return preferred
	return Color.BLACK if luminance(bg) > 0.55 else Color.WHITE


## Lightens very dark team colors so they're visible as text/accents on dark panels.
static func lift_dark(c: Color) -> Color:
	if luminance(c) >= 0.25:
		return c
	return Color(minf(1, c.r + 0.45), minf(1, c.g + 0.45), minf(1, c.b + 0.45))


static func with_alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)
