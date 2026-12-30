extends Node2D
## Last Soldier Standing. Exists only in that mode (game.last).
## Rounds with ONE life each: the last soldier alive wins the round. A storm closes in on one place, so
## nobody can hide. Who is out watches the others until the next round.
## New rounds start until the match time is over; the running round is played to its end. The most rounds won wins.
## The HOST decides everything; clients get to_state() inside the snapshots.

const Kit := preload("res://scripts/ui_kit.gd")

enum {WAIT, READY, FIGHT, REST}    # too few soldiers / nobody can be hurt yet / fight / the round is over
const FIRST_READY := 6.0           # phones need a moment to build the map
const READY_TIME := 4.0
const REST_TIME := 4.0
const CALM := 12.0                 # the storm waits,
const CLOSING := 55.0              # closes until the circle is SMALL,
const LAST := 20.0                 # and then closes completely
const SMALL := 330.0
const HURT := 0.5                  # it hurts this often
const HURRY := 3.0                 # only bots left: the storm is this much faster
const WATCH_AFTER := 1.6           # seconds until you see somebody else after you are out
const STORM := Color(0.68, 0.36, 1.0)

var game
var phase := WAIT
var t := 0.0                       # READY, REST: seconds left; FIGHT: seconds since the start
var round_no := 0
var at := Vector2.ZERO             # the middle of the circle
var radius := 9999.0
var won := 0                       # who won the round (0 = nobody)
var points := {}                   # player id -> rounds won
var _spots := []
var _wide := 6000.0
var _hurt_t := 0.0
# what this phone shows
var _seen_round := 0
var _seen_phase := WAIT
var _warned := false
var _out_t := 0.0
var _watch_id := 0


func _ready() -> void:
	z_index = 3
	if Network.is_host:
		_find_places()
		reset()


func reset() -> void:
	points.clear()
	round_no = 0
	won = 0
	phase = WAIT
	radius = 9999.0


## The most open places, not too close to the ends of the map.
func _find_places() -> void:
	var width: float = game.map.WORLD.size.x
	for p in game.map.spawns_all:
		if p.x < width * 0.2 or p.x > width * 0.8:
			continue
		var air := 0
		for x in 9:
			for y in 7:
				air += int(not game.map.solid_at(p + Vector2((x - 4) * 60.0, 30.0 - y * 50.0)))
		_spots.append([air, p])
	_spots.sort_custom(func(a, b): return a[0] > b[0])
	_spots = _spots.slice(0, 8).map(func(s): return s[1])
	if _spots.is_empty():
		_spots = game.map.spawns_all.duplicate()


# ---------------------------------------------------------------- rules (host)

func tick(delta: float) -> void:
	var here: Array = game.players.values()
	game.time_left = maxf(0.0, game.time_left - delta) if phase != WAIT else GameRules.match_time
	match phase:
		WAIT:
			if here.size() > 1:
				_new_round()
		READY:
			t -= delta
			for p in here:
				p.protect_t = maxf(p.protect_t, t)
			if t <= 0.0:
				phase = FIGHT
				t = 0.0
				game.grenades.clear()
		FIGHT:
			var people := here.any(func(p): return p.alive and p.peer_id > 0)
			t += delta * (1.0 if people else HURRY)
			radius = _radius_at(t)
			_storm(delta)
			var alive := standing()
			if alive.size() < 2:
				_round_over(alive[0] if alive.size() == 1 else null)
		REST:
			t -= delta
			for p in here:
				p.protect_t = maxf(p.protect_t, t)
			if t <= 0.0:
				if game.time_left <= 0.0:
					game._end_match()
				elif here.size() > 1:
					_new_round()
				else:
					reset()
					for p in here:
						if not p.alive:
							game.respawn(p)


func standing() -> Array:
	return game.players.values().filter(func(p): return p.alive)


func _new_round() -> void:
	round_no += 1
	phase = READY
	t = FIRST_READY if round_no == 1 else READY_TIME
	won = 0
	var old := at
	while at == old:
		at = _spots.pick_random()
		if _spots.size() < 2:
			break
	_wide = 0.0
	for s in game.map.spawns_all:
		_wide = maxf(_wide, s.distance_to(at) + 350.0)
	radius = _wide
	game.bullets.clear()
	game.rockets.clear()
	game.grenades.clear()
	for p in game.players.values():
		p.alive = false                    # so that nobody keeps away from an old place
	for p in game.players.values():
		game.respawn(p)
	for pk in game.pickups:
		pk["timer"] = minf(pk["timer"], 0.1)


func _radius_at(s: float) -> float:
	if s < CALM + CLOSING:
		return lerpf(_wide, SMALL, clampf((s - CALM) / CLOSING, 0.0, 1.0))
	return maxf(0.0, SMALL * (1.0 - (s - CALM - CLOSING) / LAST))


func in_storm(p) -> bool:
	return p.global_position.distance_to(at) > radius


func _storm(delta: float) -> void:
	_hurt_t -= delta
	if _hurt_t > 0.0:
		return
	_hurt_t = HURT
	var wet := standing().filter(in_storm)
	wet.shuffle()
	wet.sort_custom(func(a, b): return a.hp < b.hp)
	for p in wet:
		if standing().size() < 2:          # the storm never takes the last one
			return
		p.last_hit_dir = Vector2.ZERO
		game.damage(p, 5 if radius > 0.0 else 10, 0, "Storm")


func _round_over(p) -> void:
	won = p.peer_id if p else 0
	if p:
		points[won] = score(won) + 1
	if game.time_left <= 0.0:
		game._end_match()
		return
	phase = REST
	t = REST_TIME


## New soldiers wait for the next round.
func may_enter() -> bool:
	return phase == WAIT or phase == READY


func score(id: int) -> int:
	return int(points.get(id, 0))


## The soldier with the most rounds; kills decide when it is equal.
func best():
	var top = null
	for id in game.players:
		if top == null or [score(id), game.players[id].kills] > [score(top.peer_id), top.kills]:
			top = game.players[id]
	return top


## Bots fight like always, but go to the middle in time.
func bot_goal(me) -> Vector2:
	if phase == FIGHT and me.global_position.distance_to(at) > maxf(radius - 260.0, radius * 0.5):
		return at
	return Vector2.INF


# ---------------------------------------------------------------- network

func to_state() -> Array:
	return [phase, t, round_no, at, radius, won, points]


func from_state(s: Array) -> void:
	phase = s[0]
	t = s[1]
	round_no = s[2]
	at = s[3]
	radius = s[4]
	won = s[5]
	points = s[6]


# ---------------------------------------------------------------- watching (every phone for itself)

## True once when a round starts: everybody is somewhere else now.
func just_started() -> bool:
	if round_no == _seen_round:
		return false
	_seen_round = round_no
	return round_no > 0


## Whom the camera follows: you, or somebody who is still in when you are out.
func watched(me, delta: float):
	if me.alive:
		_out_t = 0.0
		_watch_id = 0
		return me
	_out_t += delta
	var now = game.players.get(_watch_id)
	if now and now.alive:
		return now
	if _out_t < WATCH_AFTER and me.deaths > 0:
		return now if now else me
	var next = game.players.get(me.last_attacker) if _watch_id == 0 else null
	if next == null or not next.alive:
		next = null
		var from: Vector2 = now.global_position if now else me.global_position
		for p in standing():
			if next == null or p.global_position.distance_to(from) < next.global_position.distance_to(from):
				next = p
	if next == null:
		return now if now else me
	_watch_id = next.peer_id
	return next


func watching() -> bool:
	return _watch_id != 0


# ---------------------------------------------------------------- what you see and hear

func _process(_delta: float) -> void:
	queue_redraw()
	if game.winner_text != "":
		_seen_phase = WAIT
		return
	var middle: Vector2 = game.camera.get_screen_center_position()
	if phase != _seen_phase:
		_seen_phase = phase
		_warned = false
		if phase == READY:
			game.hud.announce("ROUND %d" % round_no, "The last one alive wins the round")
			game.fx.play("whoosh", middle, 0.6, 0.0)
		elif phase == FIGHT:
			game.hud.announce("FIGHT!", "%d soldiers, one life each" % standing().size())
			game.fx.play("streak", middle, 1.0, -2.0)
		elif phase == REST:
			var p = game.players.get(won)
			var mine: bool = won == multiplayer.get_unique_id()
			var name_ := "NOBODY" if p == null else String(p.display_name).to_upper()
			game.hud.announce("YOU WIN ROUND %d!" % round_no if mine else "%s WINS ROUND %d" % [name_, round_no], _next_text(p))
			game.fx.play("streak", middle, 1.2 if mine else 0.8, -2.0)
	if phase == FIGHT and t > CALM and not _warned:
		_warned = true
		game.hud.announce("THE STORM IS CLOSING IN!", "Stay inside the circle")
		game.fx.play("whoosh", middle, 0.4, 2.0)


## What the winner of the round still needs.
func _next_text(p) -> String:
	if p == null:
		return "Next round starts in a moment"
	return "%d round%s won. Next round starts in a moment" % [score(won), "" if score(won) == 1 else "s"]


func label() -> String:
	if phase == WAIT:
		return "WAITING"
	return "ROUND %d   %d LEFT" % [round_no, standing().size()]


func _draw() -> void:
	if phase != FIGHT and phase != REST:
		return
	var half: Vector2 = get_viewport_rect().size / game.camera.zoom / 2.0
	var far: Vector2 = (game.camera.get_screen_center_position() - at).abs() + half
	if far.length() < radius - 30.0:           # no storm on the screen
		return
	const W := 12000.0
	if radius > 1.0:
		draw_arc(at, radius + W / 2.0, 0.0, TAU, 96, Color(STORM.darkened(0.45), 0.42), W)
		draw_arc(at, radius + 26.0, 0.0, TAU, 96, Color(STORM, 0.22), 52.0)
		draw_arc(at, radius, 0.0, TAU, 96, STORM.lightened(0.35), 6.0)
	else:
		draw_rect(Rect2(at - Vector2(W, W), Vector2(W, W) * 2.0), Color(STORM.darkened(0.45), 0.42))


## Called by the match screen: what happens now, and the way into the circle.
func draw_signs(c: Control, vs: Vector2, me, font: Font) -> void:
	if me == null:
		return
	var text := ""
	var col := Color.WHITE
	var wet: bool = phase == FIGHT and me.alive and in_storm(me)
	if phase == WAIT:
		text = "WAITING FOR ANOTHER SOLDIER"
	elif phase == READY:
		text = "THE FIGHT STARTS IN %d" % ceili(maxf(t, 0.0))
		col = Kit.AMBER
	elif wet:
		text = "YOU ARE IN THE STORM: FLY TO THE CIRCLE!"
		col = Kit.FIRE
	elif not me.alive:
		var p = game.players.get(_watch_id)
		if p:
			text = "YOU ARE OUT UNTIL THE NEXT ROUND: WATCHING %s" % String(p.display_name).to_upper()
			col = Kit.CYAN.lightened(0.3)
	elif phase == FIGHT and t < CALM:
		text = "THE STORM COMES IN %d" % ceili(CALM - t)
	elif phase == FIGHT and game.time_left <= 0.0:
		text = "TIME IS OVER: THIS IS THE LAST ROUND"
		col = Kit.AMBER
	elif phase == FIGHT:
		text = "%d SOLDIERS LEFT" % standing().size()
	if text != "":
		c.draw_string_outline(font, Vector2(0, 78), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, 6, Color(Kit.NAVY, 0.85))
		c.draw_string(font, Vector2(0, 78), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, col)
	if phase != FIGHT or not me.alive or me.global_position.distance_to(at) < radius - 200.0:
		return
	var to: Vector2 = c.get_viewport().get_canvas_transform() * at
	if Rect2(Vector2.ZERO, vs).grow(-30.0).has_point(to):
		return
	var dir := (to - vs / 2).normalized()
	var room := Rect2(Vector2(70, 225), vs - Vector2(140, 485))
	var p := to.clamp(room.position, room.end)
	var edge := Kit.FIRE if wet else STORM.lightened(0.35)
	c.draw_circle(p, 24.0, Color(Kit.NAVY, 0.8))
	c.draw_arc(p, 24.0, 0.0, TAU, 32, edge, 3.0, true)
	c.draw_arc(p, 10.0, 0.0, TAU, 24, Color.WHITE, 3.0, true)
	c.draw_colored_polygon(PackedVector2Array([p + dir * 42, p + dir * 29 + dir.orthogonal() * 10, p + dir * 29 - dir.orthogonal() * 10]), edge)
	c.draw_string_outline(font, p + Vector2(-60, 43), "CIRCLE", HORIZONTAL_ALIGNMENT_CENTER, 120, 14, 5, Color(Kit.NAVY, 0.85))
	c.draw_string(font, p + Vector2(-60, 43), "CIRCLE", HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color.WHITE)


## The circle on the small map (only the part that fits on it).
func draw_on_map(c: Control, k: Vector2) -> void:
	if phase == WAIT:
		return
	var box := Rect2(Vector2.ZERO, c.size)
	var lines := PackedVector2Array()
	for i in 48:
		var a := (at + Vector2.from_angle(i * TAU / 48.0) * radius) * k
		var b := (at + Vector2.from_angle((i + 1) * TAU / 48.0) * radius) * k
		if box.has_point(a) and box.has_point(b):
			lines.append_array([a, b])
	if not lines.is_empty():
		c.draw_multiline(lines, STORM.lightened(0.35), 2.0)
	var m := at * k
	c.draw_multiline(PackedVector2Array([m - Vector2(4, 0), m + Vector2(4, 0), m - Vector2(0, 4), m + Vector2(0, 4)]), STORM.lightened(0.5), 2.0)
