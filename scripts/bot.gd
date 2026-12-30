extends RefCounted
## AI "brain" for one bot (host only). Returns the same input a player sends:
## {move, aim, shoot, sw, gr, ml, pk}. Bots fight, strafe, fly with the
## jetpack, pick up better weapons, punch at close range and throw grenades.

const Weapons := preload("res://scripts/weapons.gd")

# Difficulty tables: [Easy, Normal, Hard]
const DAMAGE_MULT := [0.4, 0.68, 1.0]        # how much of the weapon's damage a bot deals
const AIM_ERROR := [0.24, 0.12, 0.035]        # aim wobble (radians)
const REACTION := [1.0, 0.65, 0.18]           # seconds before it fires at someone it just saw
const TURN_SPEED := [3.0, 5.0, 12.0]          # how fast it can turn its aim
const LEAD := [0.0, 0.5, 1.0]                 # how well it predicts a moving target
const MAX_RANGE := [560.0, 680.0, 3000.0]     # Easy/Normal don't shoot from off-screen
const BURST := [0.5, 0.8, 0.0]                # seconds of firing, then a pause (0 = never pauses)
const BURST_PAUSE := [0.9, 0.6, 0.0]
const GRENADE_CHANCE := [0.1, 0.2, 0.45]
const PREFERRED_RANGE := [260.0, 300.0, 420.0, 160.0, 700.0, 500.0, 320.0, 440.0, 320.0, 420.0, 130.0]   # per weapon id
const WEAPON_RANK := [0, 1, 3, 2, 3, 4, 2, 4, 2, 4, 2]
const NAMES := ["Viper", "Hawk", "Blaze", "Ghost", "Rex", "Nova", "Bolt", "Shadow", "Falcon", "Cobra"]

var id := 0
var display_name := ""

var _target_id := 0
var _retarget_t := 0.0
var _see_t := 0.0
var _burst_t := 0.0
var _aim := 0.0
var _aim_err := 0.0
var _err_t := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _wander := Vector2.ZERO
var _stuck_t := 0.0
var _hover_t := 0.0
var _path := PackedVector2Array()
var _path_t := 0.0
var _still_pos := Vector2.ZERO
var _still_t := 0.0
var _free_t := 0.0
var _free_dir := Vector2.ZERO
var _path_goal := Vector2.ZERO
var _vel_x := 0.0
var _nt := 0                         # which grenade it throws: 1 = gas
var _c := {"sw": 0, "gr": 0, "ml": 0, "pk": 0}
var _gr_t := 2.0
var _sw_t := 0.0
var _pk_t := 0.0


var _look_t := randf() * 0.066
var _sees := false


func _init(bot_id: int, bot_name: String) -> void:
	id = bot_id
	display_name = bot_name
	_strafe = 1.0 if randf() < 0.5 else -1.0


func think(delta: float, me, game) -> Dictionary:
	var diff := clampi(GameRules.bot_difficulty, 0, 2)
	var inp := {"move": Vector2.ZERO, "aim": _aim, "shoot": false, "sw": _c["sw"], "gr": _c["gr"], "ml": _c["ml"], "pk": _c["pk"]}
	if not me.alive:
		_target_id = 0
		_see_t = 0.0
		_wander = Vector2.ZERO
		return inp

	var pos: Vector2 = me.global_position
	var eye: Vector2 = me.shoulder()
	_vel_x = me.velocity.x
	var move := Vector2.ZERO
	var up := false
	var shoot := false

	_err_t -= delta
	if _err_t <= 0.0:
		_err_t = randf_range(0.3, 0.8)
		_aim_err = randf_range(-1.0, 1.0) * AIM_ERROR[diff]

	_retarget_t -= delta
	var target = game.players.get(_target_id)
	if _retarget_t <= 0.0 or target == null or not target.alive:
		_retarget_t = 0.5
		target = _pick_target(me, game, eye)
		var new_id: int = target.peer_id if target else 0
		if new_id != _target_id and diff < 2:
			_see_t = 0.0   # needs time to react to a new target
		_target_id = new_id

	# use the better of our two guns
	_sw_t -= delta
	if _sw_t <= 0.0 and WEAPON_RANK[me.slots[1 - me.slot]] > WEAPON_RANK[me.weapon()]:
		_c["sw"] += 1
		_sw_t = 1.0

	# grab a better weapon when standing on one
	_pk_t -= delta
	if _pk_t <= 0.0:
		_pk_t = 0.4
		var pk_i := _nearest_pickup(me, game, 90.0)
		if pk_i >= 0:
			var item: int = game.pickups[pk_i]["item"]
			if item != game.HEALTH_PICKUP and WEAPON_RANK[item] > WEAPON_RANK[me.weapon()]:
				_c["pk"] += 1

	# Capture the Flag / King of the Sky: go for a flag or the island (or out of the storm), and shoot at whoever is in the way
	var goal: Vector2 = game.flags.bot_goal(me) if game.flags else (game.king.bot_goal(me) if game.king else (game.last.bot_goal(me) if game.last else Vector2.INF))

	if game.airdrop:                      # the box from the sky
		goal = game.airdrop.bot_goal(me)

	if target:
		var tpos: Vector2 = target.global_position
		var dist: float = pos.distance_to(tpos)
		_look_t -= delta
		if _look_t <= 0.0:                  # looking for a clear line is slow: 15 times a second is enough
			_look_t = 0.066
			_sees = game.line_clear(eye, target.shoulder())
		var visible := _sees
		var dx: float = tpos.x - pos.x
		var desired: float = PREFERRED_RANGE[me.weapon()]
		var step := Vector2.ZERO
		if not visible and goal == Vector2.INF:
			step = _follow(delta, pos, tpos, game.map)      # walk / fly around the rocks
		if step != Vector2.ZERO:
			move.x = step.x
			up = _climb(me, pos, step)
		elif not visible or absf(dx) > desired + 120.0:
			move.x = signf(dx)
		elif absf(dx) < desired * 0.45:
			move.x = -signf(dx)
		else:
			_strafe_t -= delta
			if _strafe_t <= 0.0:
				_strafe = -_strafe
				_strafe_t = randf_range(0.6, 1.6)
			move.x = _strafe
		if step == Vector2.ZERO and tpos.y < pos.y - 70.0:
			up = true
		_hover_t -= delta
		if visible and _hover_t <= 0.0:
			_hover_t = randf_range(1.5, 3.5)
		if visible and _hover_t < 0.5:
			up = true

		var w: Dictionary = Weapons.LIST[me.weapon()]
		var lead: Vector2 = target.shoulder() + target.velocity * (dist / float(w["speed"])) * LEAD[diff]
		var want := (lead - eye).angle() + _aim_err
		_aim = rotate_toward(_aim, want, TURN_SPEED[diff] * delta)
		_see_t = _see_t + delta if visible else 0.0
		var reach := minf(float(w["speed"]) * float(w["life"]), MAX_RANGE[diff])
		if visible and _see_t > REACTION[diff] and dist < reach and absf(angle_difference(_aim, want)) < 0.3:
			_burst_t += delta
			if _burst_t > BURST[diff] + BURST_PAUSE[diff]:
				_burst_t = 0.0
			shoot = BURST[diff] <= 0.0 or _burst_t <= BURST[diff]
		if dist < 65.0 and absf(tpos.y - pos.y) < 60.0:
			_c["ml"] += 1
		_gr_t -= delta
		if _gr_t <= 0.0:
			_gr_t = 1.0
			if me.grenades > 0 and visible and dist > 200.0 and dist < 560.0 and randf() < GRENADE_CHANCE[diff]:
				_nt = 1 if me.gas > 0 and dist > 280.0 and dist < 480.0 and randf() < 0.4 else 0
				_c["gr"] += 1
				_gr_t = randf_range(4.0, 8.0)
	elif goal == Vector2.INF:
		var pk_far := _nearest_pickup(me, game, 2000.0)
		if _wander == Vector2.ZERO or pos.distance_to(_wander) < 80.0:
			_wander = game.pickups[pk_far]["pos"] if pk_far >= 0 and randf() < 0.6 else game.map.spawns_all.pick_random()
		var step := _follow(delta, pos, _wander, game.map)
		if step == Vector2.ZERO:
			_wander = Vector2.ZERO
		move.x = step.x
		up = _climb(me, pos, step)
		_aim = rotate_toward(_aim, 0.0 if move.x >= 0.0 else PI, 3.0 * delta)

	if goal != Vector2.INF:
		var step := _follow(delta, pos, goal, game.map)
		move.x = step.x if step != Vector2.ZERO else clampf((goal.x - pos.x) / 24.0, -1.0, 1.0)
		up = _climb(me, pos, step) if step != Vector2.ZERO else goal.y < pos.y - 40.0
		if target == null:
			_aim = rotate_toward(_aim, 0.0 if move.x >= 0.0 else PI, 3.0 * delta)
	if me.velocity.y > me.BRAKE_FALL:
		up = true
	if move.x != 0.0 and absf(me.velocity.x) < 10.0 and me.is_on_floor():
		_stuck_t += delta
	else:
		_stuck_t = 0.0
	if _stuck_t > 0.25:
		up = true
	if me.is_on_ceiling():
		up = false
		if move.x == 0.0:
			move.x = _strafe
	if pos.y < 60.0:
		up = false
	if up:
		move.y = -1.0
	# wedged somewhere for 2 seconds without fighting: hop away in a random direction
	_still_t += delta
	if shoot or pos.distance_to(_still_pos) > 30.0:
		_still_pos = pos
		_still_t = 0.0
	if _still_t > 2.0:
		_still_t = 0.0
		_free_t = randf_range(0.4, 0.8)
		_free_dir = Vector2(1.0 if randf() < 0.5 else -1.0, -1.0 if randf() < 0.7 else 0.0)
		_wander = Vector2.ZERO
	if _free_t > 0.0:
		_free_t -= delta
		move = _free_dir
	inp["move"] = move
	inp["aim"] = _aim
	inp["shoot"] = shoot
	for g in game.grenades:               # do not stay in the gas
		var away: float = pos.x - g["pos"].x
		if g.has("gas") and g["fuse"] < 0.0 and absf(away) < 230.0 and absf(pos.y - g["pos"].y) < 230.0:
			inp["move"] = Vector2(1.0 if away >= 0.0 else -1.0, -0.7 if me.is_on_wall() else move.y)
	inp["nt"] = _nt
	for k in _c:
		inp[k] = _c[k]
	return inp


## Next move along the route to `goal`: x = left/right, y = height to reach (zero = no route).
func _follow(delta: float, pos: Vector2, goal: Vector2, map) -> Vector2:
	_path_t -= delta
	if _path_t <= 0.0 or _path_goal.distance_to(goal) > 250.0:
		_path_t = randf_range(0.5, 0.8)
		_path_goal = goal
		_path = map.find_path(pos, goal)
	if _path.size() < 2:
		return Vector2.ZERO
	var near := 0
	for i in _path.size():
		if pos.distance_squared_to(_path[i]) < pos.distance_squared_to(_path[near]):
			near = i
	var wp := _path[mini(near + 2, _path.size() - 1)]
	var dx := wp.x - pos.x - _vel_x * 0.1      # brake early: soldiers have momentum
	return Vector2(clampf(dx / 24.0, -1.0, 1.0) if absf(dx) > 3.0 else 0.0, wp.y)


func _climb(me, pos: Vector2, step: Vector2) -> bool:
	return step != Vector2.ZERO and pos.y + me.velocity.y * 0.12 > step.y + 22.0


func _nearest_pickup(me, game, max_d: float) -> int:
	var best := -1
	var bd := max_d
	for i in game.pickups.size():
		var pk = game.pickups[i]
		if pk["timer"] > 0.0:
			continue
		var d: float = pk["pos"].distance_to(me.global_position + Vector2(0, -20))
		if d < bd:
			bd = d
			best = i
	return best


func _pick_target(me, game, eye: Vector2):
	var best = null
	var best_score := INF
	for pid in game.players:
		var p = game.players[pid]
		if p == me or not p.alive or game._same_team(me.peer_id, pid):
			continue
		var score: float = me.global_position.distance_to(p.global_position)
		if game.line_clear(eye, p.shoulder()):
			score *= 0.4
		if game.flags and game.flags.carries(pid):      # stop the flag thief first
			score *= 0.4
		if score < best_score:
			best_score = score
			best = p
	return best
