extends Node2D
## Side-view soldier built from separate parts (assets2d/soldier2/*.svg, original art).
## Legs have knees, both arms bend and really hold the gun. The uniform and helmet
## are drawn in grey and tinted with the player's colour.
## Root is not scaled (name/health drawn here); `body` is mirrored when facing left.

const Weapons := preload("res://scripts/weapons.gd")
const LOOKS := 12                  # head0-11 / hat0-11; the last four are opened by levels, see progress.gd
const FREE_LOOKS := 8
const LOOK_NAMES := ["RANGER", "CAPTAIN", "PHANTOM", "TOXIC", "ACE", "RONIN", "CYBER", "CORSAIR", "NOMAD", "FROST", "INFERNO", "LEGEND"]
const FLAME_NAMES := ["ORANGE", "BLUE", "GREEN", "PINK", "PURPLE", "RED", "WHITE", "RAINBOW"]
const FLAMES := [Color(1, 0.72, 0.32), Color(0.25, 0.65, 1.0), Color(0.3, 1.0, 0.4), Color(1.0, 0.4, 0.8), Color(0.68, 0.4, 1.0), Color(1.0, 0.24, 0.16), Color(1, 1, 1)]
const ART := 4.0                   # the art is drawn 4x bigger than it is shown
const DIR := "res://assets2d/soldier2/%s.svg"
const HIP_Y := -20.0
const THIGH := 25.0
const SHIN := 26.0
const UPPER := 16.0
const FORE := 18.0
const NECK := 35.0                 # hips to neck
const OLIVE := Color(0.47, 0.5, 0.36)
const FRIEND := Color(0.35, 1.0, 0.45)      # the arrow above your team mates, like their dots on the small map

static var my_team := -1           # team matches: the team of the player who looks at this screen (set by game.gd)

var body: Node2D
var look := -1
var _thigh := []                   # [back, front]
var _shin := []
var _upper := []
var _fore := []
var _torso: Sprite2D
var _head: Sprite2D
var _hat: Sprite2D
var _aim: Node2D
var _gun: Sprite2D
var _flash: Sprite2D
var _flames := []
var _jet_light: Sprite2D
var _burn := 0                     # colour of the flames shown now
var _pack: Sprite2D

var _shown_weapon := -1
var _anim_t := 0.0
var _walk := 0.0
var _last_hp := 100.0
var _hurt_t := 0.0
var _last_shots := 0
var _last_punch := 0
var _recoil := 0.0
var _punch := 0.0
var _flash_t := 0.0
var _hp := 100.0
var _name := ""
var _color := Color.WHITE
var _friend: Node2D                # the green arrow
var _team := -1                    # 0 or 1, -1 = no teams
var _alive := true
var _protect := 0.0
var _is_me := false
var _light := Color.WHITE
var _squash := 0.0
var _was_floor := true


func _part(parent: Node, part: String, pivot: Vector2, pos := Vector2.ZERO, s := 1.0) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.texture = load(DIR % part)
	sp.centered = false
	sp.offset = -pivot * ART
	sp.scale = Vector2(s, s) / ART
	sp.position = pos
	parent.add_child(sp)
	return sp


func _fx(parent: Node, tex: String, pos: Vector2, s: Vector2, col: Color, offset: Vector2) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.texture = load(tex)
	sp.centered = false
	sp.offset = offset
	sp.position = pos
	sp.scale = s
	sp.modulate = col
	sp.material = CanvasItemMaterial.new()
	sp.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	sp.visible = false
	parent.add_child(sp)
	return sp


## The last flame goes through all colours.
static func flame_color(i: int) -> Color:
	return FLAMES[i] if i < FLAMES.size() else Color.from_hsv(fmod(Time.get_ticks_msec() * 0.0004, 1.0), 0.65, 1.0)


func _build(new_look: int) -> void:
	if is_instance_valid(body):
		body.queue_free()
	look = new_look
	_burn = 0
	_thigh = []; _shin = []; _upper = []; _fore = []; _flames = []
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	body = Node2D.new()
	add_child(body)

	_add_arm()                                                       # far arm
	var pack := _part(body, "pack", Vector2(11, 20), Vector2(-15, -35), 0.95)
	for x in [-21.0, -13.0]:
		_flames.append(_fx(body, "res://assets2d/fx/flame_03.png", Vector2(x + 1, -17), Vector2(0.05, 0.13), Color(1, 0.72, 0.32), Vector2(-256, 0)))
	_jet_light = _fx(body, "res://assets2d/fx/circle_05.png", Vector2(-17, 4), Vector2(0.24, 0.24), Color(1, 0.55, 0.2, 0.5), Vector2(-256, -256))
	pack.z_index = 0
	_pack = pack
	for i in 2:                                                       # far leg, near leg
		_thigh.append(_part(body, "thigh", Vector2(8, 3), Vector2(-3 + i * 5, HIP_Y)))
		_shin.append(_part(body, "shin", Vector2(6, 3)))
		body.move_child(_thigh[i], _shin[i].get_index())
	_torso = _part(body, "torso", Vector2(15, 38), Vector2(0, HIP_Y))
	_head = _part(body, "head%d" % look, Vector2(14, 27), Vector2(0, HIP_Y - NECK))
	_hat = _part(_head, "hat%d" % look, Vector2(14, 27), Vector2.ZERO, ART)

	_aim = Node2D.new()
	body.add_child(_aim)
	_gun = Sprite2D.new()
	_gun.centered = false
	_gun.scale = Vector2.ONE / 3.0 * Weapons.GUN_SCALE      # gun art is drawn 3x bigger
	_aim.add_child(_gun)
	_flash = _fx(_aim, "res://assets2d/fx/muzzle_02.png", Vector2.ZERO, Vector2(0.15, 0.15), Color.WHITE, Vector2(0, -256))
	_add_arm()                                                       # near arm
	_shown_weapon = -1


func _add_arm() -> void:
	_upper.append(_part(body, "upper", Vector2(6.5, 4)))
	_fore.append(_part(body, "fore", Vector2(6.5, 3)))


## Bend an arm so the hand reaches `hand` (elbow points down).
func _reach(i: int, shoulder: Vector2, hand: Vector2) -> void:
	var v := hand - shoulder
	var d := clampf(v.length(), 6.0, UPPER + FORE - 0.5)
	var bend := acos(clampf((UPPER * UPPER + d * d - FORE * FORE) / (2.0 * UPPER * d), -1.0, 1.0))
	var a := v.angle() + bend
	var elbow := shoulder + Vector2.from_angle(a) * UPPER
	_upper[i].position = shoulder
	_upper[i].rotation = a - PI / 2
	_fore[i].position = elbow
	_fore[i].rotation = (shoulder + v.normalized() * d - elbow).angle() - PI / 2


func uniform_color() -> Color:
	return OLIVE.lerp(_color, 0.3 if _team < 0 else 0.95)      # teams: clearly red or clearly blue


## Pieces for the death effect: [texture, tint].
func gib_parts() -> Array:
	var cloth := uniform_color()
	return [[load(DIR % ("head%d" % look)), Color.WHITE], [load(DIR % ("hat%d" % look)), _color], [load(DIR % "torso"), cloth.lightened(0.3)],
		[load(DIR % "upper"), cloth], [load(DIR % "fore"), cloth], [load(DIR % "thigh"), cloth], [load(DIR % "shin"), cloth], [load(DIR % "pack"), Color.WHITE]]


func update_from(p, delta: float) -> void:
	_anim_t += delta
	var want: int = p.skin % LOOKS
	if want != look:
		_build(want)
	_color = p.player_color()
	_team = p.team if GameRules.mode != GameRules.MODE_ZOMBIES else -1
	var cloth := uniform_color()
	for i in 2:
		var shade := cloth.darkened(0.3) if i == 0 else cloth
		for part in [_thigh[i], _shin[i], _upper[i], _fore[i]]:
			part.modulate = shade
	_torso.modulate = cloth.lightened(0.3 if _team < 0 else 0.12)
	_hat.modulate = _color.lerp(OLIVE, 0.25 if _team < 0 else 0.0)
	_hp = p.hp
	_name = p.display_name
	_alive = p.alive
	_protect = p.protect_t
	_is_me = p.peer_id == p.multiplayer.get_unique_id()
	_show_friend(_alive and not _is_me and _team >= 0 and _team == my_team)
	queue_redraw()

	body.visible = p.alive
	if not p.alive:
		_last_hp = 0.0
		return

	var w: Dictionary = Weapons.LIST[p.weapon()]
	if p.weapon() != _shown_weapon:
		_shown_weapon = p.weapon()
		_gun.texture = load(w["tex"])
		_gun.offset = -Vector2(w["grip"].x, w["bore"]) * 3.0
		_flash.position = Vector2(Weapons.muzzle_length(_shown_weapon) - 3.0, 0)

	# facing + aim
	var facing_left := cos(p.aim) < 0.0
	body.scale.x = -1.0 if facing_left else 1.0
	# the whole body leans into the flight; the gun keeps pointing where you aim
	body.rotation = p.tilt
	body.position = p.BODY_MID - (p.BODY_MID as Vector2).rotated(p.tilt)
	var aim: float = wrapf(PI - p.aim + p.tilt, -PI, PI) if facing_left else wrapf(p.aim - p.tilt, -PI, PI)
	_head.rotation = clampf(aim, -0.9, 0.9) * 0.45

	# flash red when hurt
	if p.hp < _last_hp - 0.5:
		_hurt_t = 0.18
	_last_hp = p.hp
	_hurt_t = maxf(0.0, _hurt_t - delta)
	if p.world_light.is_valid():
		_light = _light.lerp(p.world_light.call(p.global_position), minf(1.0, 6.0 * delta))
	body.modulate = Color(1.7, 0.75, 0.7) if _hurt_t > 0.0 else (_light if _team < 0 else _light.lerp(Color.WHITE, 0.4))      # team colours stay clear in dark caves

	# legs: run / fly / idle  (negative angle = forward)
	var v: Vector2 = p.velocity
	var fwd := 1.0 if (v.x > 0.0) != facing_left else -1.0
	var bob := 0.0
	var lean := 0.0
	var pose := [0.1, 0.0, -0.12, 0.08]                              # far thigh, far knee, near thigh, near knee
	if not p.on_floor:
		var sway := sin(_anim_t * 7.0) * 0.07
		pose = [0.32 + sway, 0.4, -0.22 - sway, 0.62] if p.jetting else [0.3 + sway, 0.45, -0.35 - sway, 0.6]
	elif absf(v.x) > 20.0:
		_walk += absf(v.x) * delta * 0.034 * fwd
		for i in 2:
			var ph := _walk + PI * i
			pose[i * 2] = -sin(ph) * 0.72 - 0.08
			pose[i * 2 + 1] = maxf(0.0, cos(ph)) * 1.25 + 0.1
		bob = absf(sin(_walk)) * 3.0
		lean = 0.1 * fwd
	else:
		bob = sin(_anim_t * 2.6) * 0.7 + 0.7
	# crouching: one knee down, the other foot in front
	var low: float = p.crouch
	var drop := Weapons.CROUCH_DROP * low
	if low > 0.0:
		var step := sin(_walk) * 0.22 if absf(v.x) > 20.0 else 0.0
		var kneel := [-0.35 + step, 1.7, -1.25 + step, 1.88]
		for i in 4:
			pose[i] = lerpf(pose[i], kneel[i], low)
		bob = bob * (1.0 - low * 0.7) + drop
		lean = lerpf(lean, 0.12, low)
	var blend := minf(1.0, 16.0 * delta)
	_squash = maxf(0.0, _squash - delta * 5.0)
	if p.on_floor and not _was_floor:
		_squash = 1.0                                                # knees give a little on landing
	_was_floor = p.on_floor
	if _squash > 0.0:
		bob += _squash * 5.0
		pose = [pose[0] - 0.3 * _squash, pose[1] + 0.6 * _squash, pose[2] - 0.35 * _squash, pose[3] + 0.6 * _squash]
	for i in 2:
		var t: Sprite2D = _thigh[i]
		var s: Sprite2D = _shin[i]
		var knee := lerp_angle(s.rotation - t.rotation, pose[i * 2 + 1], blend)
		t.rotation = lerp_angle(t.rotation, pose[i * 2], blend)
		t.position.y = HIP_Y + bob
		s.rotation = t.rotation + knee
		s.position = t.position + Vector2(0, THIGH).rotated(t.rotation)
	_torso.rotation = lerp_angle(_torso.rotation, lean, blend)
	_torso.position.y = HIP_Y + bob
	_head.position = Vector2(0, HIP_Y + bob) + Vector2(0, -NECK).rotated(_torso.rotation)

	_pack.position.y = -35.0 + drop

	# jetpack flames; in team matches everybody has the normal colour, so blue and red only mean the teams
	var burn: int = p.flame if _team < 0 else 0
	if burn != _burn or burn >= FLAMES.size():
		_burn = burn
		var col := flame_color(burn)
		for f in _flames:
			f.modulate = col
		_jet_light.modulate = Color(1, 0.55, 0.2, 0.5) if burn == 0 else Color(col, 0.5)
	for f in _flames:
		f.visible = p.jetting
		f.scale = Vector2(0.05 * randf_range(0.85, 1.15), 0.13 * randf_range(0.75, 1.3))
	_jet_light.visible = p.jetting

	# recoil + muzzle flash
	if p.shots != _last_shots:
		_last_shots = p.shots
		_recoil = 1.0
		_flash_t = 0.05 if w["kind"] != "flame" else 0.0
		_flash.rotation = randf_range(-0.2, 0.2)
		_flash.scale = Vector2.ONE * randf_range(0.13, 0.19)
	_recoil = maxf(0.0, _recoil - delta * 10.0)
	_flash_t = maxf(0.0, _flash_t - delta)
	_flash.visible = _flash_t > 0.0

	# melee punch: thrust the gun forward
	if p.punches != _last_punch:
		_last_punch = p.punches
		_punch = 1.0
	_punch = maxf(0.0, _punch - delta * 5.0)

	# gun, then both hands on it
	var hold := Weapons.SHOULDER + Vector2(0, drop)
	_aim.position = hold
	_aim.rotation = aim
	_gun.position.x = Weapons.ARM_LEN - float(w["kick"]) * _recoil + sin(_punch * PI) * 18.0
	_aim.rotation -= _recoil * float(w["kick"]) * 0.006
	var grip := Vector2(0, w["grip"].y - w["bore"]) * Weapons.GUN_SCALE
	var fore: Vector2 = (w["fore"] - Vector2(w["grip"].x, w["bore"])) * Weapons.GUN_SCALE
	_reach(1, Weapons.SHOULDER + Vector2(-3, bob - 3), hold + (_gun.position + grip).rotated(aim))
	_reach(0, Weapons.SHOULDER + Vector2(5, bob - 3), hold + (_gun.position + fore).rotated(aim))


func _draw() -> void:
	if not _alive:
		return
	if _protect > 0.0:
		draw_circle(Vector2(0, -28), 66, Color(0.5, 0.85, 1.0, 0.07))
		draw_arc(Vector2(0, -28), 66, 0, TAU, 40, Color(0.6, 0.9, 1.0, 0.35), 1.5)
	if _is_me:
		return
	var font: Font = preload("res://assets2d/ui/Barlow-Bold.ttf")
	draw_rect(Rect2(-26, -106, 52, 7), Color(0, 0, 0, 0.6))
	var hc := Color(0.35, 0.95, 0.35) if _hp > 50 else (Color(1, 0.8, 0.2) if _hp > 25 else Color(1, 0.3, 0.25))
	if _team >= 0:
		hc = _color
	draw_rect(Rect2(-25, -105, 50.0 * clampf(_hp / 100.0, 0, 1), 5), hc)
	draw_string_outline(font, Vector2(-70, -112), _name, HORIZONTAL_ALIGNMENT_CENTER, 140, 15, 4, Color(0, 0, 0, 0.8))
	draw_string(font, Vector2(-70, -112), _name, HORIZONTAL_ALIGNMENT_CENTER, 140, 15, _color.lightened(0.45 if _team < 0 else 0.2))


## Green arrow above a team mate, in front of bushes. Made when it is needed for the first time.
func _show_friend(on: bool) -> void:
	if on and _friend == null:
		_friend = Node2D.new()
		_friend.z_as_relative = false
		_friend.z_index = 5
		for part in [[Color(0, 0, 0, 0.75), [Vector2(-18, -152), Vector2(0, -146), Vector2(18, -152), Vector2(0, -126)]],
				[FRIEND, [Vector2(-13, -148), Vector2(0, -143), Vector2(13, -148), Vector2(0, -130)]]]:
			var shape := Polygon2D.new()
			shape.color = part[0]
			shape.polygon = PackedVector2Array(part[1])
			_friend.add_child(shape)
		add_child(_friend)
	if _friend:
		_friend.visible = on
