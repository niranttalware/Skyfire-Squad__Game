extends "res://scripts/soldier_rig.gd"
## How a zombie looks: the soldier's body in rags, with a rotten head and long claws instead of a gun.

const RAGS := [Color(0.42, 0.44, 0.36), Color(0.46, 0.33, 0.29), Color(0.37, 0.46, 0.26), Color(0.29, 0.33, 0.42)]
const SLIME := Color(0.55, 1.0, 0.35)

var _full := 100.0


func _build(new_look: int) -> void:
	super(new_look)
	_head.texture = load(DIR % ("zhead%d" % look))
	_hat.visible = false
	_gun.visible = false
	for f in _fore:
		f.texture = load(DIR % ("zarm%d" % look))
	for f in _flames:
		f.modulate = SLIME
	_jet_light.modulate = Color(SLIME, 0.4)


func uniform_color() -> Color:
	return RAGS[look]


func gib_parts() -> Array:
	var cloth := uniform_color()
	return [[load(DIR % ("zhead%d" % look)), Color.WHITE], [load(DIR % ("zarm%d" % look)), Color.WHITE], [load(DIR % "torso"), cloth],
		[load(DIR % "thigh"), cloth], [load(DIR % "shin"), cloth]]


func update_from(p, delta: float) -> void:
	super(p, delta)
	_full = p.max_hp
	if not p.alive:
		return
	var k: float = p.bulk
	body.scale = Vector2(signf(body.scale.x), 1.0) * k
	body.position.y -= 31.0 * (k - 1.0)                              # feet stay on the ground
	_flash.visible = false
	_head.rotation += sin(_anim_t * 2.3) * 0.12
	_fore[0].modulate = Color(0.68, 0.68, 0.68)
	_fore[1].modulate = Color.WHITE
	# both arms reach forward; a hit swings them down
	var low: float = _torso.position.y - HIP_Y
	var up := clampf(wrapf(PI - p.aim, -PI, PI) if cos(p.aim) < 0.0 else wrapf(p.aim, -PI, PI), -0.9, 0.9) * 0.8
	for i in 2:
		var a := up - 0.08 + i * 0.2 + sin(_anim_t * 3.1 + i * 1.9) * 0.1 - sin(_punch * PI) * 1.1 + (1.0 - _punch) * _punch * 3.0
		_reach(i, Weapons.SHOULDER + Vector2(5 - i * 8, low - 3), Weapons.SHOULDER + Vector2(0, low) + Vector2.from_angle(a) * 32.0)


## No name and no full health bars: only the hurt ones show a small bar.
func _draw() -> void:
	if not _alive or _hp >= _full:
		return
	var y := -100.0 if _full < 200.0 else -138.0
	draw_rect(Rect2(-21, y, 42, 6), Color(0, 0, 0, 0.6))
	draw_rect(Rect2(-20, y + 1, 40.0 * clampf(_hp / _full, 0.0, 1.0), 4), SLIME)
