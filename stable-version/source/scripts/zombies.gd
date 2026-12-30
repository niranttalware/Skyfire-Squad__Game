extends Node2D
## Zombie Survival. Exists only in that mode (game.zombies).
## Everybody (friends and bots) fights together against waves of zombies that get bigger and stronger.
## Who dies comes back after a while, bots when the wave is over. Nobody left standing = game over.
## The HOST decides everything; clients get to_state() inside the snapshots.

const ZombieScript := preload("res://scripts/zombie.gd")

const FIRST_ID := -1000            # zombies have ids from here down; bots are -1, -2, ...
const REST := 7.0                  # seconds between two waves
const FIRST_REST := 5.0
const COME_BACK := 10.0            # seconds a dead player waits
const AT_ONCE := 10                # never more zombies than this on the map (phones!)
const CROWD := 14                  # ... and never more than this together with the soldiers
const FAR := 950.0                 # they appear outside everybody's screen

var game
var wave := 0
var resting := true
var rest_t := FIRST_REST
var left := 0                      # zombies still to beat in this wave
var _to_come := 0
var _next_t := 0.0
var _next_id := FIRST_ID
var _camp := Vector2.ZERO
var _seen := [0, true]


func reset() -> void:
	for id in game.players.keys():
		if game.players[id].is_zombie():
			_remove(id)
	wave = 0
	resting = true
	rest_t = FIRST_REST
	left = 0
	_to_come = 0
	_camp = Vector2.ZERO
	_seen = [0, true]


func humans(only_alive := true) -> Array:
	return game.players.values().filter(func(p): return not p.is_zombie() and (p.alive or not only_alive))


func nearest_human(at: Vector2):
	var best = null
	for p in humans():
		if best == null or p.global_position.distance_squared_to(at) < best.global_position.distance_squared_to(at):
			best = p
	return best


## Zombies push each other aside a little instead of standing in one place.
func elbow_room(me) -> float:
	var push := 0.0
	for id in game.players:
		var o = game.players[id]
		if o != me and o.alive and o.is_zombie() and absf(o.global_position.y - me.global_position.y) < 60.0:
			var dx: float = me.global_position.x - o.global_position.x
			if absf(dx) < 38.0:
				push += 0.5 if dx > 0.0 or (dx == 0.0 and me.peer_id > o.peer_id) else -0.5
	return clampf(push, -0.7, 0.7)


# ---------------------------------------------------------------- rules (host)

func tick(delta: float) -> void:
	if humans(false).size() > 0 and humans().is_empty():
		game._end_match()
		return
	if resting:
		rest_t -= delta
		if rest_t <= 0.0:
			_start_wave()
		return
	var alive := 0
	for id in game.players.keys():
		var z = game.players[id]
		if not z.is_zombie():
			continue
		if z.alive:
			alive += 1
			var prey = nearest_human(z.global_position)
			z.lost_t = z.lost_t + delta if prey and prey.global_position.distance_to(z.global_position) > 1300.0 else 0.0
			if z.lost_t > 14.0:                  # lost its way: it comes from somewhere else
				z.lost_t = 0.0
				z.global_position = _place_for_zombie()
				z._prev_pos = z.global_position
		elif z.respawn_t < game.RESPAWN_TIME - 0.7:      # everybody has seen it die
			_remove(id)
	_next_t -= delta
	if _to_come > 0 and _next_t <= 0.0 and alive < mini(AT_ONCE, CROWD - humans(false).size()):
		_next_t = 0.7
		_to_come -= 1
		alive += 1
		_add_zombie()
	left = _to_come + alive
	if left == 0:
		resting = true
		rest_t = REST
		for p in humans(false):
			if not p.alive:
				game.respawn(p)


## More soldiers = more zombies; a bot counts for half a player.
func _start_wave() -> void:
	wave += 1
	resting = false
	var strength := 0.0
	for p in humans(false):
		strength += 1.0 if p.peer_id > 0 else 0.5
	_to_come = maxi(4, int((3.0 + 2.0 * wave) * (0.6 + 0.4 * strength)))
	left = _to_come
	_next_t = 0.0


func _add_zombie() -> void:
	_next_id -= 1
	var z = game._create_player(_next_id)
	var r := randf()
	var kind := ZombieScript.WALKER
	if wave >= 4 and r < minf(0.04 + wave * 0.012, 0.18):
		kind = ZombieScript.BRUTE
	elif wave >= 3 and r < 0.34:
		kind = ZombieScript.SPITTER
	elif wave >= 2 and r < 0.6:
		kind = ZombieScript.RUNNER
	z.reset_for_spawn(_place_for_zombie())
	z.protect_t = 0.0
	z.set_kind(kind, 1.0 + 0.1 * (wave - 1))


func _remove(id: int) -> void:
	game.players[id].queue_free()
	game.players.erase(id)


## Out of sight of every soldier, but not at the other end of the world.
func _place_for_zombie() -> Vector2:
	var spots := []
	for s in game.map.spawns_all:
		var p = nearest_human(s)
		var d: float = p.global_position.distance_to(s) if p else 9999.0
		spots.append([d if d > FAR else 99999.0 - d, s])
	spots.sort_custom(func(a, b): return a[0] < b[0])
	return spots[randi() % 5][1]


## Soldiers start together; later they come back near a friend, away from the zombies.
func place_for(p) -> Vector2:
	var spots: Array = game.map.spawns_all.filter(func(s): return Rect2(game.map.WORLD).grow_individual(-game.EDGE.x, 0.0, -game.EDGE.x, -game.EDGE.y).has_point(s))
	if _camp == Vector2.ZERO:
		_camp = spots.pick_random()
	var near: Vector2 = _camp
	for f in humans():
		if f != p and not resting:
			near = f.global_position
	var best: Vector2 = spots[0]
	var best_d := INF
	for s in spots:
		var d: float = s.distance_to(near) + randf() * 60.0
		for id in game.players:
			var o = game.players[id]
			if o != p and o.alive:
				var gap: float = o.global_position.distance_to(s)
				d += maxf(0.0, 800.0 - gap) * 4.0 if o.is_zombie() else (400.0 if gap < 60.0 else 0.0)
		if d < best_d:
			best_d = d
			best = s
	return best


## How long this soldier stays out.
func out_time(p) -> float:
	return COME_BACK if p.peer_id > 0 else 9999.0


func result() -> String:
	if GameRules.zombie_time > 0.0 and not humans().is_empty():
		return "YOU SURVIVED!\nWAVE %d" % maxi(wave, 1)
	return "GAME OVER\nYOU REACHED WAVE %d" % maxi(wave, 1)


# ---------------------------------------------------------------- network + screen

func to_state() -> Array:
	return [wave, resting, rest_t, left]


func from_state(s: Array) -> void:
	wave = s[0]
	resting = s[1]
	rest_t = s[2]
	left = s[3]


func label() -> String:
	if resting:
		return "WAVE %d IN %d" % [wave + 1, ceili(maxf(rest_t, 0.0))]
	return "WAVE %d   ZOMBIES %d" % [wave, left]


func _process(_delta: float) -> void:
	var now := [wave, resting]
	if now == _seen or game.winner_text != "":
		return
	_seen = now
	if resting and wave > 0:
		game.hud.announce("WAVE %d CLEARED!" % wave, "Everybody is back. Get ready for the next one")
		game.fx.play("streak", game.camera.get_screen_center_position(), 0.9, -2.0)
	elif not resting:
		var news := {2: "Runners are coming: they are fast", 3: "Spitters are coming: keep away from the acid", 4: "Brutes are coming: big and strong"}
		game.hud.announce("WAVE %d" % wave, news.get(wave, "%d zombies are coming" % left))
		game.fx.play("whoosh", game.camera.get_screen_center_position(), 0.4, 3.0)
