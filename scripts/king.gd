extends Node2D
## King of the Sky. Exists only in that mode (game.king).
## One floating island glows. Whoever stands there ALONE is the king and gets a point every second;
## with two or more soldiers on it nobody gets points. After a while another island glows.
## The HOST decides everything; clients get to_state() inside the snapshots.

const Kit := preload("res://scripts/ui_kit.gd")

const HALF := 200.0                # the zone: this far to the left and right of its middle,
const HIGH := 235.0                # this high above the ground
const LOW := 50.0                  # and a little below it
const STAYS := 45.0                # seconds until another island glows
const FEET := Vector2(0, 31)       # from the middle of a soldier to the ground

var game
var at := Vector2.ZERO             # the ground in the middle of the zone
var king_id := 0                   # who is there alone (0 = nobody)
var crowd := 0                     # how many are there
var move_t := STAYS
var points := {}                   # player id -> seconds as king
var _spots := []
var _t := 0.0
var _seen_at := Vector2.ZERO
var _was_king := false
var _call_t := 0.0
var _tick_n := 0


func _ready() -> void:
	z_index = 1
	if Network.is_host:
		_find_islands()
		reset()


func reset() -> void:
	points.clear()
	king_id = 0
	crowd = 0
	_next_island()


## Open places high up, not too close to the ends of the map.
func _find_islands() -> void:
	var world: Rect2 = game.map.WORLD
	for part in [0.5, 0.7, 1.0]:
		_spots = game.map.spawns_all.filter(func(p):
			return p.y < world.size.y * part and p.x > 900.0 and p.x < world.size.x - 900.0 and _open(p + FEET))
		if _spots.size() >= 4:
			break
	if _spots.is_empty():
		_spots = game.map.spawns_all.duplicate()
	_spots = _spots.map(_middle)


## From a place on an island to the middle of that island (at most a zone away).
func _middle(p: Vector2) -> Vector2:
	var ends := []
	for way in [-1.0, 1.0]:
		var q := p
		while absf(q.x - p.x) < 260.0:
			var step := Vector2.INF
			for dy in [0.0, -6.0, 6.0, -12.0, 12.0, 18.0]:      # up or down a slope
				var n := q + Vector2(way * 10.0, dy)
				if game.map._body_fits(n) and not game.map._body_fits(n + Vector2(0, 14)):
					step = n
					break
			if step == Vector2.INF:
				break
			q = step
		ends.append(q)
	var x: float = (ends[0].x + ends[1].x) / 2.0
	var best_p := p
	for y in range(int(minf(ends[0].y, ends[1].y)) - 120, int(maxf(ends[0].y, ends[1].y)) + 60, 4):
		if game.map._body_fits(Vector2(x, y)) and not game.map._body_fits(Vector2(x, y + 8)) and _open(Vector2(x, y) + FEET):
			best_p = Vector2(x, y)
	return best_p


## Is there enough air in the zone to fight?
func _open(ground: Vector2) -> bool:
	var air := 0
	for x in 9:
		for y in 6:
			air += int(not game.map.solid_at(ground + Vector2((x - 4) * 45.0, -20.0 - y * 38.0)))
	return air >= 43


func _next_island() -> void:
	move_t = STAYS
	var far := _spots.filter(func(p): return (p + FEET).distance_to(at) > 1100.0)
	at = (far if not far.is_empty() else _spots).pick_random() + FEET


func inside(p) -> bool:
	var d: Vector2 = p.global_position + FEET - at
	return p.alive and absf(d.x) < HALF and d.y > -HIGH and d.y < LOW


# ---------------------------------------------------------------- rules (host)

func tick(delta: float) -> void:
	move_t -= delta
	if move_t <= 0.0:
		_next_island()
	var there: Array = game.players.values().filter(inside)
	crowd = there.size()
	king_id = there[0].peer_id if crowd == 1 else 0
	if king_id != 0:
		points[king_id] = float(points.get(king_id, 0.0)) + delta
		if points[king_id] >= GameRules.score_limit():
			game._end_match()


func score(id: int) -> int:
	return int(points.get(id, 0.0))


## The soldier with the most points; kills decide when it is equal.
func best():
	var top = null
	for id in game.players:
		if top == null or [score(id), game.players[id].kills] > [score(top.peer_id), top.kills]:
			top = game.players[id]
	return top


## New soldiers do not appear right next to the island.
func good_spawns(choices: Array) -> Array:
	var out := choices.filter(func(s): return s.distance_to(at) > 900.0 and s.distance_to(at) < 3200.0)
	return out if out.size() > 3 else choices


# ---------------------------------------------------------------- bots

## Every bot wants to stand on the island, each at its own place.
func bot_goal(me) -> Vector2:
	var side := sin(_t * 0.45 + me.peer_id * 2.1) * (HALF - 70.0)
	var place := at - FEET + Vector2(side, 0)
	return place if inside(me) and game.map._body_fits(place) else at - FEET


# ---------------------------------------------------------------- network

func to_state() -> Array:
	var whole := {}
	for id in points:
		whole[id] = score(id)
	return [at, king_id, crowd, move_t, whole]


func from_state(s: Array) -> void:
	at = s[0]
	king_id = s[1]
	crowd = s[2]
	move_t = s[3]
	points = s[4]


# ---------------------------------------------------------------- what you see and hear

func color() -> Color:
	if crowd > 1:
		return Kit.FIRE
	if king_id == 0:
		return Kit.CYAN
	return Kit.AMBER if king_id == multiplayer.get_unique_id() else Kit.RED


func _process(delta: float) -> void:
	_t += delta
	_call_t -= delta
	queue_redraw()
	if game.winner_text != "" or at == Vector2.ZERO:
		return
	if at != _seen_at:
		_seen_at = at
		game.hud.announce("A NEW ISLAND GLOWS!", "Follow the crown and stand there alone")
		game.fx.play("whoosh", game.camera.get_screen_center_position(), 0.6, 0.0)
		_call_t = 3.0
	var mine: bool = king_id == multiplayer.get_unique_id()
	if mine and not _was_king and _call_t <= 0.0:
		_call_t = 8.0
		game.hud.announce("YOU ARE THE KING!", "Stay here alone to get points")
		game.fx.play("streak", game.camera.get_screen_center_position(), 1.0, -2.0)
	_was_king = mine
	var n := score(multiplayer.get_unique_id())
	if n > _tick_n and mine and n % 5 == 0:
		game.fx.play("pickup", game.camera.get_screen_center_position(), 1.5, -9.0)
	_tick_n = n


func label() -> String:
	var top = best()
	return "YOU %d   BEST %d / %d" % [score(multiplayer.get_unique_id()), score(top.peer_id) if top else 0, GameRules.score_limit()]


static func draw_crown(c: CanvasItem, p: Vector2, k: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for v in [Vector2(-12, 8), Vector2(-14, -7), Vector2(-6, 0), Vector2(0, -12), Vector2(6, 0), Vector2(14, -7), Vector2(12, 8)]:
		pts.append(p + v * k)
	c.draw_colored_polygon(pts, col)
	Kit.outline(c, pts, Kit.NAVY, 2.0)


func _draw() -> void:
	if at == Vector2.ZERO:
		return
	var col := color()
	if game.on_screen(at, 420.0):
		var glow := 0.15 + 0.04 * sin(_t * (9.0 if crowd > 1 else 2.5))
		var clear := Color(col, 0.0)
		draw_polygon(PackedVector2Array([at + Vector2(-HALF, LOW), at + Vector2(HALF, LOW), at + Vector2(HALF, -HIGH), at + Vector2(-HALF, -HIGH)]),
				PackedColorArray([Color(col, glow * 1.7), Color(col, glow * 1.7), Color(col, glow * 0.5), Color(col, glow * 0.5)]))
		for x in [-1.0, 1.0]:                  # the sides fade out upwards, the corners are marked
			var side := at + Vector2(HALF * x, 0)
			draw_polyline_colors(PackedVector2Array([side + Vector2(0, LOW), side + Vector2(0, -HIGH - 60.0)]), PackedColorArray([Color(col, 0.9), clear]), 4.0)
			draw_polyline(PackedVector2Array([side + Vector2(-34 * x, LOW), side + Vector2(0, LOW), side + Vector2(0, LOW - 34)]), col, 6.0)
		draw_arc(at + Vector2(0, -HIGH - 34.0), 26.0, -PI / 2, -PI / 2 + TAU * clampf(move_t / STAYS, 0.0, 1.0), 32, col, 4.0, true)
		draw_crown(self, at + Vector2(0, -HIGH - 34.0), 1.0, col)
	var king = game.players.get(king_id)
	if king and king.alive:
		draw_crown(self, king.shown_pos() + Vector2(0, -100.0 if king_id == multiplayer.get_unique_id() else -146.0) + Vector2(0, sin(_t * 3.0) * 2.0), 1.1, Kit.AMBER)


## Called by the match screen: the way to the island, and what to do now.
func draw_signs(c: Control, vs: Vector2, me, font: Font) -> void:
	if me == null or at == Vector2.ZERO:
		return
	var here := inside(me)
	var col := color()
	var text := "FLY TO THE GLOWING ISLAND"
	if here:
		text = "YOU ARE THE KING: STAY HERE" if crowd == 1 else "GET THE OTHERS OUT"
	elif crowd > 1:
		text = "%d SOLDIERS FIGHT FOR THE ISLAND" % crowd
	elif king_id != 0 and game.players.has(king_id):
		text = "%s IS THE KING" % String(game.players[king_id].display_name).to_upper()
	if move_t < 6.0:
		text = "THE ISLAND CHANGES IN %d" % ceili(maxf(move_t, 0.0))
	if me.alive:
		c.draw_string_outline(font, Vector2(0, 78), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, 6, Color(Kit.NAVY, 0.85))
		c.draw_string(font, Vector2(0, 78), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, col.lightened(0.15))
	var to: Vector2 = c.get_viewport().get_canvas_transform() * (at + Vector2(0, -100))
	if Rect2(Vector2.ZERO, vs).grow(-30.0).has_point(to):
		return
	var dir := (to - vs / 2).normalized()
	var room := Rect2(Vector2(70, 225), vs - Vector2(140, 485))
	var p := to.clamp(room.position, room.end)
	var hex := Kit.hexagon(p, 25.0)
	c.draw_colored_polygon(hex, Color(Kit.NAVY, 0.8))
	Kit.outline(c, hex, col, 3.0)
	draw_crown(c, p + Vector2(0, 1), 0.9, col)
	c.draw_colored_polygon(PackedVector2Array([p + dir * 42, p + dir * 30 + dir.orthogonal() * 9, p + dir * 30 - dir.orthogonal() * 9]), col)
	var info := "ISLAND %dm" % int(at.distance_to(me.global_position) / 40.0)
	c.draw_string_outline(font, p + Vector2(-60, 43), info, HORIZONTAL_ALIGNMENT_CENTER, 120, 14, 5, Color(Kit.NAVY, 0.85))
	c.draw_string(font, p + Vector2(-60, 43), info, HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color.WHITE)


func draw_on_map(c: Control, k: Vector2) -> void:
	if at != Vector2.ZERO:
		draw_crown(c, (at * k + Vector2(0, -7)).clamp(Vector2(10, 9), c.size - Vector2(10, 8)), 0.65, color())
