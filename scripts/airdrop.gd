extends Node2D
## The airdrop (game.airdrop), only in the modes of GameRules.AIRDROP_MODES and when it is switched on.
## A ship flies along the top of the screen, far away: it is only a picture, nobody can touch it. A box falls out,
## opens its parachute and sinks slowly. The first soldier who touches it, in the air or on the ground, gets a
## strong gun, a shield or double damage.
## The HOST decides everything; clients get to_state() inside the snapshots. Where the box is follows from the
## time alone (box_at), so only the time has to be sent.

const Kit := preload("res://scripts/ui_kit.gd")
const Weapons := preload("res://scripts/weapons.gd")
const SHIP := preload("res://assets2d/drop/ship.svg")
const CHUTE := preload("res://assets2d/drop/chute.svg")
const BOX := preload("res://assets2d/drop/box.svg")
const LID := preload("res://assets2d/drop/lid.svg")
const PUFF := preload("res://assets2d/fx/smoke/white/whitePuff00.png")
const GLOW := preload("res://assets2d/fx/circle_05.png")

const FIRST := 30.0                # seconds until the first ship comes
const EVERY := 60.0                # from one ship to the next
const STAYS := 50.0                # a box that nobody takes is gone after this time, before the next ship comes
const SHIP_SPEED := 750.0
const FALL := 1700.0               # before the parachute opens
const SINK := 125.0                # with the parachute
const BRAKE := 0.12
const OPEN_AT := 820.0             # the parachute opens this high above the ground
const REACH := 64.0
const SHOW := 1.8                  # how long the opened box is shown

const GUN := 0
const SHIELD := 1
const DOUBLE := 2
const GUNS := [Weapons.ROCKET, Weapons.SNIPER, Weapons.LMG]
const DOUBLE_TIME := 10.0
const SHIELD_TIME := 20.0
const SHIELD_POINTS := 100

var game
var n := 0                         # number of this drop, 0 = none yet
var on := false                    # a ship or a box is there
var t := 0.0                       # seconds since the ship came
var x := 0.0                       # where the box falls
var from_y := 0.0                  # where it starts to fall
var land := 0.0                    # its middle when it lies on the ground
var kind := GUN
var gun := 0
var taker := 0                     # who got it
var taken_at := 0.0
var doubles := {}                  # player id -> seconds left
var shields := {}                  # player id -> [damage it still stops, seconds left]

var _next := FIRST
var _spots := []                   # [x, from, ground]
var _bag := []
var _ship: Node2D
var _shine: Node2D                 # everything that glows
var _ship_shine: Node2D
var _seen_n := 0
var _seen_taker := 0
var _said := false
var _dropped := false
var _sign := ["", ""]
var _sign_t := 0.0
var _hits := {}                    # player id -> [last shield, flash]
var _clock := 0.0
var _busy := false


func _ready() -> void:
	z_index = 4                         # bushes do not hide the box
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_shine = Node2D.new()
	_shine.show_behind_parent = true
	_shine.material = add
	_shine.draw.connect(_draw_shine)
	add_child(_shine)
	_ship = Node2D.new()                # in front of the trees, behind the rocks and the soldiers
	_ship.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_ship.draw.connect(_draw_ship)
	game.map.add_child(_ship)
	game.map.move_child(_ship, game.map.get_node("Scenery").get_index() + 1)
	_ship_shine = Node2D.new()
	_ship_shine.show_behind_parent = true
	_ship_shine.material = add
	_ship_shine.draw.connect(_draw_ship_shine)
	_ship.add_child(_ship_shine)
	if Network.is_host:
		_find_spots()


func reset() -> void:
	on = false
	taker = 0
	doubles.clear()
	shields.clear()
	_next = FIRST


## Places where a box can fall straight down from the sky. A map without open sky (Deep Caverns) uses its high halls:
## there the box comes out of the ceiling.
func _find_spots() -> void:
	var halls := []
	var wide: float = game.map.WORLD.size.x
	for i in range(700, int(wide) - 699, 70):
		var top: float = game.map.CEILING
		var sky := true
		for y in range(0, int(game.map.WORLD.size.y) + 1, 14):
			var p := Vector2(i, y)
			if not (game.map.solid_at(p) or game.map.solid_at(p + Vector2(-46, 0)) or game.map.solid_at(p + Vector2(46, 0))):
				continue
			if y > 200 and y - top > 480.0 and _good_ground(p):
				(_spots if sky else halls).append([float(i), top if sky else top + 24.0, _ground(p) - 26.0])
			top = y
			sky = false
	if _spots.is_empty():
		_spots = halls


func _ground(p: Vector2) -> float:
	var y := p.y - 14.0
	while y < p.y + 40.0 and not game.map.solid_at(Vector2(p.x, y)):
		y += 2.0
	return y


## Flat enough, a soldier can get there, and no red barrel next to it.
func _good_ground(p: Vector2) -> bool:
	var y := _ground(p)
	for dx in [-34.0, 34.0]:
		if not game.map.solid_at(Vector2(p.x + dx, y + 16.0)) or game.map.solid_at(Vector2(p.x + dx, y - 18.0)):
			return false
	if game.map.nav.is_point_solid(Vector2i(int(p.x / game.map.NAV), int((y - 60.0) / game.map.NAV))):
		return false
	return game.map.barrels.all(func(b): return b.distance_to(Vector2(p.x, y)) > 120.0)


# ---------------------------------------------------------------- where everything is

func _way() -> float:
	return 1.0 if x < game.map.WORLD.size.x / 2.0 else -1.0      # the ship comes from the nearer side


func ship_x() -> float:
	return (-400.0 if _way() > 0.0 else game.map.WORLD.size.x + 400.0) + _way() * SHIP_SPEED * t


func _drop_time() -> float:
	return ((x if _way() > 0.0 else game.map.WORLD.size.x - x) + 400.0) / SHIP_SPEED


func _chute_y() -> float:
	return maxf(from_y, land - OPEN_AT)


func _chute_time() -> float:
	return _drop_time() + (_chute_y() - from_y) / FALL


func box_at(when: float) -> Vector2:
	var s := when - _chute_time()
	if s < 0.0:
		return Vector2(x, _chute_y() + s * FALL)
	var fast := (FALL - SINK) if _chute_y() > from_y else 0.0
	var y := minf(land, _chute_y() + SINK * s + fast * BRAKE * (1.0 - exp(-s / BRAKE)))
	return Vector2(x + sin(s * 1.5) * 16.0 * clampf((land - y) / 120.0, 0.0, 1.0), y)


## Is there a box that can be taken?
func waiting() -> bool:
	return on and taker == 0 and t > _chute_time() and t < STAYS


# ---------------------------------------------------------------- rules (host)

func tick(delta: float) -> void:
	for id in doubles.keys():
		doubles[id] -= delta
		if doubles[id] <= 0.0 or not _lives(id):
			doubles.erase(id)
	for id in shields.keys():
		shields[id][1] -= delta
		if shields[id][1] <= 0.0 or shields[id][0] <= 0 or not _lives(id):
			shields.erase(id)
	_next -= delta
	if _next <= 0.0:
		_next = EVERY
		if game.time_left > 20.0 and not _spots.is_empty():
			start()
	if not on:
		return
	t += delta
	if waiting():
		var at := box_at(t)
		for id in game.players:
			var p = game.players[id]
			if p.alive and at.distance_to(p.global_position + Vector2(0, -24)) < REACH:
				_open(p)
				break
	var gone: bool = ship_x() < -400.0 or ship_x() > game.map.WORLD.size.x + 400.0
	if gone and (t > STAYS or (taker != 0 and t > taken_at + SHOW)):
		on = false


func _lives(id: int) -> bool:
	return game.players.has(id) and game.players[id].alive


func start() -> void:
	var wide: float = game.map.WORLD.size.x
	var fair := _spots
	if GameRules.is_team_mode():           # about equally far for both teams
		fair = _spots.filter(func(s): return absf(s[0] - wide / 2.0) < wide * 0.2)
	var far := fair.filter(func(s): return n == 0 or absf(s[0] - x) > 1200.0)
	var s: Array = (far if not far.is_empty() else (fair if not fair.is_empty() else _spots)).pick_random()
	x = s[0]
	from_y = s[1]
	land = s[2]
	if _bag.is_empty():                    # everything comes equally often
		_bag = [GUN, SHIELD, DOUBLE]
		_bag.shuffle()
	kind = _bag.pop_back()
	n += 1
	t = 0.0
	taker = 0
	on = true


func _open(p) -> void:
	taker = p.peer_id
	taken_at = t
	if kind == GUN:
		gun = GUNS.filter(func(w): return not p.slots.has(w)).pick_random()
		p.give_weapon(gun)
	elif kind == SHIELD:
		shields[taker] = [SHIELD_POINTS, SHIELD_TIME]
	else:
		doubles[taker] = DOUBLE_TIME
	game.kill_feed.append("%s  [Airdrop]  %s" % [p.display_name, _name()])
	while game.kill_feed.size() > 5:
		game.kill_feed.pop_front()


## Called for every damage: double damage makes it bigger, a shield takes it away.
func change(p, amount: int, attacker_id: int) -> int:
	if doubles.has(attacker_id) and attacker_id != p.peer_id:
		amount *= 2
	if shields.has(p.peer_id):
		var stops := mini(amount, shields[p.peer_id][0])
		shields[p.peer_id][0] -= stops
		amount -= stops
	return amount


# ---------------------------------------------------------------- bots

## Every second computer soldier goes for the box when it is not too far away, and a little later than you can.
func bot_goal(me) -> Vector2:
	if not waiting() or t < _chute_time() + 1.5 or (absi(me.peer_id) + n) % 2 == 0:
		return Vector2.INF
	var at := box_at(t)
	return at + Vector2(0, 20) if at.distance_to(me.global_position) < 2000.0 else Vector2.INF


# ---------------------------------------------------------------- network

## Empty when nothing is going on.
func to_state() -> Array:
	if not on and doubles.is_empty() and shields.is_empty():
		return []
	return [on, n, t, x, from_y, land, kind, gun, taker, taken_at, doubles, shields]


func from_state(s: Array) -> void:
	if s.size() < 12:
		on = false
		doubles = {}
		shields = {}
		return
	if s[1] != n or absf(s[2] - t) > 0.3:
		t = s[2]
	else:
		t = lerpf(t, s[2], 0.1)             # small differences are not worth a jump
	on = s[0]
	n = s[1]
	x = s[3]
	from_y = s[4]
	land = s[5]
	kind = s[6]
	gun = s[7]
	taker = s[8]
	taken_at = s[9]
	doubles = s[10]
	shields = s[11]


# ---------------------------------------------------------------- what you see and hear

func _name() -> String:
	return String(Weapons.LIST[gun]["name"]).to_upper() if kind == GUN else ("SHIELD" if kind == SHIELD else "DOUBLE DAMAGE")


func _say(big: String, small: String) -> void:
	_sign = [big, small]
	_sign_t = 3.5


func _process(delta: float) -> void:
	_clock += delta
	_sign_t -= delta
	if game.winner_text != "":
		_sign_t = 0.0
	elif on and not Network.is_host:
		t += delta
	if on:
		_watch()
	var busy := on or not doubles.is_empty() or not shields.is_empty()
	if busy or _busy:                       # nothing is drawn while nothing happens
		queue_redraw()
		_shine.queue_redraw()
		_ship.queue_redraw()
		_ship_shine.queue_redraw()
	_busy = busy
	for id in _hits.keys():
		_hits[id][1] = maxf(0.0, _hits[id][1] - delta * 5.0)
		if not shields.has(id):
			_hits.erase(id)
	for id in shields:
		var was: Array = _hits.get(id, [shields[id][0], 0.0])
		if shields[id][0] < was[0]:
			was[1] = 1.0
			if game.players.has(id):
				game.fx.play("hit", game.players[id].global_position, 1.5, -6.0)
		was[0] = shields[id][0]
		_hits[id] = was


func _watch() -> void:
	if n != _seen_n:
		_seen_n = n
		_seen_taker = 0
		_said = t > _chute_time()             # joined in the middle of it
		_dropped = _said
	if not _said and t > _drop_time() + 0.6:      # the ship has left the middle of the screen
		_said = true
		_say("AIRDROP!", "Grab the box in the air or on the ground")
		game.fx.play("whoosh", game.camera.get_screen_center_position(), 0.6, -2.0)
	if not _dropped and t > _chute_time():
		_dropped = true
		game.fx.play("whoosh", box_at(t), 0.9, 0.0)
	if taker != _seen_taker:
		_seen_taker = taker
		game.fx.play("pickup", box_at(taken_at), 0.8, 2.0)
		if taker == multiplayer.get_unique_id():
			game.fx.play("streak", game.camera.get_screen_center_position(), 1.1, -2.0)
			_say(_name() + "!", ["A strong gun from the box", "It stops the next %d damage" % SHIELD_POINTS, "Your shots are twice as strong for %d seconds" % int(DOUBLE_TIME)][kind])


## Always at the top of the screen, whatever you see at the moment.
func _ship_place() -> Transform2D:
	var view := get_viewport().get_canvas_transform().affine_inverse()
	var k := view.get_scale().x
	return Transform2D(0.0, Vector2(_way() * k, k), 0.0, Vector2(ship_x(), (view * Vector2(0, 105)).y))


func _ship_flies() -> bool:
	return on and from_y < 0.0 and game.on_screen(Vector2(ship_x(), game.camera.get_screen_center_position().y), 300.0)


func _draw_ship() -> void:
	if not _ship_flies():
		return
	_ship.draw_set_transform_matrix(_ship_place())
	for i in 5:
		var y := -5.0 + (i % 3) * 5.0
		_ship.draw_line(Vector2(-112 - i * 5, y), Vector2(-180 - i * 18, y), Color(0.55, 0.92, 1, 0.34 - i * 0.05), 3.0, true)
	_ship.draw_texture_rect(SHIP, Rect2(-110, -45, 220, 89), false)


func _draw_ship_shine() -> void:
	if not _ship_flies():
		return
	_ship_shine.draw_set_transform_matrix(_ship_place())
	for at in [Vector2(-48, 31), Vector2(45, 31)]:
		_ship_shine.draw_texture_rect(GLOW, Rect2(at - Vector2(40, 40), Vector2(80, 80)), false, Color(0.35, 0.85, 1.0, 0.5))


func _glow(c: CanvasItem, p: Vector2, r: float, col: Color) -> void:
	c.draw_texture_rect(GLOW, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, col)


## Seen now: the box, from the moment it leaves the ship until a little after it was opened.
func _box_shown() -> bool:
	return on and t > _drop_time() and (t < STAYS if taker == 0 else t < taken_at + SHOW) and game.on_screen(box_at(t if taker == 0 else taken_at), 420.0)


func _draw_shine() -> void:
	if _box_shown():
		if taker == 0:
			_glow(_shine, box_at(t), 100.0 + 8.0 * sin(_clock * 4.0), Color(1, 0.72, 0.25, 0.4))
		else:
			var a := 1.0 - (t - taken_at) / SHOW
			_glow(_shine, box_at(taken_at) + Vector2(0, -80), 90.0, Color(1, 0.8, 0.35, 0.6 * a))
	for id in doubles:
		if _lives(id):
			_glow(_shine, game.players[id].shown_pos() + Vector2(0, -28), 92.0 + 6.0 * sin(_clock * 9.0), Color(1, 0.62, 0.15, 0.5 * _ending(doubles[id])))


## Blinks in the last two seconds.
func _ending(left: float) -> float:
	return 1.0 if left > 2.0 or fmod(left, 0.4) > 0.2 else 0.35


func _draw() -> void:
	if _box_shown():
		if taker == 0:
			_draw_box()
		else:
			_draw_opened()
	for id in shields:
		if _lives(id):
			var c: Vector2 = game.players[id].shown_pos() + Vector2(0, -28)
			var part: float = shields[id][0] / float(SHIELD_POINTS)
			var a := _ending(shields[id][1])
			var hex := Kit.hexagon(c, 70.0, PI / 6.0)
			draw_colored_polygon(hex, Color(Kit.AMBER, (0.08 + 0.3 * float(_hits.get(id, [0, 0.0])[1])) * a))
			Kit.outline(self, hex, Color(1, 0.87, 0.55, (0.35 + 0.55 * part) * a), 1.5 + 2.5 * part)
	for id in doubles:
		if _lives(id):
			_bolt(self, game.players[id].shown_pos() + Vector2(0, -100.0 if id == multiplayer.get_unique_id() else -146.0), 0.8, Color(Kit.AMBER, _ending(doubles[id])))


func _draw_box() -> void:
	var at := box_at(t)
	var s := t - _chute_time()
	if s < 0.0:                             # still falling fast
		draw_line(at, at + Vector2(0, -260), Color(1, 0.8, 0.45, 0.35), 26.0)
		draw_texture_rect(BOX, Rect2(at - Vector2(36, 29), Vector2(72, 58)), false)
		return
	var down := at.y >= land - 1.0
	var a := 1.0 if t < STAYS - 3.0 or fmod(t, 0.4) > 0.2 else 0.4
	_smoke(at + Vector2(0, -6), Vector2(50, -330) if down else Vector2(-_way() * 210.0, -230), minf(1.0, s) * a)
	if from_y > 0.0 and not down:           # the hatch in the ceiling of a cave
		draw_texture_rect(LID, Rect2(x - 54, from_y - 34, 108, 34), false)
	var turn := 0.0 if down else cos(s * 1.5) * 0.09
	if not down:
		var open := minf(1.0, s / 0.35)
		var up := Vector2(0, -1).rotated(turn)
		var side := Vector2(1, 0).rotated(turn)
		var top := at + up * (60.0 + 112.0 * open)
		for k in [-104.0, -68.0, -26.0, 26.0, 68.0, 104.0]:
			draw_line(at + up * 25.0 + side * k * 0.25, top + (side * k - up * 41.0) * open, Color(0.9, 0.95, 1, 0.8), 1.8, true)
		draw_set_transform(top, turn, Vector2(open, open))
		draw_texture_rect(CHUTE, Rect2(-112, -56, 224, 112), false)
	draw_set_transform(at, turn)
	draw_texture_rect(BOX, Rect2(-36, -29, 72, 58), false, Color(1, 1, 1, a))
	draw_set_transform(Vector2.ZERO)


## Yellow smoke shows from far away where the box is.
func _smoke(at: Vector2, drift: Vector2, a: float) -> void:
	for i in 14:
		var k := fposmod((i + _clock * 2.2) / 14.0, 1.0)
		var size := 24.0 + 118.0 * k
		draw_set_transform(at + drift * pow(k, 0.85) + Vector2(sin(i * 1.7 + _clock) * 16.0 * k, 0), i * 1.3)
		draw_texture_rect(PUFF, Rect2(-size / 2, -size / 2, size, size), false, Color(1.0, 0.56 + 0.12 * k, 0.16 + 0.2 * k, 0.6 * (1.0 - k) * minf(1.0, k * 8.0) * a))
	draw_set_transform(Vector2.ZERO)


func _draw_opened() -> void:
	var at := box_at(taken_at)
	var s := t - taken_at
	var a := clampf((SHOW - s) * 2.0, 0.0, 1.0)
	var col := Color(1, 1, 1, a)
	draw_set_transform(at + Vector2(40.0 + s * 60.0, -30.0 - sin(minf(s, 1.0) * PI) * 50.0), 0.7 + s * 2.0)
	draw_texture_rect(LID, Rect2(-36, -12, 72, 24), false, col)
	draw_set_transform(Vector2.ZERO)
	draw_texture_rect(BOX, Rect2(at - Vector2(36, 29), Vector2(72, 58)), false, col)
	var c := at + Vector2(0, -60.0 - 50.0 * minf(1.0, s * 3.0) - s * 10.0)
	var hex := Kit.hexagon(c, 32.0)
	draw_colored_polygon(hex, Color(Kit.LINE.lightened(0.25) if kind == GUN else Kit.NAVY, 0.9 * a))      # guns are dark
	Kit.outline(self, hex, Color(Kit.AMBER, a), 3.0)
	if kind == GUN:
		var pic: Texture2D = load(Weapons.LIST[gun]["tex"])
		var size := pic.get_size() * (50.0 / pic.get_width())
		draw_texture_rect(pic, Rect2(c - size / 2.0, size), false, col)
	elif kind == SHIELD:
		draw_colored_polygon(PackedVector2Array([c + Vector2(0, -17), c + Vector2(14, -11), c + Vector2(12, 6), c + Vector2(0, 17), c + Vector2(-12, 6), c + Vector2(-14, -11)]), Color(Kit.AMBER, a))
	else:
		_bolt(self, c, 1.0, Color(Kit.AMBER, a))
	draw_string_outline(Kit.FONT, c + Vector2(-110, -44), _name(), HORIZONTAL_ALIGNMENT_CENTER, 220, 20, 6, Color(Kit.NAVY, a))
	draw_string(Kit.FONT, c + Vector2(-110, -44), _name(), HORIZONTAL_ALIGNMENT_CENTER, 220, 20, Color(Kit.AMBER, a))


static func _bolt(c: CanvasItem, p: Vector2, k: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for v in [Vector2(5, -19), Vector2(-12, 3), Vector2(-2, 3), Vector2(-5, 19), Vector2(12, -4), Vector2(2, -4)]:
		pts.append(p + v * k)
	c.draw_colored_polygon(pts, col)


## Called by the match screen: the message, and how long your shield or double damage lasts.
func draw_signs(c: Control, vs: Vector2, me, font: Font) -> void:
	if _sign_t > 0.0:
		var a := clampf(_sign_t * 2.0, 0.0, 1.0)
		_text(c, Kit.title_font(), 92, _sign[0], 32, Color(Kit.AMBER, a), vs)
		_text(c, font, 118, _sign[1], 19, Color(1, 1, 1, a), vs)
		return
	if me == null or not me.alive:
		return
	var have := []
	if doubles.has(me.peer_id):
		have.append("DOUBLE DAMAGE  %d" % ceili(doubles[me.peer_id]))
	if shields.has(me.peer_id):
		have.append("SHIELD  %d" % shields[me.peer_id][0])
	if not have.is_empty():
		_text(c, font, 78, "     ".join(have), 20, Kit.AMBER, vs)


func _text(c: Control, font: Font, y: float, text: String, size: int, col: Color, vs: Vector2) -> void:
	c.draw_string_outline(font, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, size, 8, Color(Kit.NAVY, 0.9 * col.a))
	c.draw_string(font, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, size, col)


func draw_on_map(c: Control, k: Vector2) -> void:
	if not waiting():
		return
	var p := (box_at(t) * k).clamp(Vector2(7, 7), c.size - Vector2(7, 7))
	c.draw_arc(p, 7.0 + fmod(_clock * 8.0, 6.0), 0.0, TAU, 20, Color(Kit.AMBER, 0.6), 1.5, true)
	c.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), Kit.NAVY)
	c.draw_rect(Rect2(p - Vector2(4, 4), Vector2(8, 8)), Kit.AMBER)
