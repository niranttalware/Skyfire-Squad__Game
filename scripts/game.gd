extends Node2D
## The 2D match (side view).
## HOST: simulates players, bullets, rockets, grenades, pickups, bots and the match;
##       sends snapshots 30x per second.
## CLIENT: sends inputs every physics frame and shows the snapshots.

const PlayerScript := preload("res://scripts/player.gd")
const TouchControlsScript := preload("res://scripts/touch_controls.gd")
const Weapons := preload("res://scripts/weapons.gd")
const BotScript := preload("res://scripts/bot.gd")
const MapScript := preload("res://scripts/map2d.gd")
const SoldierRig := preload("res://scripts/soldier_rig.gd")
const HudScript := preload("res://scripts/hud.gd")
const FxScript := preload("res://scripts/fx.gd")
const FlagsScript := preload("res://scripts/flags.gd")
const ZombiesScript := preload("res://scripts/zombies.gd")
const KingScript := preload("res://scripts/king.gd")
const StandingScript := preload("res://scripts/standing.gd")
const AirdropScript := preload("res://scripts/airdrop.gd")
const PracticeScript := preload("res://scripts/practice.gd")
const CareerScript := preload("res://scripts/career.gd")
const ZombieScript := preload("res://scripts/zombie.gd")

const RESPAWN_TIME := 3.0
const PICKUP_RESPAWN := 15.0
const HEALTH_PICKUP := 99
const BASE_ZOOM := 0.85
const BODY_ROOM := 54.0            # the screen ends this close to a soldier standing at the edge of the map

var players := {}
var bullets := []      # host dicts / client [pos, dir, weapon]
var rockets := []      # host dicts / client [pos, dir]
var grenades := []     # host dicts / client [pos] for a grenade, [pos, id, fuse] for gas
var nade_kind := Weapons.FRAG      # which grenade YOU throw
var _nade_taps_seen := 0
var _nade_id := 0
var explosions := []   # host dicts / client [pos, id]
var impacts := []      # host dicts / client [pos, id]
var pickups := []      # [{pos, item, timer}] ; client [pos, item]
var kill_feed := []

var team_scores := [0, 0]
var time_left := 0.0
var winner_text := ""
var _over_t := 0.0
var _event_id := 0

var bots := {}
var _next_bot := 0
var _send_tick := 0
var _snap_n := 0

var map: Node2D
var fx: Node2D
var flags: Node2D          # only in Capture the Flag
var zombies: Node2D        # only in Zombie Survival
var king: Node2D           # only in King of the Sky
var last: Node2D           # only in Last Soldier Standing
var airdrop: Node2D        # only when GameRules.has_airdrop()
var career: Node           # counts XP and missions, not in the practice
var practice: Node2D       # only in the practice
var hud
var touch
var camera: Camera2D
var zoom_idx := 0
var _flying := false      # the jetpack was used since you left the ground
var near_pickup := -1
var barrels := []          # host: [{hp, t}] per map.barrels; a barrel with t > 0 is gone
var barrels_alive := 0     # one bit per barrel, sent to clients
var _fuses := []           # barrels about to blow: [index, time, owner]
var trauma := 0.0          # camera shake, 0..1
const TOP_ROOM := 160.0            # at the top you stop just below the bars and buttons (screen pixels)
var _look := Vector2.ZERO
var _room := [BODY_ROOM, BODY_ROOM, 270.0]      # left, right, top: see _frame_edges

# local input state
var _aim := 0.0
var _counters := {"sw": 0, "gr": 0, "ml": 0, "pk": 0, "rl": 0}
var _prev_keys := {}
var _pickup_nodes := []
var _zoom_taps_seen := 0
var _was_alive := false
var _eye_id := 0           # whom the camera follows
var spawn_t := 0.0         # > 0 just after you (re)appear: a marker shows where you are

const SPAWN_MARK := 2.6
const EDGE := Vector2(960, 440)      # closer to the map edge the camera cannot centre on you


func _ready() -> void:
	map = MapScript.new()
	add_child(map)
	fx = FxScript.new()
	fx.game = self
	add_child(fx)
	if GameRules.mode == GameRules.MODE_CTF:
		flags = FlagsScript.new()
		flags.game = self
		add_child(flags)
	if GameRules.mode == GameRules.MODE_ZOMBIES:
		zombies = ZombiesScript.new()
		zombies.game = self
		add_child(zombies)
	if GameRules.mode == GameRules.MODE_KING:
		king = KingScript.new()
		king.game = self
		add_child(king)
	if GameRules.mode == GameRules.MODE_LAST:
		last = StandingScript.new()
		last.game = self
		add_child(last)
	if GameRules.has_airdrop():
		airdrop = AirdropScript.new()
		airdrop.game = self
		add_child(airdrop)
	if GameRules.practice:
		practice = PracticeScript.new()
		practice.game = self
		add_child(practice)
	else:
		career = CareerScript.new()
		career.game = self
		add_child(career)
	camera = Camera2D.new()
	camera.zoom = Vector2(BASE_ZOOM, BASE_ZOOM)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	camera.limit_left = 0
	camera.limit_top = int(map.CEILING)
	camera.limit_right = int(map.WORLD.size.x)
	camera.limit_bottom = int(map.WORLD.size.y) - 26      # room for the shake
	add_child(camera)
	camera.make_current()

	time_left = GameRules.chosen_time()      # without a limit the clock counts up
	barrels_alive = (1 << map.barrels.size()) - 1
	if Network.is_host:
		for i in map.barrels.size():
			barrels.append({"hp": Weapons.BARREL_HP, "t": 0.0})
		var guns := Weapons.PICKUP_WEAPONS.duplicate()
		guns.shuffle()                      # every gun type shows up somewhere
		for i in map.pickup_spots.size():
			var item: int = HEALTH_PICKUP if i % 4 == 3 else guns[i % guns.size()]
			if practice:
				break
			if GameRules.mode == GameRules.MODE_RACE and item != HEALTH_PICKUP:
				continue                    # no guns to find: you get them by kills
			pickups.append({"pos": map.pickup_spots[i], "item": item, "timer": 0.0})

	hud = HudScript.new()
	add_child(hud)
	touch = TouchControlsScript.new()
	hud.add_child(touch)
	hud.move_child(touch, 0)
	touch.blocked_controls = hud.touch_blockers
	touch.swap_area = hud.gun_row
	touch.nade_area = hud.nade_box
	hud.process_mode = Node.PROCESS_MODE_ALWAYS
	touch.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud.leave_pressed.connect(func(): Network.leave_game(""))
	if not Network.is_host:
		Network.state_received.connect(_on_state)


# ---------------------------------------------------------------- input

func _key_edge(key: int, name: String) -> bool:
	var down := Input.is_key_pressed(key)
	var was: bool = _prev_keys.get(name, false)
	_prev_keys[name] = down
	return down and not was


## In the air the dot pushed to the left or right flies straight to that side. A thumb never stays exactly level:
## a little up is still level, and only a clear push down (over 40 degrees) stops the jetpack. It works
## until you land, also after the thumb has lost the ring for a moment.
func _level_flight(me, move: Vector2) -> Vector2:
	if me == null or not me.alive or me.on_floor:
		_flying = false
		return move
	_flying = _flying or me.jetting
	if not _flying or move.length() < 0.35:
		return move
	var up := rad_to_deg(atan2(-move.y, absf(move.x)))
	if up > 22.0 or up < -40.0:
		return move
	up = deg_to_rad(maxf(0.0, remap(up, 8.0, 22.0, 0.0, 22.0)))
	return Vector2(signf(move.x) * cos(up) * move.length(), minf(-sin(up) * move.length(), -0.05))


func _gather_local_input() -> Dictionary:
	var move := Vector2.ZERO
	var shoot := false
	var me = players.get(multiplayer.get_unique_id())
	if hud.is_menu_open():
		pass
	elif touch.used:
		move = _level_flight(me, touch.move_vec)
		if touch.aim_vec.length() > 0.2:
			_aim = _assist(me, touch.aim_vec.angle())
		shoot = touch.aim_vec.length() > 0.55       # push the right stick far to fire
		# the right stick straight down also crouches, unless you run or fly
		if touch.aim_vec.y > 0.75 * maxf(touch.aim_vec.length(), 0.3) and absf(move.x) < 0.3 and move.y > -0.12:
			move.y = 1.0
		_counters["gr"] = touch.grenade_count
		_counters["rl"] = touch.reload_count
		_counters["ml"] = touch.melee_count
		_counters["pk"] = touch.pick_count
		_counters["sw"] = touch.swap_count
		if touch.nade_taps != _nade_taps_seen:
			_nade_taps_seen = touch.nade_taps
			nade_kind = 1 - nade_kind
		if touch.zoom_taps != _zoom_taps_seen:
			_zoom_taps_seen = touch.zoom_taps
			_cycle_zoom(me)
	else:
		move.x = float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT))
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_UP):
			move.y = -1.0
		elif Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			move.y = 1.0
		if me:
			_aim = (get_global_mouse_position() - me.shoulder()).angle()
		shoot = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		if _key_edge(KEY_Q, "q"):
			_counters["sw"] += 1
		if _key_edge(KEY_G, "g") or (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not _prev_keys.get("rmb", false)):
			_counters["gr"] += 1
		_prev_keys["rmb"] = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if _key_edge(KEY_T, "t"):
			nade_kind = 1 - nade_kind
		if _key_edge(KEY_F, "f"):
			_counters["ml"] += 1
		if _key_edge(KEY_E, "e"):
			_counters["pk"] += 1
		if _key_edge(KEY_R, "r"):
			_counters["rl"] += 1
		if _key_edge(KEY_Z, "z"):
			_cycle_zoom(me)
	return {"move": move, "aim": _aim, "shoot": shoot, "sw": _counters["sw"], "gr": _counters["gr"],
			"ml": _counters["ml"], "pk": _counters["pk"], "rl": _counters["rl"], "nt": nade_kind}


## Phones only: when the stick points almost at an enemy, help a little.
func _assist(me, a: float) -> float:
	if not me or not me.alive:
		return a
	var best := 0.17
	var out := a
	for id in players:
		var p = players[id]
		if p == me or not p.alive or _same_team(id, me.peer_id):
			continue
		var to: Vector2 = p.global_position + Vector2(0, -34) - me.shoulder()
		var off := angle_difference(a, to.angle())
		if absf(off) < best and to.length() < 950.0 and line_clear(me.shoulder(), p.shoulder()):
			best = absf(off)
			out = a + off * 0.65
	return out


func add_shake(amount: float, pos: Vector2) -> void:
	var k := 1.0 - camera.get_screen_center_position().distance_to(pos) / 1300.0
	trauma = minf(1.0, trauma + amount * maxf(k, 0.0))


## Is this place on the screen (or almost)? Things nobody can see are not animated.
func on_screen(pos: Vector2, margin := 220.0) -> bool:
	var half := get_viewport_rect().size / camera.zoom / 2.0 + Vector2(margin, margin)
	var d := (pos - camera.get_screen_center_position()).abs()
	return d.x < half.x and d.y < half.y


func _cycle_zoom(me) -> void:
	if not me:
		return
	var levels: Array = Weapons.LIST[me.weapon()]["zoom"]
	zoom_idx = (zoom_idx + 1) % levels.size()


# ---------------------------------------------------------------- per frame

func _physics_process(delta: float) -> void:
	var inp := _gather_local_input()
	if Network.is_host:
		Network.inputs[1] = inp
		_host_tick(delta)
	elif not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):   # not while leaving
		Network.submit_input.rpc_id(1, inp["move"], inp["aim"], inp["shoot"], inp["sw"], inp["gr"], inp["ml"], inp["pk"], inp["rl"], inp["nt"])
		var me = players.get(multiplayer.get_unique_id())
		if me and me.alive and winner_text == "":
			me.predict(delta, inp)


func _process(delta: float) -> void:
	var me = players.get(multiplayer.get_unique_id())
	SoldierRig.my_team = me.team if me and GameRules.is_team_mode() and not zombies else -1
	near_pickup = -1
	if me:
		var eye = last.watched(me, delta) if last else me      # who is out of the round watches somebody else
		camera.position = eye.shown_pos() + Vector2(0, -40)
		if me.alive and (not _was_alive or (last and last.just_started())):
			_look_at_me()
		elif eye.peer_id != _eye_id and eye != me:
			_look_at_me()
			spawn_t = 0.0
		_eye_id = eye.peer_id
		_was_alive = me.alive
		var levels: Array = Weapons.LIST[eye.weapon()]["zoom"]
		zoom_idx = mini(zoom_idx, levels.size() - 1)
		var z: float = BASE_ZOOM * float(levels[zoom_idx])
		camera.zoom = camera.zoom.lerp(Vector2(z, z), minf(1.0, 6.0 * delta))
		# aim the camera a little towards where you aim (helps with long guns)
		_look = _look.lerp(eye.aim_dir() * 120.0 * (1.0 / float(levels[zoom_idx]) - 0.6), minf(1.0, 4.0 * delta))
		camera.position = eye.shown_pos() + Vector2(0, -40) + _look      # inside the limits, unlike camera.offset
		_frame_edges(eye, delta)
		if me.alive:
			for i in pickups.size():
				var pk = pickups[i]
				var ppos: Vector2 = pk["pos"] if pk is Dictionary else pk[0]
				var item: int = pk["item"] if pk is Dictionary else pk[1]
				var vis: bool = (pk["timer"] <= 0.0) if pk is Dictionary else item >= 0
				if vis and item != HEALTH_PICKUP and ppos.distance_to(me.global_position + Vector2(0, -20)) < 90.0:
					near_pickup = i
	spawn_t = maxf(0.0, spawn_t - delta)
	if not Network.is_host:               # bullets keep flying between two snapshots
		for b in bullets:
			b[0] += b[1] * float(Weapons.LIST[b[2]]["speed"]) * 0.96 * delta
		for r in rockets:
			r[0] += r[1] * float(Weapons.LIST[Weapons.ROCKET]["speed"]) * delta
	trauma = maxf(0.0, trauma - delta * 1.7)
	camera.offset = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 26.0 * trauma * trauma
	if Network.is_host:
		barrels_alive = 0
		for i in barrels.size():
			barrels_alive |= int(barrels[i]["t"] <= 0.0) << i
	for i in map.barrels.size():
		map.set_barrel(i, (barrels_alive >> i) & 1 == 1)
	_update_pickup_nodes()
	touch.can_pick = near_pickup >= 0
	touch.grenades_left = (-1 if me.unlimited_grenades() else (me.gas if nade_kind == Weapons.GAS else me.grenades)) if me else 0
	touch.nade_kind = nade_kind
	if me:
		var levels: Array = Weapons.LIST[me.weapon()]["zoom"]
		touch.zoom_levels = levels.size()
		touch.zoom_text = str(snappedf(1.0 / float(levels[zoom_idx]), 0.1)).trim_suffix(".0") + "X"
		touch.reloading = me.reloading > 0.0
	hud.refresh(self, me, touch.used)


## The screen ends where the map ends: you can go right to the side of the screen, and up to the
## buttons at the top. At the sides there is just enough room for the soldier, plus the gun when it points outwards.
func _frame_edges(me, delta: float) -> void:
	var gun: Vector2 = me.aim_dir() * (Weapons.muzzle_length(me.weapon()) + 42.0)
	var want := [maxf(BODY_ROOM, -gun.x), maxf(BODY_ROOM, gun.x), 86.0 + TOP_ROOM / camera.zoom.y]
	for i in 3:
		_room[i] = lerpf(_room[i], want[i], minf(1.0, 8.0 * delta))
	# a soldier's middle can get 20 pixels from the side walls, and 86 below the ceiling
	camera.limit_left = 20 - int(_room[0])
	camera.limit_right = int(map.WORLD.size.x) - 20 + int(_room[1])
	camera.limit_top = int(map.CEILING) + 86 - int(_room[2])


## You just appeared somewhere: jump the camera there (no sliding across the map) and mark the spot.
func _look_at_me() -> void:
	zoom_idx = 0
	_look = Vector2.ZERO
	camera.zoom = Vector2(BASE_ZOOM, BASE_ZOOM)
	camera.offset = Vector2.ZERO
	camera.reset_smoothing()
	spawn_t = SPAWN_MARK


# ---------------------------------------------------------------- host simulation

func _host_tick(delta: float) -> void:
	if practice:
		practice.tick(delta)
	else:
		_sync_bots()
	var wanted := {}
	for id in Network.names:
		wanted[id] = Network.names[id]
	for id in bots:
		wanted[id] = bots[id].display_name
	for id in wanted:
		if not players.has(id):
			var np = _create_player(id)
			_dress(np)
			_assign_team(np)
			respawn(np)
		players[id].display_name = wanted[id]
		if Network.profiles.has(id):
			players[id].skin = Network.profiles[id][0]
			players[id].flame = Network.profiles[id][2]
			players[id].level = Network.profiles[id][3]
	for id in players.keys():
		if not wanted.has(id) and not players[id].is_zombie():
			players[id].queue_free()
			players.erase(id)

	if winner_text != "":
		_over_t -= delta
		if _over_t <= 0.0:
			_restart_match()
	else:
		if not last:                        # there the rounds have their own clock
			time_left += delta if GameRules.chosen_time() <= 0.0 else -delta
		if time_left <= 0.0 and not last:
			_end_match()
		for id in players:
			var p = players[id]
			var inp = bots[id].think(delta, p, self) if bots.has(id) else Network.inputs.get(id, {})
			p.simulate(delta, inp, self)
		if flags and winner_text == "":
			flags.tick(delta)
		if zombies and winner_text == "":
			zombies.tick(delta)
		if king and winner_text == "":
			king.tick(delta)
		if last and winner_text == "":
			last.tick(delta)
		if airdrop and winner_text == "":
			airdrop.tick(delta)

	for pk in pickups:
		if pk["timer"] > 0.0:
			pk["timer"] -= delta
			if pk["timer"] <= 0.0 and pk["item"] != HEALTH_PICKUP:
				pk["item"] = Weapons.PICKUP_WEAPONS[randi() % Weapons.PICKUP_WEAPONS.size()]

	_auto_heal()
	_update_bullets(delta)
	_update_rockets(delta)
	_update_grenades(delta)
	_update_barrels(delta)
	for e in explosions:
		e["t"] -= delta
	explosions = explosions.filter(func(e): return e["t"] > 0.0)
	for e in impacts:
		e["t"] -= delta
	impacts = impacts.filter(func(e): return e["t"] > 0.0)

	_send_tick += 1
	if _send_tick >= 2:
		_send_tick = 0
		if not multiplayer.get_peers().is_empty():
			Network.send_state(_snapshot())


func _sync_bots() -> void:
	var want := clampi(GameRules.bot_count, 0, Network.MAX_PLAYERS - Network.names.size())
	var tag := "" if multiplayer.multiplayer_peer is OfflineMultiplayerPeer else " [CPU]"      # friends want to know who is real
	while bots.size() < want:
		_next_bot += 1
		var used := []
		for b in bots.values():
			used.append(b.display_name)
		var name_choice: String = BotScript.NAMES[(_next_bot - 1) % BotScript.NAMES.size()]
		for n in BotScript.NAMES:
			if not used.has(n + tag):
				name_choice = n
				break
		bots[-_next_bot] = BotScript.new(-_next_bot, name_choice + tag)
	while bots.size() > want:
		bots.erase(bots.keys().back())


func _create_player(id: int):
	var p = ZombieScript.new() if id <= ZombiesScript.FIRST_ID else PlayerScript.new()
	p.peer_id = id
	p.world_light = map.light_at
	p.on_screen = on_screen
	add_child(p)
	players[id] = p
	return p


## A free colour for everyone; bots also get a random soldier.
func _dress(p) -> void:
	var used := []
	for id in players:
		if players[id] != p:
			used.append(players[id].tint)
	while used.has(p.tint):
		p.tint += 1
	if p.peer_id < 0:
		p.skin = randi() % PlayerScript.SoldierRig.FREE_LOOKS
	elif Network.profiles.has(p.peer_id):
		p.skin = Network.profiles[p.peer_id][0]


func respawn(p) -> void:
	if last and not last.may_enter():      # joined in the middle of a round
		p.alive = false
		p.respawn_t = 9999.0
		return
	if practice:
		p.reset_for_spawn(practice.place_for(p))
		return
	if zombies:
		p.reset_for_spawn(zombies.place_for(p))
		return
	var choices: Array = map.spawns_all
	if p.team == 0:
		choices = map.spawns_red
	elif p.team == 1:
		choices = map.spawns_blue
	var middle := Rect2(map.WORLD).grow_individual(-EDGE.x, 0.0, -EDGE.x, -EDGE.y)
	var good := choices.filter(func(s): return middle.has_point(s))
	if not good.is_empty():
		choices = good
	if king:
		choices = king.good_spawns(choices)
	var best: Vector2 = choices[0]
	var best_d := -1.0
	for sp in choices:
		var nearest := INF
		for id in players:
			var o = players[id]
			if o != p and o.alive and not _same_team(o.peer_id, p.peer_id):
				nearest = minf(nearest, sp.distance_to(o.global_position))
		nearest += randf() * 100.0
		if nearest > best_d:
			best_d = nearest
			best = sp
	p.reset_for_spawn(best)


func _assign_team(p) -> void:
	if not GameRules.is_team_mode():
		p.team = -1
		return
	if zombies:
		p.team = 0
		return
	var counts := [0, 0]
	for id in players:
		if players[id] != p and players[id].team >= 0:
			counts[players[id].team] += 1
	p.team = 0 if counts[0] <= counts[1] else 1


func _same_team(a_id: int, b_id: int) -> bool:
	if not GameRules.is_team_mode() or a_id == b_id:
		return false
	if not players.has(a_id) or not players.has(b_id):
		return false
	return players[a_id].team == players[b_id].team


func line_clear(a: Vector2, b: Vector2) -> bool:
	var steps := maxi(1, int(a.distance_to(b) / 24.0))
	for i in range(1, steps):
		if map.solid_at(a.lerp(b, float(i) / steps)):
			return false
	return true


func _hit_player(pos: Vector2, owner_id: int):
	for id in players:
		var p = players[id]
		if not p.alive or id == owner_id or _same_team(id, owner_id):
			continue
		var d: Vector2 = p.to_body(pos)
		if absf(d.x) < 22.0 * p.bulk and d.y > p.top_y() and d.y < 32.0:
			return p
	return null


func fire_weapon(p, w: int) -> void:
	var wd: Dictionary = Weapons.LIST[w]
	var start: Vector2 = p.muzzle_pos()
	if not line_clear(p.shoulder(), start):
		start = p.shoulder()
	if wd["kind"] == "rocket":
		rockets.append({"pos": start, "vel": p.aim_dir() * float(wd["speed"]), "owner": p.peer_id, "life": float(wd["life"])})
		return
	for i in int(wd["pellets"]):
		var dir := Vector2.from_angle(p.aim + randf_range(-wd["spread"], wd["spread"]))
		bullets.append({"pos": start, "vel": dir * float(wd["speed"]) * randf_range(0.92, 1.0), "owner": p.peer_id,
				"life": float(wd["life"]), "damage": int(wd["damage"]), "w": w})


func _update_bullets(delta: float) -> void:
	var keep := []
	for b in bullets:
		b["life"] -= delta
		if b["life"] <= 0.0:
			continue
		var travel: Vector2 = b["vel"] * delta
		var steps := maxi(1, ceili(travel.length() / 12.0))
		var alive_b := true
		var near := _barrels_near(b["pos"], travel.length() + 60.0)
		for s in steps:
			b["pos"] += travel / steps
			if map.solid_at(b["pos"]):
				_impact(b["pos"])
				alive_b = false
				break
			var bi := _hit_barrel(b["pos"], near)
			if bi >= 0:
				_impact(b["pos"])
				_hurt_barrel(bi, b["damage"], int(b["owner"]))
				alive_b = false
				break
			var hit = _hit_player(b["pos"], int(b["owner"]))
			if hit:
				var dmg: int = b["damage"]
				var cause: String = Weapons.LIST[b["w"]]["name"]
				var head: bool = hit.to_body(b["pos"]).y < hit.chin_y()
				if head:
					dmg = int(dmg * Weapons.HEADSHOT_MULT)
					cause += " HEADSHOT"
				hit.last_hit_dir = (b["vel"] as Vector2).normalized()
				damage(hit, dmg, int(b["owner"]), cause, head)
				alive_b = false
				break
		if alive_b:
			keep.append(b)
	bullets = keep


func _barrels_near(pos: Vector2, reach: float) -> Array:
	var out := []
	for i in barrels.size():
		if barrels[i]["t"] <= 0.0 and pos.distance_squared_to(map.barrels[i]) < reach * reach:
			out.append(i)
	return out


func _hit_barrel(pos: Vector2, near: Array) -> int:
	for i in near:
		var d: Vector2 = pos - map.barrels[i]
		if absf(d.x) < 21.0 and d.y > -60.0 and d.y < 0.0:
			return i
	return -1


func _hurt_barrel(i: int, amount: float, owner_id: int) -> void:
	barrels[i]["hp"] -= amount
	if barrels[i]["hp"] <= 0.0 and not _fuses.any(func(f): return f[0] == i):
		_fuses.append([i, 0.12, owner_id])


func _update_barrels(delta: float) -> void:
	for b in barrels:
		if b["t"] > 0.0:
			b["t"] -= delta
			if b["t"] <= 0.0:
				b["hp"] = Weapons.BARREL_HP
	var now := []
	for f in _fuses:
		f[1] -= delta
		if f[1] <= 0.0:
			now.append(f)
	_fuses = _fuses.filter(func(f): return f[1] > 0.0)
	for f in now:
		barrels[f[0]]["t"] = Weapons.BARREL_RESPAWN
		_explode(map.barrels[f[0]] + Vector2(0, -30), f[2], Weapons.BARREL_RADIUS, Weapons.BARREL_DAMAGE, "Barrel")


func _impact(pos: Vector2) -> void:
	_event_id += 1
	impacts.append({"pos": pos, "t": 0.25, "id": _event_id})


func _update_rockets(delta: float) -> void:
	var keep := []
	for r in rockets:
		r["life"] -= delta
		var travel: Vector2 = r["vel"] * delta
		var steps := maxi(1, ceili(travel.length() / 12.0))
		var boom: bool = r["life"] <= 0.0
		for s in steps:
			if boom:
				break
			r["pos"] += travel / steps
			if map.solid_at(r["pos"]) or _hit_barrel(r["pos"], _barrels_near(r["pos"], 80.0)) >= 0 or _hit_player(r["pos"], int(r["owner"])):
				boom = true
		if boom:
			_explode(r["pos"], int(r["owner"]), Weapons.ROCKET_RADIUS, Weapons.LIST[Weapons.ROCKET]["damage"], "Rocket")
		else:
			keep.append(r)
	rockets = keep


func throw_grenade(p, kind := Weapons.FRAG) -> void:
	var dir: Vector2 = (p.aim_dir() + Vector2(0, -0.15)).normalized()
	grenades.append({"pos": p.shoulder() + dir * 20.0, "vel": dir * Weapons.GRENADE_SPEED + p.velocity * 0.4,
			"owner": p.peer_id, "fuse": Weapons.GRENADE_FUSE})
	if kind != Weapons.GAS:
		return
	var g: Dictionary = grenades.back()
	_nade_id += 1
	g["gas"] = _nade_id
	g["vel"] = dir * Weapons.GAS_SPEED + p.velocity * 0.4
	g["fuse"] = Weapons.GAS_FUSE
	var mine := grenades.filter(func(o): return o.has("gas") and o["owner"] == p.peer_id and o["fuse"] > Weapons.GAS_FADE - Weapons.GAS_TIME)
	if mine.size() > Weapons.GAS_MAX_CLOUDS:
		mine[0]["fuse"] = Weapons.GAS_FADE - Weapons.GAS_TIME


func _update_grenades(delta: float) -> void:
	var keep := []
	for id in players:
		players[id].gas_t -= delta
	for g in grenades:
		g["fuse"] -= delta
		if g.has("gas"):
			_gas_hurts(g)
			if g["fuse"] <= 0.0:          # it broke: the cloud stays here, also in the air
				if g["fuse"] > -Weapons.GAS_TIME:
					keep.append(g)
				continue
			if g.has("still"):            # lies on the ground
				keep.append(g)
				continue
		var vel: Vector2 = g["vel"]
		vel.y += Weapons.GRENADE_GRAVITY * delta
		var old: Vector2 = g["pos"]
		var np: Vector2 = old + vel * delta
		if map.solid_at(np):
			if map.solid_at(Vector2(np.x, old.y)):
				vel.x *= -0.5
			else:
				vel.y *= -0.45
				vel.x *= 0.8
				if g.has("gas") and vel.length() < 110.0 and map.solid_at(old + Vector2(0, 12)):
					g["still"] = true
			np = old
		g["vel"] = vel
		g["pos"] = np
		if g["fuse"] <= 0.0 and not g.has("gas"):
			_explode(np, int(g["owner"]), Weapons.GRENADE_RADIUS, Weapons.GRENADE_DAMAGE, "Grenade")
		else:
			keep.append(g)
	grenades = keep


## Everyone in the cloud loses health: enemies, and also the one who threw it. Rock keeps the gas out.
func _gas_hurts(g: Dictionary) -> void:
	var r := Weapons.gas_radius(g["fuse"])
	if r <= 0.0 or g["fuse"] < 1.0 - Weapons.GAS_TIME:      # not open yet / almost gone
		return
	for id in players:
		var p = players[id]
		var owner_id := int(g["owner"])
		if not p.alive or p.gas_t > 0.0 or (id != owner_id and _same_team(id, owner_id)):
			continue
		var middle: Vector2 = p.global_position + p.BODY_MID
		if middle.distance_to(gas_centre(g["pos"])) > r or not gas_reaches(g["pos"], middle):
			continue
		p.gas_t = Weapons.GAS_TICK
		p.last_hit_dir = Vector2.ZERO
		damage(p, int(Weapons.GAS_DAMAGE * (Weapons.SELF_DAMAGE_FACTOR if id == owner_id else 1.0)), owner_id, "Gas")


## Middle of the cloud: where the grenade broke, but at least 55 above the ground.
func gas_centre(pos: Vector2) -> Vector2:
	for i in range(1, 6):
		if map.solid_at(pos + Vector2(0, i * 11)):
			return pos + Vector2(0, i * 11 - 66)
	return pos


func gas_reaches(pos: Vector2, to: Vector2) -> bool:
	if map.solid_at(pos + Vector2(0, -10)):              # it broke right under a ceiling
		return line_clear(pos, to)
	return line_clear(pos + Vector2(0, -10), to) or line_clear(pos + Vector2(0, -10), pos + Vector2(0, -80)) and line_clear(pos + Vector2(0, -80), to)


func _explode(pos: Vector2, owner_id: int, radius: float, max_dmg: float, cause: String) -> void:
	_event_id += 1
	explosions.append({"pos": pos, "t": 0.5, "id": _event_id})
	for i in _barrels_near(pos, radius):
		_hurt_barrel(i, 999.0, owner_id)
	for id in players:
		var p = players[id]
		if not p.alive or _same_team(id, owner_id):
			continue
		var center: Vector2 = p.global_position + Vector2(0, -28)
		var dist := pos.distance_to(center)
		if dist > radius:
			continue
		var k := 1.0 - dist / radius
		var dmg := max_dmg * k
		if id == owner_id:
			dmg *= Weapons.SELF_DAMAGE_FACTOR
		var push := (center - pos).normalized()
		p.velocity += push * 700.0 * k + Vector2(0, -210 * k)
		p.last_hit_dir = push
		damage(p, int(dmg), owner_id, cause)


func melee(p) -> void:
	var facing := Vector2.RIGHT if cos(p.aim) >= 0.0 else Vector2.LEFT
	for id in players:
		var o = players[id]
		if o == p or not o.alive or _same_team(id, p.peer_id):
			continue
		var d: Vector2 = o.global_position - p.global_position
		if absf(d.y) < 70.0 and d.x * facing.x > -10.0 and absf(d.x) < Weapons.MELEE_RANGE:
			o.velocity += facing * 300.0 + Vector2(0, -120)
			o.last_hit_dir = facing
			damage(o, Weapons.MELEE_DAMAGE, p.peer_id, "Melee")


## Health packs are used by walking over them.
func _auto_heal() -> void:
	for pk in pickups:
		if pk["item"] != HEALTH_PICKUP or pk["timer"] > 0.0:
			continue
		for id in players:
			var p = players[id]
			if p.alive and not p.is_zombie() and p.hp < 90.0 and pk["pos"].distance_to(p.global_position + Vector2(0, -20)) < 60.0:
				p.hp = 100.0
				pk["timer"] = PICKUP_RESPAWN
				break


func try_pickup(p) -> void:
	for pk in pickups:
		if pk["timer"] > 0.0 or pk["item"] == HEALTH_PICKUP:
			continue
		if pk["pos"].distance_to(p.global_position + Vector2(0, -20)) < 90.0:
			p.give_weapon(pk["item"])
			pk["timer"] = PICKUP_RESPAWN
			return


func damage(p, amount: int, attacker_id: int, cause: String, head := false) -> void:
	if not p.alive or amount <= 0 or p.protect_t > 0.0:
		return
	if attacker_id < 0:   # bots have negative ids
		amount = maxi(1, roundi(amount * BotScript.DAMAGE_MULT[clampi(GameRules.bot_difficulty, 0, 2)]))
	if airdrop:
		amount = airdrop.change(p, amount, attacker_id)
		if amount <= 0:
			p.since_hit = 0.0
			return
	p.hp -= amount
	p.last_attacker = attacker_id
	p.last_head = head
	p.since_hit = 0.0
	if p.hp <= 0:
		kill(p, attacker_id, cause)


func kill(p, killer_id: int, cause: String) -> void:
	if not p.alive:
		return
	p.alive = false
	p.hp = 0
	p.respawn_t = zombies.out_time(p) if zombies and not p.is_zombie() else (9999.0 if last else RESPAWN_TIME)
	p.deaths += 1
	p.jetting = false
	if killer_id == p.peer_id:
		kill_feed.append("%s  [%s]  self" % [p.display_name, cause])
	elif players.has(killer_id):
		players[killer_id].kills += 1
		if GameRules.mode == GameRules.MODE_RACE:
			players[killer_id].next_race_gun()
		if GameRules.mode == GameRules.MODE_TDM and players[killer_id].team >= 0:
			team_scores[players[killer_id].team] += 1
		if not p.is_zombie():               # hundreds of zombies die: no news
			kill_feed.append("%s  [%s]  %s" % [players[killer_id].display_name, cause, p.display_name])
		if GameRules.mode == GameRules.MODE_RACE and players[killer_id].kills == Weapons.RACE.size() - 1:
			kill_feed.append("%s has the LAST GUN!" % players[killer_id].display_name)
	else:
		kill_feed.append(("%s  [Storm]" if cause == "Storm" else "%s died") % p.display_name)
	while kill_feed.size() > 5:
		kill_feed.pop_front()
	_check_race()


## The first kill with the last gun wins the Gun Race. Everything else ends with the time.
func _check_race() -> void:
	if winner_text != "" or GameRules.mode != GameRules.MODE_RACE:
		return
	for id in players:
		if players[id].kills >= GameRules.race_guns():
			_end_match()
			return


func _end_match() -> void:
	if zombies:
		winner_text = zombies.result()
	elif GameRules.is_team_mode():
		if team_scores[0] == team_scores[1]:
			winner_text = "DRAW  %d - %d" % team_scores
		else:
			var w := 0 if team_scores[0] > team_scores[1] else 1
			winner_text = "%s TEAM WINS!\n%d - %d" % [PlayerScript.TEAM_NAMES[w], team_scores[0], team_scores[1]]
	else:
		var best = null
		var equal := false                 # same kills and same deaths: nobody wins
		for id in players:
			var p = players[id]
			if best == null or [p.kills, -p.deaths] > [best.kills, -best.deaths]:
				best = p
				equal = false
			elif p.kills == best.kills and p.deaths == best.deaths:
				equal = true
		if king:
			best = king.best()
		if last:
			best = last.best()
		winner_text = ("%s WINS!" % best.display_name) if best else "MATCH OVER"
		if equal and not king and not last:
			winner_text = "DRAW"
		if last and best:
			winner_text += "\nROUNDS WON: %d" % last.score(best.peer_id)
	_over_t = GameRules.end_screen_time
	bullets.clear()
	rockets.clear()
	grenades.clear()


func _restart_match() -> void:
	winner_text = ""
	team_scores = [0, 0]
	time_left = GameRules.chosen_time()
	kill_feed.clear()
	if zombies:
		zombies.reset()
	if king:
		king.reset()
	if last:
		last.reset()
	if airdrop:
		airdrop.reset()
	if flags:
		flags.reset()
	for id in players:
		players[id].kills = 0
		players[id].deaths = 0
		respawn(players[id])


func _snapshot() -> Dictionary:
	var ps := {}
	for id in players:
		ps[id] = players[id].to_state()
	var bs := []
	for b in bullets:
		bs.append([b["pos"], (b["vel"] as Vector2).normalized(), b["w"]])
	var rs := []
	for r in rockets:
		rs.append([r["pos"], (r["vel"] as Vector2).normalized()])
	var gs := []
	for g in grenades:
		gs.append([g["pos"], g["gas"], g["fuse"]] if g.has("gas") else [g["pos"]])
	var es := []
	for e in explosions:
		es.append([e["pos"], e["id"]])
	var im := []
	for e in impacts:
		im.append([e["pos"], e["id"]])
	var pk := []
	for p in pickups:
		pk.append([p["pos"], p["item"] if p["timer"] <= 0.0 else -1])
	var snap := {"p": ps, "b": bs, "r": rs, "g": gs, "e": es, "i": im, "m": [time_left, team_scores, winner_text, barrels_alive, _over_t]}
	if flags:
		snap["f"] = flags.to_state()
	if zombies:
		snap["z"] = zombies.to_state()
	if king:
		snap["c"] = king.to_state()
	if last:
		snap["l"] = last.to_state()
	if airdrop:
		var drop: Array = airdrop.to_state()
		if not drop.is_empty():
			snap["a"] = drop
	_snap_n += 1
	if _snap_n % 6 == 0:      # these change rarely, so keep packets small
		snap["pk"] = pk
	elif _snap_n % 6 == 3:
		snap["k"] = kill_feed
	return snap


# ---------------------------------------------------------------- client

func _on_state(s: Dictionary) -> void:
	var ps: Dictionary = s["p"]
	var my_id := multiplayer.get_unique_id()
	var trip := Network.round_trip()
	for id in ps:
		if not players.has(id):
			_create_player(id)
		players[id].apply_state(ps[id], id == my_id, trip)
	for id in players.keys():
		if not ps.has(id):
			players[id].queue_free()
			players.erase(id)
	bullets = s["b"]
	rockets = s["r"]
	grenades = s["g"]
	explosions = s["e"]
	impacts = s["i"]
	pickups = s.get("pk", pickups)
	kill_feed = s.get("k", kill_feed)
	if flags and s.has("f"):
		flags.from_state(s["f"])
	if zombies and s.has("z"):
		zombies.from_state(s["z"])
	if king and s.has("c"):
		king.from_state(s["c"])
	if last and s.has("l"):
		last.from_state(s["l"])
	if airdrop:
		airdrop.from_state(s.get("a", []))
	var m: Array = s["m"]
	time_left = m[0]
	team_scores = m[1]
	winner_text = m[2]
	barrels_alive = m[3]
	_over_t = m[4]


# ---------------------------------------------------------------- pickups (visual)

func _update_pickup_nodes() -> void:
	while _pickup_nodes.size() < pickups.size():
		var n := Node2D.new()
		n.z_index = 2
		var glow := Sprite2D.new()
		glow.texture = load("res://assets2d/fx/circle_05.png")
		glow.scale = Vector2(0.28, 0.28)
		glow.modulate = Color(1, 0.9, 0.5, 0.45)
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		glow.material = m
		n.add_child(glow)
		var spr := Sprite2D.new()
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		n.add_child(spr)
		add_child(n)
		_pickup_nodes.append(n)
	var t := Time.get_ticks_msec() / 1000.0
	for i in _pickup_nodes.size():
		var n: Node2D = _pickup_nodes[i]
		if i >= pickups.size():
			n.visible = false
			continue
		var pk = pickups[i]
		var pos: Vector2 = pk["pos"] if pk is Dictionary else pk[0]
		var item: int = pk["item"] if pk is Dictionary else pk[1]
		if pk is Dictionary and pk["timer"] > 0.0:
			item = -1
		n.visible = item >= 0 and on_screen(pos)
		if not n.visible:
			continue
		n.position = pos + Vector2(0, sin(t * 3.0 + i) * 5.0 - 10.0)
		var spr: Sprite2D = n.get_child(1)
		var path: String = "res://assets2d/guns2/health.svg" if item == HEALTH_PICKUP else Weapons.LIST[item]["tex"]
		if spr.texture == null or spr.texture.resource_path != path:
			spr.texture = load(path)
			var wpx: float = 40.0 if item == HEALTH_PICKUP else float(Weapons.LIST[item]["size"].x) * 0.9
			var sc := wpx / spr.texture.get_width()
			spr.scale = Vector2(sc, sc)
		(n.get_child(0) as Sprite2D).modulate.a = 0.35 + 0.2 * sin(t * 4.0 + i)
