extends Node2D
## Visual + audio effects, run on every screen from the game state:
## bullet tracers, rockets with smoke trails, grenades, animated explosions,
## wall sparks, blood on hits, body parts flying on death, jetpack smoke, sounds.

const Weapons := preload("res://scripts/weapons.gd")

var game
var _gibs := []               # {node, vel, spin, life}
var _seen_events := {}        # event id -> true (explosions/impacts already shown)
var _last := {}               # player id -> {hp, alive, shots, punches}
var _explosion_frames: Array[Texture2D] = []
var _sounds := {}
var _audio_pool := []
var _audio_i := 0
var _smoke_t := 0.0
var _grenade_tex: Texture2D
var _gas_tex: Texture2D
var _gas: Node2D              # gas clouds
var _clouds := {}             # gas id -> {at, puffs}
var _flames: Node2D           # flamethrower fire, drawn with glow
var _flame_tex: Texture2D = preload("res://assets2d/fx/fire_01.png")
var _add_mat: CanvasItemMaterial
# kept in memory: loading a picture in the middle of a fight makes the game stutter
const PUFF := preload("res://assets2d/fx/smoke/white/whitePuff00.png")
const SPARK := preload("res://assets2d/fx/spark_05.png")
const GLOW := preload("res://assets2d/fx/circle_05.png")
const BLOOD := Color(0.7, 0.02, 0.02)
const SLIME := Color(0.35, 0.6, 0.12)
var _keep := []
var _jets := {}               # player id -> looping jetpack sound
var _steps := {}              # player id -> distance walked since the last footstep
var _numbers := []            # damage numbers {pos, text, col, t}
var _air: CPUParticles2D      # leaves, snow, dust, embers around the camera
var bleeds := 0               # how often blood was shown
var _streak := 0
var _streak_t := 0.0
var _life_kills := 0


func _ready() -> void:
	z_index = 5
	for w in Weapons.LIST:
		_keep.append(load(w["tex"]))
	_keep.append(load("res://assets2d/guns2/health.svg"))
	if game.zombies:
		for i in 4:
			_keep.append(load("res://assets2d/soldier2/zhead%d.svg" % i))
			_keep.append(load("res://assets2d/soldier2/zarm%d.svg" % i))
	for i in 4:
		for part in ["head", "hat"]:
			_keep.append(load("res://assets2d/soldier2/%s%d.svg" % [part, i]))
	for i in 9:
		_explosion_frames.append(load("res://assets2d/fx/explosion/explosion0%d.png" % i))
	for s in ["rifle", "pistol", "shotgun", "cg1", "explode", "explodemini", "hit", "headshot", "kill", "streak",
			"pickup", "swap", "step", "whoosh", "heal", "jet", "wind"]:
		_sounds[s] = load("res://assets2d/sfx/%s.wav" % s)
	for s in ["jet", "wind"]:
		var w: AudioStreamWAV = _sounds[s]
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = int(w.get_length() * w.mix_rate)
	for i in 20:
		var a := AudioStreamPlayer2D.new()
		a.max_distance = 2600.0
		a.bus = "Sound"
		add_child(a)
		_audio_pool.append(a)
	_grenade_tex = load("res://assets2d/guns2/grenade.svg")
	_gas_tex = load(Weapons.NADE_TEX[Weapons.GAS])
	_gas = Node2D.new()
	_gas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_gas.draw.connect(_draw_gas)
	add_child(_gas)
	_add_mat = CanvasItemMaterial.new()
	_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_flames = Node2D.new()
	_flames.material = _add_mat
	_flames.draw.connect(_draw_flames)
	add_child(_flames)
	var wind := AudioStreamPlayer.new()
	wind.stream = _sounds["wind"]
	wind.volume_db = -20.0
	wind.bus = "Sound"
	wind.autoplay = true
	add_child(wind)
	_make_air()


## Something always moves in the air: leaves, spores, snow, dust or embers.
func _make_air() -> void:
	var style: Array = [[Color(0.75, 0.8, 0.35, 0.8), 26, Vector2(-40, 45), 3.5], [Color(0.4, 1.0, 0.85, 0.5), 34, Vector2(5, -14), 2.5],
		[Color(1, 1, 1, 0.85), 130, Vector2(-70, 130), 3.2], [Color(1.0, 0.85, 0.6, 0.35), 60, Vector2(-190, 12), 3.0], [Color(1.0, 0.6, 0.25, 0.7), 32, Vector2(20, -50), 2.4],
		[Color(1.0, 0.45, 0.15, 0.8), 60, Vector2(25, -75), 2.8], [Color(1.0, 0.72, 0.84, 0.85), 44, Vector2(-55, 40), 3.6], [Color(0.7, 0.55, 1.0, 0.4), 26, Vector2(-14, 16), 2.2]][game.map.index]
	_air = CPUParticles2D.new()
	_air.amount = style[1]
	_air.lifetime = 9.0
	_air.preprocess = 9.0
	_air.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_air.emission_rect_extents = Vector2(1300, 800)
	_air.gravity = Vector2.ZERO
	_air.direction = style[2].normalized()
	_air.spread = 25.0
	_air.initial_velocity_min = style[2].length() * 0.6
	_air.initial_velocity_max = style[2].length() * 1.4
	_air.scale_amount_min = style[3] * 0.5
	_air.scale_amount_max = style[3] * 1.4
	_air.angular_velocity_min = -120.0
	_air.angular_velocity_max = 120.0
	_air.color = style[0]
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	fade.offsets = PackedFloat32Array([0.0, 0.15, 0.8, 1.0])
	_air.color_ramp = fade
	add_child(_air)


func play(sound: String, pos: Vector2, pitch := 1.0, vol := 0.0) -> void:
	if not _sounds.has(sound):
		return
	var a: AudioStreamPlayer2D = _audio_pool[_audio_i]
	_audio_i = (_audio_i + 1) % _audio_pool.size()
	a.stream = _sounds[sound]
	a.global_position = pos
	a.pitch_scale = pitch * randf_range(0.95, 1.05)
	a.volume_db = vol
	a.play()


func _process(delta: float) -> void:
	_watch_players(delta)
	_watch_events()
	_update_gibs(delta)
	_air.position = game.camera.get_screen_center_position()
	_streak_t -= delta
	for n in _numbers:
		n["t"] -= delta
		n["pos"] += Vector2(0, -55.0 * delta)
	_numbers = _numbers.filter(func(n): return n["t"] > 0.0)
	_smoke_t -= delta
	if _smoke_t <= 0.0:
		_smoke_t = 0.06
		for id in game.players:
			var p = game.players[id]
			if p.alive and p.jetting:
				_puff(p.body_point(Vector2(-17.0 * signf(cos(p.aim)), 4)), Color(0.85, 0.85, 0.85, 0.5), 0.07, Vector2(0, 90).rotated(p.tilt))
		for r in game.rockets:
			var rp: Vector2 = r["pos"] if r is Dictionary else r[0]
			_puff(rp, Color(0.8, 0.8, 0.8, 0.7), 0.06, Vector2.ZERO)
	queue_redraw()
	_flames.queue_redraw()
	_watch_gas()
	_gas.queue_redraw()


# ---------------------------------------------------------------- state watching

func _watch_jet(id: int, p) -> void:
	if not _jets.has(id):
		var a := AudioStreamPlayer2D.new()
		a.stream = _sounds["jet"]
		a.max_distance = 1500.0
		a.bus = "Sound"
		a.volume_db = -13.0
		add_child(a)
		_jets[id] = a
	var j: AudioStreamPlayer2D = _jets[id]
	j.global_position = p.global_position
	var on: bool = p.jetting and p.alive
	if on != j.playing:
		if on:
			j.play(randf() * 0.5)
		else:
			j.stop()


func _my_hit(p, amount: float) -> void:
	_numbers.append({"pos": p.global_position + Vector2(randf_range(-18, 18), -100), "text": str(int(amount)), "t": 0.8,
			"col": Color(1, 0.8, 0.2) if p.last_head else Color.WHITE, "big": p.last_head})
	play("headshot" if p.last_head else "hit", game.camera.get_screen_center_position(), 1.0, -3.0)
	game.hud.hit_marker(not p.alive)


func _my_kill(p) -> void:
	Settings.buzz(25 if game.zombies else 70, 0.4 if game.zombies else 0.7)
	if game.practice:
		play("kill", game.camera.get_screen_center_position(), 1.0, -2.0)
		return
	_streak = _streak + 1 if _streak_t > 0.0 else 1
	_streak_t = 4.5
	_life_kills += 1
	_announce_kill(p)
	game.career.killed(p, _streak)      # after it: "mission done" is bigger news


func _announce_kill(p) -> void:
	if game.zombies:                   # so many: only every tenth one is announced
		if _life_kills % 10 == 0:
			game.hud.announce("%d ZOMBIES!" % _life_kills, "")
		play("streak" if _life_kills % 10 == 0 else "kill", game.camera.get_screen_center_position(), 1.0, -5.0)
		return
	var big := "HEADSHOT!" if p.last_head else "ELIMINATED"
	if _streak > 1:
		big = ["DOUBLE KILL!", "TRIPLE KILL!", "MULTI KILL!", "UNSTOPPABLE!"][mini(_streak, 5) - 2]
	elif _life_kills % 5 == 0:
		big = "%d KILL STREAK!" % _life_kills
	var small: String = p.display_name
	if GameRules.mode == GameRules.MODE_RACE and game.players.has(multiplayer.get_unique_id()):
		var me = game.players[multiplayer.get_unique_id()]
		var gun: String = Weapons.LIST[me.slots[0]]["name"]
		small += "   -   NEW GUN: " + gun
		if me.kills == Weapons.RACE.size() - 1:
			big = "LAST GUN!"
			small = "%s   -   one more kill wins" % gun
	game.hud.announce(big, small)
	play("streak" if _streak > 1 or _life_kills % 5 == 0 else "kill", game.camera.get_screen_center_position(), 1.0, -2.0)


func _watch_players(delta: float) -> void:
	var my_id := multiplayer.get_unique_id()
	for id in _jets.keys():
		if not game.players.has(id):
			_jets[id].queue_free()
			_jets.erase(id)
			_last.erase(id)
	for id in game.players:
		var p = game.players[id]
		var l: Dictionary = _last.get(id, {"hp": p.hp, "alive": p.alive, "shots": p.shots, "punches": p.punches, "gun": p.weapon(), "nades": 0})
		_watch_jet(id, p)
		if p.alive and p.on_floor:
			_steps[id] = _steps.get(id, 0.0) + absf(p.velocity.x) * delta
			if _steps[id] > 92.0:
				_steps[id] = 0.0
				play("step", p.global_position + Vector2(0, 30), 1.0, -9.0)
				_puff(p.global_position + Vector2(0, 28), Color(0.7, 0.65, 0.55, 0.35), 0.03, Vector2(0, -14))
		if p.punches != l["punches"]:
			play("whoosh", p.global_position, 1.0, -2.0)
		if p.weapon() != l["gun"] and p.alive and l["alive"]:
			play("pickup" if id == my_id else "swap", p.global_position, 1.0, -5.0)
		if p.hp > l["hp"] + 25.0 and l["alive"]:
			play("heal", p.global_position, 1.0, -3.0)
		if p.shots != l["shots"] and p.alive:
			var w: Dictionary = Weapons.LIST[p.weapon()]
			play(w["sound"], p.global_position, w["pitch"], -4.0)
			if w["kind"] == "bullet":
				_shell(p)
			game.map.add_flash(p.muzzle_pos(), Color(0.5, 1.0, 0.2) if w["kind"] == "acid" else Color(1.0, 0.72, 0.35), 330.0, 0.07)
			if id == my_id:
				game.trauma = minf(0.5, game.trauma + float(w["kick"]) * 0.018)
		if p.hp < l["hp"] - 0.5 and p.alive:
			_blood(p.global_position + Vector2(0, -40), p.last_hit_dir, 8, SLIME if p.is_zombie() else BLOOD)
		if p.hp < l["hp"] - 0.5 and l["alive"]:
			if p.last_attacker == my_id and id != my_id:
				_my_hit(p, l["hp"] - p.hp)
			if id == my_id:
				game.trauma = minf(0.6, game.trauma + 0.22)
				game.hud.hurt_from(p.last_hit_dir)
				Settings.buzz(40, 0.5)
		if l["alive"] and not p.alive:
			_blood(p.global_position + Vector2(0, -40), p.last_hit_dir, 26, SLIME if p.is_zombie() else BLOOD)
			_spawn_gibs(p)
			if id == my_id:
				_life_kills = 0
				_streak = 0
				Settings.buzz(200, 0.9)
			elif p.last_attacker == my_id:
				_my_kill(p)
		_last[id] = {"hp": p.hp, "alive": p.alive, "shots": p.shots, "punches": p.punches, "gun": p.weapon()}


func _watch_events() -> void:
	for e in game.explosions:
		var id: int = e["id"] if e is Dictionary else e[1]
		if _seen_events.has(id):
			continue
		_seen_events[id] = true
		var pos: Vector2 = e["pos"] if e is Dictionary else e[0]
		_explosion(pos)
	for e in game.impacts:
		var id: int = e["id"] if e is Dictionary else e[1]
		if _seen_events.has(id):
			continue
		_seen_events[id] = true
		var pos: Vector2 = e["pos"] if e is Dictionary else e[0]
		_spark(pos)
	if _seen_events.size() > 600:
		_seen_events.clear()


# ---------------------------------------------------------------- spawners

func _anim_sprite(frames: Array, pos: Vector2, scale_v: float, fps: float, additive := false) -> void:
	var s := Sprite2D.new()
	s.texture = frames[0]
	s.position = pos
	s.scale = Vector2(scale_v, scale_v)
	s.rotation = randf() * TAU
	if additive:
		s.material = _add_mat
	add_child(s)
	var tw := create_tween()
	for i in range(1, frames.size()):
		tw.tween_callback(func(): s.texture = frames[i]).set_delay(1.0 / fps)
	tw.tween_property(s, "modulate:a", 0.0, 0.2)
	tw.tween_callback(s.queue_free)


func _explosion(pos: Vector2) -> void:
	_anim_sprite(_explosion_frames, pos, 0.75, 22.0)
	game.map.add_flash(pos, Color(1.0, 0.6, 0.25), 900.0, 0.45)
	for i in 7:
		_puff(pos + Vector2(randf_range(-60, 60), randf_range(-50, 30)), Color(0.22, 0.2, 0.19, 0.75), randf_range(0.12, 0.24), Vector2(randf_range(-50, 50), randf_range(-150, -50)), 1.6)
	var flash := Sprite2D.new()
	flash.texture = GLOW
	flash.material = _add_mat
	flash.modulate = Color(1, 0.7, 0.3, 0.9)
	flash.position = pos
	flash.scale = Vector2(0.4, 0.4)
	add_child(flash)
	var tw := create_tween()
	tw.parallel().tween_property(flash, "scale", Vector2(1.9, 1.9), 0.3)
	tw.parallel().tween_property(flash, "modulate:a", 0.0, 0.3)
	tw.tween_callback(flash.queue_free)
	for i in 10:
		_debris(pos)
	play("explode", pos, 1.0, 2.0)
	game.add_shake(1.0, pos)
	var me = game.players.get(multiplayer.get_unique_id())
	if me and me.alive:
		var near := 1.0 - pos.distance_to(me.global_position) / 700.0
		if near > 0.0:
			Settings.buzz(int(lerpf(50.0, 150.0, near)), lerpf(0.3, 1.0, near))


func _spark(pos: Vector2) -> void:
	if not game.on_screen(pos):
		return
	var s := Sprite2D.new()
	s.texture = SPARK
	s.material = _add_mat
	s.modulate = Color(1, 0.85, 0.5)
	s.position = pos
	s.scale = Vector2(0.08, 0.08)
	s.rotation = randf() * TAU
	add_child(s)
	var tw := create_tween()
	tw.parallel().tween_property(s, "scale", Vector2(0.16, 0.16), 0.12)
	tw.parallel().tween_property(s, "modulate:a", 0.0, 0.12)
	tw.tween_callback(s.queue_free)
	_puff(pos, Color(0.7, 0.65, 0.6, 0.6), 0.06, Vector2(0, -30))
	if game.camera.get_screen_center_position().distance_to(pos) < 1000.0:
		for i in 2:
			_debris(pos, 0.45)


func _puff(pos: Vector2, col: Color, sc: float, drift: Vector2, life := 0.7) -> void:
	if not game.on_screen(pos):
		return
	var s := Sprite2D.new()
	s.texture = PUFF
	s.modulate = col
	s.position = pos
	s.scale = Vector2(sc, sc)
	s.rotation = randf() * TAU
	add_child(s)
	var tw := create_tween()
	tw.parallel().tween_property(s, "scale", Vector2(sc * 2.2, sc * 2.2), life)
	tw.parallel().tween_property(s, "modulate:a", 0.0, life)
	tw.parallel().tween_property(s, "position", pos + drift, life)
	tw.tween_callback(s.queue_free)


func _blood(pos: Vector2, dir: Vector2, count: int, col := BLOOD) -> void:
	if dir == Vector2.ZERO:            # gas: it hurts, but nobody bleeds
		return
	bleeds += 1
	if not game.on_screen(pos):
		return
	var p := CPUParticles2D.new()
	p.position = pos
	p.one_shot = true
	p.amount = count
	p.lifetime = 0.7
	p.explosiveness = 1.0
	p.direction = dir if dir != Vector2.ZERO else Vector2.UP
	p.spread = 45.0
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 380.0
	p.gravity = Vector2(0, 1100)
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.5
	p.color = col
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)


func _debris(pos: Vector2, k := 1.0) -> void:
	if _gibs.size() > 90 or not game.on_screen(pos):
		return
	var s := Polygon2D.new()
	s.polygon = PackedVector2Array([Vector2(-5, -4), Vector2(6, -3), Vector2(4, 5), Vector2(-4, 4)])
	s.color = Color(game.map.MAPS[game.map.index]["rock"][1]).lightened(0.12)
	s.scale = Vector2(k, k)
	s.position = pos
	add_child(s)
	_gibs.append({"node": s, "vel": Vector2(randf_range(-500, 500), randf_range(-700, -200)) * k, "spin": randf_range(-12, 12), "life": 1.2})


func _shell(p) -> void:
	if _gibs.size() > 90 or not game.on_screen(p.global_position):
		return
	var s := Polygon2D.new()
	s.polygon = PackedVector2Array([Vector2(-3, -1.5), Vector2(3, -1.5), Vector2(3, 1.5), Vector2(-3, 1.5)])
	s.color = Color(0.95, 0.75, 0.25)
	s.position = p.shoulder()
	add_child(s)
	var back := -signf(cos(p.aim))
	_gibs.append({"node": s, "vel": Vector2(back * randf_range(80, 180), randf_range(-320, -200)), "spin": randf_range(-20, 20), "life": 0.8})


## Death: the soldier bursts into body parts that fly, spin,
## bounce off the ground and fade.
func _spawn_gibs(p) -> void:
	if p.rig.look < 0 or not game.on_screen(p.global_position):
		return
	var parts: Array = p.rig.gib_parts()
	var push: Vector2 = p.last_hit_dir if p.last_hit_dir != Vector2.ZERO else Vector2.UP
	var offsets := [Vector2(0, -68), Vector2(0, -78), Vector2(0, -36), Vector2(-10, -44), Vector2(12, -40), Vector2(-5, -8), Vector2(6, 14), Vector2(-18, -36)]
	for i in parts.size():
		var s := Sprite2D.new()
		s.texture = parts[i][0]
		s.modulate = parts[i][1]
		s.scale = Vector2.ONE / 4.0
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		s.position = p.global_position + offsets[i]
		add_child(s)
		var v := push * randf_range(250, 550) + Vector2(randf_range(-260, 260), randf_range(-650, -300))
		_gibs.append({"node": s, "vel": v, "spin": randf_range(-14, 14), "life": 1.6 if p.is_zombie() else 4.0})


func _update_gibs(delta: float) -> void:
	var keep := []
	for g in _gibs:
		var n: Node2D = g["node"]
		g["life"] -= delta
		if g["life"] <= 0.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			continue
		var v: Vector2 = g["vel"]
		v.y += 1400.0 * delta
		var np := n.position + v * delta
		if game.map.solid_at(np + Vector2(0, 8)):
			v.y *= -0.35
			v.x *= 0.6
			g["spin"] = g["spin"] * 0.5
			np = n.position
		n.position = np
		n.rotation += g["spin"] * delta
		g["vel"] = v
		if g["life"] < 0.6:
			n.modulate.a = g["life"] / 0.6
		keep.append(g)
	_gibs = keep


# ---------------------------------------------------------------- drawing (tracers, rockets, grenades)

func _draw() -> void:
	for b in game.bullets:
		var pos: Vector2
		var dir: Vector2
		var wid: int
		if b is Dictionary:
			pos = b["pos"]; dir = (b["vel"] as Vector2).normalized(); wid = b["w"]
		else:
			pos = b[0]; dir = b[1]; wid = b[2]
		if Weapons.LIST[wid]["kind"] == "flame":
			continue
		if wid == Weapons.ACID:
			for k in 3:
				draw_circle(pos - dir * k * 11.0, 9.0 - k * 2.4, Color(0.45, 0.85, 0.12, 0.95 - k * 0.3))
			draw_circle(pos - Vector2(2, 3), 3.0, Color(0.9, 1.0, 0.6))
			continue
		var length := 60.0 if wid == Weapons.SNIPER else 34.0
		draw_line(pos - dir * length, pos, Color(1, 0.85, 0.4, 0.25), 5.0)
		draw_line(pos - dir * length, pos, Color(1, 0.95, 0.7, 0.95), 2.0)
	for r in game.rockets:
		var rp: Vector2 = r["pos"] if r is Dictionary else r[0]
		var rd: Vector2 = (r["vel"] as Vector2).normalized() if r is Dictionary else r[1]
		var side := rd.orthogonal() * 5.0
		draw_colored_polygon(PackedVector2Array([rp + rd * 14, rp - rd * 12 + side, rp - rd * 12 - side]), Color(0.75, 0.2, 0.15))
		draw_circle(rp - rd * 16, 6, Color(1, 0.7, 0.3, 0.9))
	for g in game.grenades:
		var gp: Vector2 = g["pos"] if g is Dictionary else g[0]
		var is_gas: bool = g.has("gas") if g is Dictionary else g.size() > 1
		if is_gas and (g["fuse"] if g is Dictionary else g[2]) <= 0.0:
			continue                       # it broke, only the cloud is left
		draw_texture_rect(_gas_tex if is_gas else _grenade_tex, Rect2(gp - Vector2(10, 12), Vector2(20, 24)), false)
	# phones: faint line showing where the gun points
	var me = game.players.get(multiplayer.get_unique_id())
	if me and me.alive and game.touch.used and game.touch.aim_vec.length() > 0.2:
		for i in 9:
			draw_circle(me.muzzle_pos() + me.aim_dir() * (50.0 + i * 48.0), 2.6, Color(1, 0.95, 0.8, 0.5 - i * 0.05))
	var font: Font = game.hud.font()
	if me and me.alive and game.spawn_t > 0.0:
		_draw_you_are_here(me, font)
	for n in _numbers:
		var size := 30 if n["big"] else 22
		var a := clampf(n["t"] * 3.0, 0.0, 1.0)
		draw_string_outline(font, n["pos"], n["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, size, 7, Color(0, 0, 0, a * 0.85))
		draw_string(font, n["pos"], n["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(n["col"], a))


## After (re)appearing: a ring closes in on your soldier and an arrow says YOU.
func _draw_you_are_here(me, font: Font) -> void:
	var t: float = game.spawn_t
	var a := clampf(t * 2.0, 0.0, 1.0)
	var at: Vector2 = me.shown_pos() + Vector2(0, -28)
	var closing := clampf((t - game.SPAWN_MARK + 0.6) / 0.6, 0.0, 1.0)
	draw_arc(at, 72.0 + 420.0 * closing, 0, TAU, 56, Color(1, 0.8, 0.25, a), 5.0)
	var tip := at + Vector2(0, -88.0 + sin(t * 9.0) * 7.0)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-17, -24), tip + Vector2(17, -24)]), Color(1, 0.8, 0.25, a))
	draw_string_outline(font, tip + Vector2(-80, -34), "YOU", HORIZONTAL_ALIGNMENT_CENTER, 160, 28, 8, Color(0, 0, 0, a * 0.85))
	draw_string(font, tip + Vector2(-80, -34), "YOU", HORIZONTAL_ALIGNMENT_CENTER, 160, 28, Color(1, 0.9, 0.5, a))


func _draw_flames() -> void:
	for b in game.bullets:
		var host: bool = b is Dictionary
		var w: Dictionary = Weapons.LIST[b["w"] if host else b[2]]
		if w["kind"] != "flame":
			continue
		var pos: Vector2 = b["pos"] if host else b[0]
		var dir: Vector2 = (b["vel"] as Vector2).normalized() if host else b[1]
		var age: float = clampf(1.0 - b["life"] / w["life"], 0.0, 1.0) if host else 0.5
		for k in 3:                      # overlapping puffs make one continuous jet
			var a := clampf(age - k * 0.05, 0.0, 1.0)
			var size := lerpf(26.0, 120.0, a)
			_flames.draw_set_transform(pos - dir * k * 13.0, dir.angle() + PI / 2 + randf_range(-0.35, 0.35))
			_flames.draw_texture_rect(_flame_tex, Rect2(-size / 2, -size / 2, size, size), false,
					Color(1.0, lerpf(0.75, 0.3, a), lerpf(0.4, 0.06, a), 0.95 - a * 0.6))


# ---------------------------------------------------------------- gas grenades

## Every gas grenade as [position, id, fuse].
func _gas_list() -> Array:
	var out := []
	for g in game.grenades:
		if g is Dictionary:
			if g.has("gas"):
				out.append([g["pos"], g["gas"], g["fuse"]])
		elif g.size() > 1:
			out.append(g)
	return out


## Plan the puffs of each open cloud: spread evenly, and only where the gas can really get to.
func _watch_gas() -> void:
	var here := {}
	for g in _gas_list():
		var id: int = g[1]
		here[id] = true
		if g[2] > 0.0:
			continue
		if not _clouds.has(id):
			_clouds[id] = {"at": Vector2.INF, "puffs": []}
			play("whoosh", g[0], 0.55, 1.0)
		var c: Dictionary = _clouds[id]
		if (g[0] as Vector2).distance_to(c["at"]) < 3.0:
			continue
		c["at"] = g[0]
		c["puffs"] = []
		for i in 22:
			var off := Vector2.from_angle(i * 2.4 + id) * sqrt((i + 0.5) / 22.0) * (Weapons.GAS_RADIUS - 45.0)
			if game.gas_reaches(g[0], game.gas_centre(g[0]) + off):
				c["puffs"].append([off, i])
	for id in _clouds.keys():
		if not here.has(id):
			_clouds.erase(id)


func _draw_gas() -> void:
	var t := Time.get_ticks_msec() * 0.001
	for g in _gas_list():
		var c = _clouds.get(g[1])
		if c == null or not game.on_screen(g[0], 300.0):
			continue
		var k := Weapons.gas_radius(g[2]) / Weapons.GAS_RADIUS
		var a := 0.36 * clampf(k * 2.0, 0.0, 1.0) * clampf((g[2] + Weapons.GAS_TIME) / Weapons.GAS_FADE, 0.0, 1.0)
		var mid: Vector2 = game.gas_centre(g[0])
		for p in c["puffs"]:
			var i: int = p[1]
			var sway := Vector2(sin(t * 0.8 + i * 1.7), cos(t * 0.65 + i * 2.3)) * 9.0
			var size := (150.0 + (i * 37) % 45) * (0.45 + 0.55 * k)
			_gas.draw_set_transform(mid + (p[0] + sway) * k, i * 1.3 + t * (0.12 if i % 2 == 0 else -0.12))
			_gas.draw_texture_rect(PUFF, Rect2(-size / 2, -size / 2, size, size), false, Color(0.5 + 0.05 * (i % 3), 0.84, 0.24, a))
	_gas.draw_set_transform(Vector2.ZERO)
