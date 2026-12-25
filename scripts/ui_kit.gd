extends RefCounted
## The look of Skyfire Squad, used by every screen: colours, cut-corner boxes, hexagons, title font.
## Change a colour here and the whole game follows.

const NAVY := Color("0a1226")
const PANEL := Color(0.043, 0.078, 0.157, 0.9)
const LINE := Color("2f5688")
const CYAN := Color("58d4ff")
const FIRE := Color("ff7a1a")
const AMBER := Color("ffb52e")
const RED := Color("ff4a4a")
const GOOD := Color("4df0a4")
const TEXT := Color("eef5ff")
const MUTED := Color("9db4d3")
const FONT := preload("res://assets2d/ui/Barlow-Bold.ttf")

static var _title: FontVariation


## Barlow leaning forward, for titles and big messages.
static func title_font() -> FontVariation:
	if _title == null:
		_title = FontVariation.new()
		_title.base_font = FONT
		_title.variation_transform = Transform2D(Vector2(1, 0.2), Vector2(0, 1), Vector2.ZERO)
	return _title


## A box with two corners cut off (top left and bottom right), or all four.
static func box(col: Color, border := Color(0, 0, 0, 0), bw := 2, cut := 14, all := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.corner_detail = 1
	sb.corner_radius_top_left = cut
	sb.corner_radius_bottom_right = cut
	if all:
		sb.corner_radius_top_right = cut
		sb.corner_radius_bottom_left = cut
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	if border.a > 0.0:
		sb.border_color = border
		sb.set_border_width_all(bw)
	return sb


static func hexagon(c: Vector2, r: float, turn := 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 6:
		out.append(c + Vector2.from_angle(turn + i * TAU / 6.0) * r)
	return out


static func outline(on: CanvasItem, pts: PackedVector2Array, col: Color, w: float) -> void:
	var line := pts.duplicate()
	line.append(pts[0])
	line.append(pts[1])
	on.draw_polyline(line, col, w, true)


## A bar made of slanted blocks that empty one after the other.
static func blocks(on: CanvasItem, at: Vector2, size: Vector2, count: int, part: float, col: Color) -> void:
	var step := size.x / count
	var lean := size.y * 0.45
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var order := PackedInt32Array()
	for i in count:
		var x := at.x + i * step
		var fill := clampf(part * count - i, 0.0, 1.0)
		for full in ([false, true] if fill > 0.05 else [false]):      # dark block, then the bright part on it
			var w: float = (step - 4.0) * (fill if full else 1.0)
			var n := pts.size()
			pts.append_array([Vector2(x + lean, at.y), Vector2(x + lean + w, at.y), Vector2(x + w, at.y + size.y), Vector2(x, at.y + size.y)])
			order.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
			for q in 4:
				cols.append(col if full else Color(0.02, 0.05, 0.11, 0.8))
	# one drawing command instead of forty: phones like that
	RenderingServer.canvas_item_add_triangle_array(on.get_canvas_item(), order, pts, cols)
