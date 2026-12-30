extends CharacterBody2D
## A soldier (2D side view). Physics + rules run on the HOST; clients follow
## the host's snapshots. What you SEE is the rig in `rig` (soldier_rig.gd).

const Weapons := preload("res://scripts/weapons.gd")
const SoldierRig := preload("res://scripts/soldier_rig.gd")

const SPEED := 230.0               # running
const FLY_SPEED := 290.0           # flying, the same in every direction
const RUN_ACCEL := 1700.0          # speeding up / braking on the ground
const AIR_ACCEL := 750.0           # steering while falling
const AIR_DRAG := 260.0            # slowing down in the air when you let go
const GRAVITY := 1000.0            # on the ground, and while an explosion throws you up
const FLOAT_GRAVITY := 430.0       # in the air: you sink slowly when you let go of the stick
const JET_ACCEL := 1250.0          # how quickly the jetpack turns you into the stick's direction
const MAX_FALL := 340.0
const BRAKE_FALL := 230.0          # computer soldiers and zombies use the jetpack when they fall faster
const FLY_TILT := 0.75             # radians the body leans when flying sideways
const FALL_TILT := 0.25
const BODY_MID := Vector2(0, -28)  # the body turns around this point
const SPAWN_PROTECTION := 2.0
const REGEN_DELAY := 4.0
const REGEN_RATE := 12.0
const CROUCH_SPEED := 0.45         # part of the normal running speed
const HEAD_Y := -57.0              # hits above this (relative to hips) are headshots
const TEAM_COLORS := [Color(0.95, 0.3, 0.25), Color(0.3, 0.6, 1.0)]
const TEAM_NAMES := ["RED", "BLUE"]          # only between host and friends: hud.gd shows "your team" and "enemy"
const FFA_COLORS := [Color(1.0, 0.6, 0.2), Color(0.4, 0.85, 0.4), Color(0.7, 0.5, 1.0),
		Color(1.0, 0.85, 0.3), Color(0.35, 0.85, 0.95), Color(1.0, 0.45, 0.7), Color(0.85, 0.85, 0.9), Color(0.6, 0.45, 0.3)]

var peer_id := 0
var display_name := ""
var aim := 0.0
var hp := 100.0
var nitro := 100.0
var slots := [Weapons.M4, Weapons.PISTOL]
var slot := 0
var ammo := [0, 0]
var reloading := 0.0
var fire_cd := 0.0
var melee_cd := 0.0
var grenades := Weapons.GRENADES_PER_LIFE
var gas := Weapons.GAS_PER_LIFE
var gas_t := 0.0                   # host: time until gas can hurt us again
var grenade_cd := 0.0
var kills := 0
var deaths := 0
var alive := true
var respawn_t := 0.0
var jetting := false
var team := -1
var shots := 0
var punches := 0
var protect_t := 0.0
var since_hit := 99.0
var on_floor := false
var crouching := false             # stick pulled down while standing on the ground
var crouch := 0.0                  # 0 standing .. 1 crouched (smooth)
var tilt := 0.0                    # how far the body leans into the flight (radians, + = right)
var last_hit_dir := Vector2.ZERO
var skin := 0                      # which soldier (head + helmet)
var flame := 0                     # colour of the jetpack flame
var level := 0                     # of the real player, 0 = computer player
var bulk := 1.0                    # size of the body
var tint := 0                      # colour in free-for-all
var last_attacker := 0             # who hurt us last, and if it was a headshot
var last_head := false
var on_screen := Callable()        # game.on_screen
var world_light := Callable()      # map.light_at, so soldiers get darker in caves

var rig: Node2D
var _last := {"sw": 0, "gr": 0, "ml": 0, "pk": 0, "rl": 0}
var _target := Vector2.ZERO
var _has_target := false
var _target_age := 0.0             # client: seconds since the last snapshot
var _prev_pos := Vector2.ZERO      # position one physics step ago, for smooth drawing
var _sim_frame := -9
var _history := []                 # client, own soldier: [time, position, velocity] of our prediction


func _ready() -> void:
	add_to_group("players")
	floor_max_angle = deg_to_rad(58)      # walk up natural slopes
	floor_snap_length = 10.0
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = 20
	cap.height = 116
	cs.shape = cap
	cs.position = Vector2(0, -28)
	add_child(cs)
	rig = _make_rig()
	add_child(rig)
	_refill()


func _make_rig() -> Node2D:
	return SoldierRig.new()


func is_zombie() -> bool:
	return peer_id <= -1000


## Height of the top of the body and of the chin, measured from the hips (a brute is bigger).
func top_y() -> float:
	return 32.0 - 120.0 * bulk + Weapons.CROUCH_DROP * crouch


func chin_y() -> float:
	return 32.0 - (32.0 - HEAD_Y) * bulk + Weapons.CROUCH_DROP * crouch


func unlimited_grenades() -> bool:
	return GameRules.unlimited_ammo and peer_id > 0   # bots (negative ids) keep the limit


func weapon() -> int:
	return slots[slot]


## Everybody sees the own team in blue and the enemies in red, whichever team it is for the host.
static func team_color(t: int) -> Color:
	return TEAM_COLORS[t if SoldierRig.my_team < 0 else int(t == SoldierRig.my_team)]


func player_color() -> Color:
	if team >= 0 and GameRules.mode != GameRules.MODE_ZOMBIES:
		return team_color(team)
	return FFA_COLORS[tint % FFA_COLORS.size()]


func _refill() -> void:
	nitro = GameRules.max_nitro
	slots = [Weapons.MATCH_GUNS.pick_random(), Weapons.PISTOL]
	slot = 0
	if GameRules.mode == GameRules.MODE_RACE:
		slots = race_guns()
	ammo = [Weapons.LIST[slots[0]]["mag"], Weapons.LIST[slots[1]]["mag"]]
	reloading = 0.0
	grenades = Weapons.GRENADES_PER_LIFE
	gas = Weapons.GAS_PER_LIFE


## Gun Race: the gun you have now and, in the second box, the one you get next.
func race_guns() -> Array:
	var last := Weapons.RACE.size() - 1
	return [Weapons.RACE[mini(kills, last)], Weapons.RACE[mini(kills + 1, last)]]


func next_race_gun() -> void:
	slots = race_guns()
	give_weapon(slots[0])


func aim_dir() -> Vector2:
	return Vector2.from_angle(aim)


func shoulder() -> Vector2:
	return body_point(Weapons.SHOULDER + Vector2(0, Weapons.CROUCH_DROP * crouch))


## A place on the body (measured on a standing soldier) in the world, and back again.
func body_point(local: Vector2) -> Vector2:
	return global_position + BODY_MID + (local - BODY_MID).rotated(tilt)


func to_body(world: Vector2) -> Vector2:
	return (world - global_position - BODY_MID).rotated(-tilt) + BODY_MID


## The body leans the way it flies: upright going straight up,
## far over going sideways.
func _lean(delta: float) -> void:
	var want := 0.0
	if not on_floor:
		want = clampf(velocity.x / FLY_SPEED, -1.0, 1.0) * (FLY_TILT if jetting else FALL_TILT)
	tilt = lerpf(tilt, want, 1.0 - exp(-11.0 * delta))


func muzzle_pos() -> Vector2:
	return shoulder() + aim_dir() * Weapons.muzzle_length(weapon())


func give_weapon(w: int) -> void:
	slots[slot] = w
	ammo[slot] = Weapons.LIST[w]["mag"]
	reloading = 0.0
	fire_cd = 0.3


# ---------------------------------------------------------------- host side

func _pressed(inp: Dictionary, key: String) -> bool:
	var v := int(inp.get(key, _last[key]))
	var p: bool = v != _last[key]
	_last[key] = v
	return p


func simulate(delta: float, inp: Dictionary, game) -> void:
	var switch_pressed := _pressed(inp, "sw")
	var grenade_pressed := _pressed(inp, "gr")
	var melee_pressed := _pressed(inp, "ml")
	var pick_pressed := _pressed(inp, "pk")
	var reload_pressed := _pressed(inp, "rl")

	protect_t = maxf(0.0, protect_t - delta)
	if not alive:
		respawn_t -= delta
		if respawn_t <= 0.0:
			game.respawn(self)
		return

	# health regenerates when you stay out of damage for a while
	since_hit += delta
	if since_hit > REGEN_DELAY and hp < 100.0:
		hp = minf(100.0, hp + REGEN_RATE * delta)

	var move: Vector2 = inp.get("move", Vector2.ZERO)
	aim = float(inp.get("aim", aim))
	_run(delta, move)

	if switch_pressed and GameRules.mode != GameRules.MODE_RACE:
		slot = 1 - slot
		reloading = 0.0
		fire_cd = maxf(fire_cd, 0.25)
	if pick_pressed:
		game.try_pickup(self)

	grenade_cd -= delta
	var kind := int(inp.get("nt", Weapons.FRAG))
	if grenade_pressed and ((gas if kind == Weapons.GAS else grenades) > 0 or unlimited_grenades()) and grenade_cd <= 0.0:
		if not unlimited_grenades():
			if kind == Weapons.GAS:
				gas -= 1
			else:
				grenades -= 1
		grenade_cd = Weapons.GRENADE_COOLDOWN
		game.throw_grenade(self, kind)

	melee_cd -= delta
	if melee_pressed and melee_cd <= 0.0:
		melee_cd = Weapons.MELEE_COOLDOWN
		punches += 1
		game.melee(self)

	var w: Dictionary = Weapons.LIST[weapon()]
	fire_cd -= delta
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			ammo[slot] = w["mag"]
	elif not GameRules.unlimited_ammo and ammo[slot] < w["mag"] and (reload_pressed or ammo[slot] <= 0):
		reloading = w["reload"]
	if inp.get("shoot", false) and fire_cd <= 0.0 and reloading <= 0.0:
		if GameRules.unlimited_ammo or ammo[slot] > 0:
			fire_cd = w["interval"]
			if not GameRules.unlimited_ammo:
				ammo[slot] -= 1
				if ammo[slot] <= 0:
					reloading = w["reload"]
			shots += 1
			game.fire_weapon(self, weapon())


## One physics step of movement. The host runs it for everybody; a client also runs it
## for its own soldier, so your soldier reacts at once.
func _run(delta: float, move: Vector2) -> void:
	_prev_pos = global_position
	_sim_frame = Engine.get_physics_frames()
	move = move.limit_length(1.0)
	# JETPACK: left stick pushed up, at any angle (or W / Space). You fly exactly where it points.
	jetting = move.y < (-0.3 if on_floor else -0.04) and (GameRules.unlimited_nitro or nitro > 0.0)
	if jetting:
		var way := move if move.y < -0.06 else Vector2(move.x, 0.0)      # straight to the side: no height lost or won
		var want := way.normalized() * FLY_SPEED * minf(1.0, move.length() * 1.25)
		velocity = velocity.move_toward(want, JET_ACCEL * delta)
		if not GameRules.unlimited_nitro:
			nitro = maxf(0.0, nitro - GameRules.nitro_drain * delta)
	else:
		velocity.y += (GRAVITY if on_floor or velocity.y < -FLY_SPEED else FLOAT_GRAVITY) * delta
		if not GameRules.unlimited_nitro:
			nitro = minf(GameRules.max_nitro, nitro + GameRules.nitro_regen * delta)
	crouching = on_floor and move.y > 0.5
	crouch = move_toward(crouch, float(crouching), delta * 8.0)
	if not jetting:
		_steer(move.x * (CROUCH_SPEED if crouching else 1.0), delta)
	velocity.y = minf(velocity.y, MAX_FALL)
	move_and_slide()
	on_floor = is_on_floor()
	_lean(delta)


## Where the soldier is drawn: between the last two physics steps, so movement is even.
func shown_pos() -> Vector2:
	if Engine.get_physics_frames() - _sim_frame > 1:
		return global_position
	return _prev_pos.lerp(global_position, Engine.get_physics_interpolation_fraction())


## Running and falling: speed builds up and fades out, so movement and explosions have weight.
func _steer(x: float, delta: float) -> void:
	var want := x * SPEED
	var rate := RUN_ACCEL if on_floor else AIR_ACCEL
	if absf(x) < 0.1 and not on_floor:
		rate = AIR_DRAG
	elif want * velocity.x < 0.0:
		rate *= 1.5                                    # turning round is quicker
	elif absf(velocity.x) > absf(want) + 20.0:
		rate = 1500.0 if on_floor else 500.0           # being thrown by an explosion
	velocity.x = move_toward(velocity.x, want, rate * delta)


func reset_for_spawn(at: Vector2) -> void:
	global_position = at
	_prev_pos = at
	velocity = Vector2.ZERO
	tilt = 0.0
	crouching = false
	crouch = 0.0
	hp = 100.0
	_refill()
	alive = true
	protect_t = SPAWN_PROTECTION
	since_hit = 99.0


func to_state() -> Array:
	return [global_position, aim, int(hp), nitro, ammo[slot], kills, deaths, display_name,
			alive, reloading > 0.0, jetting, slots, slot, grenades, shots, team, protect_t,
			velocity, punches, on_floor, last_hit_dir, skin, tint, last_attacker, last_head, respawn_t, crouching, gas, flame + level * 10]


# ---------------------------------------------------------------- client side

## Client, own soldier: move right away instead of waiting for the host's answer.
func predict(delta: float, inp: Dictionary) -> void:
	aim = inp["aim"]
	_run(delta, inp["move"])
	_history.append([Time.get_ticks_msec(), global_position, velocity])
	if _history.size() > 60:
		_history.pop_front()


## The host decides where we really are. Its news is one round trip old, so compare it with
## where we were then, and slide the difference in gently.
func _correct(pos: Vector2, vel: Vector2, round_trip: float) -> void:
	var then := Time.get_ticks_msec() - round_trip
	var best: Array = _history[0]
	for h in _history:
		if absf(h[0] - then) < absf(best[0] - then):
			best = h
	var off: Vector2 = pos - best[1]
	if off.length() > 220.0:
		global_position = pos
		_prev_pos = pos
		velocity = vel
		_history.clear()
		return
	var fix := off * 0.2
	var fix_v: Vector2 = (vel - best[2]) * 0.2
	global_position += fix
	_prev_pos += fix
	velocity += fix_v
	for h in _history:
		h[1] += fix
		h[2] += fix_v


func apply_state(a: Array, mine := false, round_trip := 0.0) -> void:
	var pos: Vector2 = a[0]
	var back_alive: bool = a[8] and not alive
	var predicted: bool = mine and a[8] and not back_alive and not _history.is_empty()
	if predicted:
		_correct(pos, a[17], round_trip)
	else:
		_history.clear()
		if not _has_target or back_alive or pos.distance_to(global_position) > 300.0:
			global_position = pos
			_prev_pos = pos
		aim = a[1]
		jetting = a[10]
		velocity = a[17]
		on_floor = a[19]
		crouching = a[26]
	_target = pos
	_target_age = 0.0
	_has_target = true
	hp = a[2]
	nitro = a[3]
	kills = a[5]
	deaths = a[6]
	display_name = a[7]
	alive = a[8]
	reloading = 1.0 if a[9] else 0.0
	slots = a[11]
	slot = a[12]
	ammo[slot] = a[4]
	grenades = a[13]
	shots = a[14]
	team = a[15]
	protect_t = a[16]
	punches = a[18]
	last_hit_dir = a[20]
	skin = a[21]
	tint = a[22]
	last_attacker = a[23]
	last_head = a[24]
	respawn_t = a[25]
	gas = a[27]
	if a.size() > 28:                       # hosts before 7.1 do not send it
		flame = clampi(a[28] % 10, 0, SoldierRig.FLAME_NAMES.size() - 1)
		level = a[28] / 10


func _process(delta: float) -> void:
	if not Network.is_host and _has_target and _history.is_empty():
		_target_age += delta
		if alive and _target_age < 0.15:        # keep moving between two snapshots
			_target += velocity * delta
		global_position = global_position.lerp(_target, minf(1.0, 18.0 * delta))
		crouch = move_toward(crouch, float(crouching), delta * 8.0)
		_lean(delta)
	rig.position = (shown_pos() - global_position) if is_inside_tree() else Vector2.ZERO
	rig.visible = not on_screen.is_valid() or on_screen.call(global_position)
	if rig.visible:
		rig.update_from(self, delta)
