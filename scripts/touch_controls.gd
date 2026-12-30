extends Control
## Touch controls. Nothing moves: every control has its own fixed place. A thumb that slides over the edge
## of a ring keeps it: the dot stays at the edge and points to the thumb.
##   LEFT stick   = run left/right, push up (at any angle) to fly that way, DOWN to crouch
##   RIGHT stick  = aim; push it past half-way to FIRE; straight DOWN also crouches
##   top corners  = ZOOM (left), RELOAD (right, only when ammo can run out)
##   bottom       = GRENADE beside the left stick, KNIFE beside the right stick
##   grenade box  = tap it (top right, beside the guns) to change between grenade and gas
##   gun boxes    = tap them (top right) to change gun; PICK UP shows when you stand on a gun
## The player can choose sizes and places in the settings; during a match they never change by themselves.

const STICK_R := 106.0
const KNOB_R := 76.0
const GRAB_R := 235.0          # a thumb this close to a stick takes hold of it
const Kit := preload("res://scripts/ui_kit.gd")
const TINT := {"zoom": Kit.CYAN, "reload": Kit.AMBER, "grenade": Kit.GOOD, "melee": Kit.RED, "pick": Kit.AMBER}

var used: bool = preload("res://scripts/map2d.gd").phone
var move_vec := Vector2.ZERO
var aim_vec := Vector2.ZERO
var grenade_count := 0
var melee_count := 0
var pick_count := 0
var swap_count := 0
var zoom_taps := 0
var nade_taps := 0
var nade_kind := 0          # 0 grenade, 1 gas
var reload_count := 0
var zoom_levels := 1        # how many zoom steps this gun has
var zoom_text := "1X"
var reloading := false
var can_pick := false
var grenades_left := 3      # -1 = unlimited
var blocked_controls := []
var nade_area: Control      # the grenade box of the HUD
var swap_area: Control      # the gun boxes of the HUD
var show_all := false       # the settings show every button, so it can be moved

var _move_finger := -1
var _aim_finger := -1
var _pressed := {}            # button -> time left to show pressed
var _tex := {}
# Drawing is slow on phones, so nothing is drawn again unless it looks different:
# rings and knobs are separate pieces (a knob only moves), the reload arrows only turn.
var _shown := []
var _rings := []
var _knobs := []
var _ring_shown := [[false, 0, false, 0], [false, 0, false, 0]]
var _arrows: Node2D


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in 2:
		for list in [_rings, _knobs]:
			var n := Node2D.new()
			n.show_behind_parent = true        # the buttons are on top of the sticks
			n.draw.connect((_draw_ring if list == _rings else _draw_knob).bind(n, i))
			add_child(n)
			list.append(n)
	_arrows = Node2D.new()
	_arrows.draw.connect(_draw_arrows)
	add_child(_arrows)


func _t(path: String) -> Texture2D:
	if not _tex.has(path):
		_tex[path] = load(path)
	return _tex[path]


func _move_c() -> Vector2:
	return _place("move", Vector2(174, get_viewport_rect().size.y - 160), STICK_R * Settings.stick_size)


func _aim_c() -> Vector2:
	return _place("aim", get_viewport_rect().size - Vector2(190, 160), STICK_R * Settings.stick_size)


## The normal place of a control, or where you moved it, always inside the screen.
func _place(control: String, normal: Vector2, r: float) -> Vector2:
	if not Settings.places.has(control):
		return normal
	return (normal + Settings.places[control]).clamp(Vector2(r, r), get_viewport_rect().size - Vector2(r, r))


## name -> [centre, radius]
func _buttons() -> Dictionary:
	var vs := get_viewport_rect().size
	var k: float = Settings.button_size
	var b := {
		"zoom": [Vector2(88, 88), 64.0 * k],
		"grenade": [Vector2(462, vs.y - 90), 64.0 * k],
		"melee": [Vector2(vs.x - 472, vs.y - 90), 64.0 * k],
	}
	if not GameRules.unlimited_ammo or show_all:
		b["reload"] = [Vector2(vs.x - 88, 88), 64.0 * k]
	if can_pick or show_all:
		b["pick"] = [Vector2(vs.x - 472, vs.y - 90 - 146 * maxf(1.0, k)), 56.0 * k]
	if not Settings.places.is_empty():
		for control in b:
			b[control][0] = _place(control, b[control][0], b[control][1])
	return b


func _hit(pos: Vector2) -> String:
	var b := _buttons()
	for k in b:
		if pos.distance_to(b[k][0]) <= b[k][1] * 1.2:
			return k
	if nade_area and nade_area.get_global_rect().grow_individual(3, 8, 8, 8).has_point(pos):
		return "nade"
	if swap_area and swap_area.get_global_rect().grow(8).has_point(pos):
		return "swap"
	return ""


func _pull(at: Vector2, centre: Vector2) -> Vector2:
	return ((at - centre) * Settings.sense / (STICK_R * Settings.stick_size)).limit_length(1.0)


## The thumb may come down anywhere here to take the left stick, not only on the ring.
func _left_side(at: Vector2) -> bool:
	var vs := get_viewport_rect().size
	var to_aim := at.distance_to(_aim_c())
	if to_aim < GRAB_R and to_aim < at.distance_to(_move_c()):
		return false
	return at.distance_to(_move_c()) < GRAB_R or at.x < vs.x * 0.42 and at.y > vs.y * 0.35


func _let_go() -> void:
	_move_finger = -1
	_aim_finger = -1
	move_vec = Vector2.ZERO
	aim_vec = Vector2.ZERO


## The phone does not tell when a finger is lifted during a pause or in another app.
func _notification(what: int) -> void:
	if what in [NOTIFICATION_PAUSED, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		_let_go()


func _input(event) -> void:
	if show_all:
		return
	if event is InputEventScreenTouch:
		used = true
		if event.pressed:
			if event.index == _move_finger:       # its end was never reported
				_move_finger = -1
				move_vec = Vector2.ZERO
			elif event.index == _aim_finger:
				_aim_finger = -1
				aim_vec = Vector2.ZERO
			for c in blocked_controls:
				if is_instance_valid(c) and c.is_visible_in_tree() and c.get_global_rect().has_point(event.position):
					return
			var k := _hit(event.position)
			if k != "":
				_pressed[k] = 0.15
				match k:
					"grenade": grenade_count += 1
					"melee": melee_count += 1
					"swap": swap_count += 1
					"zoom": zoom_taps += 1
					"nade": nade_taps += 1
					"reload": reload_count += 1
					"pick": pick_count += 1
			elif _move_finger == -1 and _left_side(event.position):
				_move_finger = event.index
				move_vec = _pull(event.position, _move_c())
			elif _aim_finger == -1 and event.position.distance_to(_aim_c()) < GRAB_R:
				_aim_finger = event.index
				aim_vec = _pull(event.position, _aim_c())
		else:
			if event.index == _move_finger:
				_move_finger = -1
				move_vec = Vector2.ZERO
			elif event.index == _aim_finger:
				_aim_finger = -1
				aim_vec = Vector2.ZERO
	elif event is InputEventScreenDrag:
		if event.index == _move_finger:
			move_vec = _pull(event.position, _move_c())
		elif event.index == _aim_finger:
			aim_vec = _pull(event.position, _aim_c())
		elif _move_finger == -1 and event.position.distance_to(_move_c()) < STICK_R * Settings.stick_size * 1.3:
			_move_finger = event.index            # slid onto the ring from beside it
			move_vec = _pull(event.position, _move_c())


func _process(delta: float) -> void:
	for k in _pressed.keys():
		_pressed[k] -= delta
		if _pressed[k] <= 0.0:
			_pressed.erase(k)
	for i in 2:
		var v := move_vec if i == 0 else aim_vec
		var active := (_move_finger if i == 0 else _aim_finger) != -1
		var lit := 0
		if active and v.length() > 0.2:
			for d in 4:
				lit |= int(absf(v.angle_to(Vector2.from_angle(d * TAU / 4.0))) < PI / 3.0) << d
		var look := [active, lit, i == 1 and v.length() > 0.55, Settings.changes]
		if look != _ring_shown[i]:
			_ring_shown[i] = look
			_rings[i].queue_redraw()
			_knobs[i].queue_redraw()
		_rings[i].position = _move_c() if i == 0 else _aim_c()
		_knobs[i].position = _rings[i].position + v * STICK_R * Settings.stick_size
		_rings[i].scale = Vector2.ONE * Settings.stick_size
		_knobs[i].scale = _rings[i].scale
		_rings[i].visible = used
		_knobs[i].visible = used
	_arrows.visible = used and (not GameRules.unlimited_ammo or show_all)
	if _arrows.visible:
		_arrows.position = _buttons()["reload"][0]
		_arrows.scale = Vector2.ONE * Settings.button_size
	_arrows.rotation = Time.get_ticks_msec() * 0.008 if reloading else 0.0
	var now := [used, get_viewport_rect().size, zoom_levels, zoom_text, GameRules.unlimited_ammo, grenades_left, nade_kind, can_pick, _pressed.keys(), Settings.changes]
	if now != _shown:
		_shown = now
		queue_redraw()


func _stick_tint(i: int) -> Color:
	return Kit.CYAN if i == 0 else (Kit.RED if _ring_shown[1][2] else Kit.FIRE)


## A broken ring with four arrows...
func _draw_ring(n: Node2D, i: int) -> void:
	var active: bool = _ring_shown[i][0]
	var tint := _stick_tint(i)
	n.draw_circle(Vector2.ZERO, STICK_R, Color(Kit.NAVY, 0.4))
	for q in 4:
		var a := q * TAU / 4.0
		n.draw_arc(Vector2.ZERO, STICK_R, a + 0.2, a + TAU / 4.0 - 0.2, 20, Color(tint, 0.95 if active else 0.65), 5.0, true)
		var d := Vector2.from_angle(a)
		var tip := d * (STICK_R + 5.0)
		n.draw_colored_polygon(PackedVector2Array([tip, tip - d * 13.0 + d.orthogonal() * 11.0, tip - d * 13.0 - d.orthogonal() * 11.0]), Color.WHITE if (_ring_shown[i][1] >> q) & 1 else Color(tint, 0.8))


## ...and a hexagon to push.
func _draw_knob(n: Node2D, i: int) -> void:
	var tint := _stick_tint(i)
	var hex := Kit.hexagon(Vector2.ZERO, KNOB_R, PI / 6.0)
	n.draw_colored_polygon(hex, Color(Kit.NAVY, 0.8))
	n.draw_colored_polygon(Kit.hexagon(Vector2.ZERO, KNOB_R * 0.62, PI / 6.0), Color(tint, 0.75 if _ring_shown[i][0] else 0.4))
	Kit.outline(n, hex, tint, 4.0)


func _draw() -> void:
	if not used:
		return
	var b := _buttons()
	for k in b:
		draw_set_transform(b[k][0], 0.0, Vector2.ONE * Settings.button_size)
		var c := Vector2.ZERO
		var r := 56.0 if k == "pick" else 64.0
		# dimmed when it does nothing: a gun without zoom
		var off: bool = k == "zoom" and zoom_levels < 2
		var tint: Color = Color(TINT[k], 0.4) if off else TINT[k]
		var col := Color(1, 1, 1, 0.45) if off else Color.WHITE
		var hex := Kit.hexagon(c, r)
		draw_colored_polygon(hex, Color(TINT[k], 0.55) if _pressed.has(k) else Color(Kit.NAVY, 0.45 if off else 0.68))
		Kit.outline(self, hex, tint, 4.0)
		match k:
			"zoom":                             # corners of a viewfinder
				for x in [-1.0, 1.0]:
					for y in [-1.0, 1.0]:
						var p := c + Vector2(x * 31.0, y * 24.0)
						draw_polyline(PackedVector2Array([p - Vector2(x * 14.0, 0), p, p - Vector2(0, y * 12.0)]), tint, 4.0)
				_say(c + Vector2(0, 8), zoom_text, 24, col)
			"grenade":
				draw_texture_rect(_t(preload("res://scripts/weapons.gd").NADE_TEX[nade_kind]), Rect2(c - Vector2(42, 32), Vector2(53, 63)), false)
				_say(c + Vector2(30, 12), "∞" if grenades_left < 0 else str(grenades_left), 32, col)
			"melee":
				_knife(b[k][0])
			"pick":
				_say(c + Vector2(0, -3), "PICK", 22, col)
				_say(c + Vector2(0, 21), "UP", 22, col)
	draw_set_transform(Vector2.ZERO)


func _say(at: Vector2, text: String, fs: int, col: Color) -> void:
	draw_string_outline(Kit.FONT, at - Vector2(60, 0), text, HORIZONTAL_ALIGNMENT_CENTER, 120, fs, 5, Color(Kit.NAVY, 0.8))
	draw_string(Kit.FONT, at - Vector2(60, 0), text, HORIZONTAL_ALIGNMENT_CENTER, 120, fs, col)


## Two arrows chasing each other; they turn while the gun is being reloaded.
func _draw_arrows() -> void:
	for i in 2:
		var a := i * PI
		_arrows.draw_arc(Vector2.ZERO, 25.0, a + 0.25, a + 2.35, 18, Color.WHITE, 7.0, true)
		var end := Vector2.from_angle(a + 2.35) * 25.0
		var on := Vector2.from_angle(a + 2.35 + PI / 2.0)
		_arrows.draw_colored_polygon(PackedVector2Array([end + on * 17.0, end + on.orthogonal() * 13.0, end - on.orthogonal() * 13.0]), Color.WHITE)


func _knife(c: Vector2) -> void:
	var k: float = Settings.button_size
	draw_set_transform(c + Vector2(-3, 3) * k, -PI / 4.0, Vector2(k, k))
	draw_colored_polygon(PackedVector2Array([Vector2(43, -2), Vector2(27, -9), Vector2(-7, -9), Vector2(-7, 7), Vector2(33, 7)]), Color.WHITE)
	draw_line(Vector2(-4, 2), Vector2(33, 2), Color(0.55, 0.65, 0.78), 3.0)
	draw_rect(Rect2(-13, -15, 6, 28), Kit.RED)
	draw_rect(Rect2(-38, -6, 25, 11), Color(0.72, 0.8, 0.9))
