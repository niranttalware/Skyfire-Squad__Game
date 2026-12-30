extends "res://scripts/player.gd"
## One zombie. It moves like a soldier (same physics, broken jetpack) but thinks for itself on the HOST:
## it walks and flies to the nearest soldier and claws; spitters throw acid from a distance.

const ZombieRig := preload("res://scripts/zombie_rig.gd")
const BotScript := preload("res://scripts/bot.gd")

enum { WALKER, RUNNER, SPITTER, BRUTE }
const NAMES := ["ZOMBIE", "RUNNER", "SPITTER", "BRUTE"]
const HEALTH := [55.0, 35.0, 45.0, 260.0]
const PACE := [0.55, 0.72, 0.55, 0.5]          # part of a soldier's speed
const CLAWS := [20, 14, 12, 40]                # damage of one hit (less on Easy and Normal, like bots)
const CLAW_REACH := 66.0
const CLAW_TIME := 0.95                        # seconds between two hits
const WINDUP := 0.25                           # you can still get away while the arms swing
const SPIT_RANGE := 520.0
const SPIT_TIME := 2.2

var kind := WALKER
var max_hp := 55.0
var lost_t := 0.0                              # how long it has been far from everybody
var _brain := BotScript.new(0, "")             # only used to find the way
var _prey = null
var _prey_t := 0.0
var _sees := false
var _look_t := randf() * 0.15
var _claw_t := 0.0
var _swing_t := 0.0
var _spit_t := randf_range(0.5, 2.0)
var _stuck_t := 0.0
var _hop_t := 0.0
var _hop := Vector2.ZERO
var _still_t := 0.0
var _still_at := Vector2.ZERO
var _side := 1.0 if randf() < 0.5 else -1.0


func _make_rig() -> Node2D:
	return ZombieRig.new()


func _refill() -> void:
	slots = [Weapons.ACID, Weapons.ACID]
	ammo = [1, 1]


func set_kind(k: int, strength := 1.0) -> void:
	kind = k
	skin = k
	tint = -1
	team = 1
	display_name = NAMES[k]
	bulk = 1.35 if k == BRUTE else 1.0
	max_hp = HEALTH[k] * strength
	hp = max_hp


# ---------------------------------------------------------------- host side

func simulate(delta: float, _inp: Dictionary, game) -> void:
	if not alive:
		respawn_t -= delta
		return
	nitro = 100.0
	var mid := global_position + BODY_MID
	_prey_t -= delta
	if _prey_t <= 0.0 or not is_instance_valid(_prey) or not _prey.alive:
		_prey_t = 0.6
		_prey = game.zombies.nearest_human(mid)
	if _prey == null:
		_run(delta, Vector2.ZERO)
		return
	var to: Vector2 = _prey.global_position + BODY_MID - mid
	var dist := to.length()
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = 0.15
		_sees = dist < 900.0 and game.line_clear(mid, mid + to)

	var move := Vector2.ZERO
	if _sees and dist < 440.0:
		move = to / maxf(dist, 1.0)
		if kind == SPITTER:
			move = -move if dist < 230.0 else Vector2(_side * 0.6, move.y)
		if to.y > -40.0 and kind != SPITTER or move.y > 0.0:
			move = Vector2(signf(move.x) if absf(to.x) > 12.0 else 0.0, 0.0)      # it is not above us: just walk
	else:
		_brain._vel_x = velocity.x
		var step: Vector2 = _brain._follow(delta, global_position, _prey.global_position, game.map)
		if step != Vector2.ZERO:
			move = Vector2(step.x, -1.0 if _brain._climb(self, global_position, step) else 0.0)
		else:
			move = Vector2(signf(to.x), -1.0 if to.y < -60.0 else 0.0)
	move.x += game.zombies.elbow_room(self)
	if velocity.y > BRAKE_FALL:
		move.y = -1.0
	_stuck_t = _stuck_t + delta if absf(move.x) > 0.1 and absf(velocity.x) < 10.0 and on_floor else 0.0
	if _stuck_t > 0.25:
		move.y = -1.0
	_still_t += delta
	if dist < 130.0 or global_position.distance_to(_still_at) > 30.0:
		_still_at = global_position
		_still_t = 0.0
	if _still_t > 1.6:                           # wedged: hop away
		_still_t = 0.0
		_side = -_side
		_hop_t = randf_range(0.4, 0.8)
		_hop = Vector2(1.0 if randf() < 0.5 else -1.0, -1.0 if randf() < 0.7 else 0.0)
	if _hop_t > 0.0:
		_hop_t -= delta
		move = _hop
	if is_on_ceiling():
		move = Vector2(_side, 0.0)
	move = move.limit_length(1.0) * PACE[kind]
	if move.y < 0.0:
		move.y = minf(move.y, -0.34)             # enough to leave the ground
	_run(delta, move)

	var face := to.angle() if _sees else (0.0 if move.x > 0.0 else PI if move.x < 0.0 else aim)
	aim = rotate_toward(aim, face, 7.0 * delta)
	_attack(delta, dist, game)


func _attack(delta: float, dist: float, game) -> void:
	_claw_t -= delta
	_spit_t -= delta
	var reach := CLAW_REACH * bulk
	if _swing_t > 0.0:
		_swing_t -= delta
		if _swing_t <= 0.0 and dist < reach + 14.0:
			var push := Vector2(signf(cos(aim)), 0.0)
			_prey.last_hit_dir = push
			if _prey.protect_t <= 0.0:
				_prey.velocity += push * 160.0 * bulk + Vector2(0, -60)
			game.damage(_prey, CLAWS[kind], peer_id, "Claws")
	elif _claw_t <= 0.0 and dist < reach and _sees:
		_claw_t = CLAW_TIME
		_swing_t = WINDUP
		punches += 1
	elif kind == SPITTER and _spit_t <= 0.0 and _sees and dist < SPIT_RANGE:
		_spit_t = SPIT_TIME * randf_range(0.85, 1.25)
		aim = (_prey.shoulder() + _prey.velocity * 0.25 - shoulder()).angle()
		shots += 1
		game.fire_weapon(self, Weapons.ACID)


# ---------------------------------------------------------------- network: much less than for a soldier

func to_state() -> Array:
	return [global_position, snappedf(aim, 0.01), int(ceilf(hp)), velocity, int(alive) | int(jetting) << 1 | int(on_floor) << 2 | int(last_head) << 3,
			kind, shots, punches, last_attacker, last_hit_dir, int(max_hp)]


func apply_state(a: Array, _mine := false, _round_trip := 0.0) -> void:
	if display_name == "":
		set_kind(a[5])
	var pos: Vector2 = a[0]
	if not _has_target or pos.distance_to(global_position) > 300.0:
		global_position = pos
		_prev_pos = pos
	_target = pos
	_target_age = 0.0
	_has_target = true
	aim = a[1]
	hp = a[2]
	velocity = a[3]
	alive = a[4] & 1 == 1
	jetting = a[4] & 2 == 2
	on_floor = a[4] & 4 == 4
	last_head = a[4] & 8 == 8
	shots = a[6]
	punches = a[7]
	last_attacker = a[8]
	last_hit_dir = a[9]
	max_hp = a[10]
