extends Node2D
## The practice: about one minute alone on the middle island. Five small tasks, each with one sentence of help
## and a pulsing ring around the control it needs. The targets are real soldiers that do nothing.

const Kit := preload("res://scripts/ui_kit.gd")
const Menu := preload("res://scripts/menu.gd")
const MIDDLE := 3840.0               # the big platform of the first map
const RINGS := [Vector2(4300, 850), Vector2(4060, 770), Vector2(3800, 830)]
const RING_R := 74.0
const GOAL := 4090.0
const CHEER := 1.1                   # seconds of praise between two tasks
enum { RUN, FLY, SHOOT, NADE, SWAP, DONE }

var game
var step := RUN
var _praise := 0.0
var _rings_done := 0
var _next_target := 0
var _slot := -1
var _thrown := false
var _throws := 0
var _t := 0.0
var _floor := {}
var _end: Control


## A target: a soldier that only looks at you.
class Target:
	var display_name := "Target"
	var place := Vector2.ZERO

	func think(_delta: float, p, game) -> Dictionary:
		var me = game.players.get(1)
		return {"move": Vector2.ZERO, "aim": 0.0 if me and me.global_position.x > p.global_position.x else PI}


func _ready() -> void:
	z_index = 4


## Where the feet stand at this x, on the island.
func _ground(x: float) -> Vector2:
	if not _floor.has(x):
		var y := 760.0
		while y < 1500.0 and not game.map.solid_at(Vector2(x, y)):
			y += 4.0
		_floor[x] = Vector2(x, y - 36.0)
	return _floor[x]


func place_for(p) -> Vector2:
	return game.bots[p.peer_id].place if game.bots.has(p.peer_id) else _ground(MIDDLE - 230.0)


func _add_target(x: float) -> void:
	_next_target += 1
	var t := Target.new()
	t.place = _ground(x)
	game.bots[-_next_target] = t


func label() -> String:
	return "PRACTICE  %d / %d" % [mini(step + 1, DONE), DONE]


## Runs before everybody moves.
func tick(delta: float) -> void:
	var me = game.players.get(1)
	if me == null or step == DONE or not game.map.painted:
		return
	game.map._front.visible = false             # no bushes in front of the soldiers
	if _praise > 0.0:
		_praise -= delta
		if _praise <= 0.0:
			_next(me)
		return
	match step:
		RUN:
			if absf(me.global_position.x - GOAL) < 45.0 and me.on_floor:
				_good()
		FLY:
			if me.global_position.distance_to(RINGS[_rings_done]) < RING_R + 22.0:
				_rings_done += 1
				game.fx.play("pickup", me.global_position, 1.0 + 0.15 * _rings_done, 0.0)
				if _rings_done == RINGS.size():
					_good()
		SHOOT:
			if _targets_left() == 0:
				_good()
		NADE:
			var mine: Array = game.grenades.filter(func(g): return g["owner"] == 1)
			if not mine.is_empty():
				_thrown = true
				for g in mine:                  # it would roll off this small island: here it explodes at a target
					for id in game.bots:
						if game.players.has(id) and game.players[id].alive and not g.has("gas") and g["pos"].distance_to(game.players[id].global_position + Vector2(0, -25)) < 60.0:
							g["fuse"] = 0.0
			elif _thrown:                       # it exploded: a hit, or three good tries
				_thrown = false
				_throws += 1
				if _targets_left() < 2 or _throws >= 3:
					_good()
		SWAP:
			if _slot != me.slot:
				_good()


func _targets_left() -> int:
	return game.bots.keys().filter(func(id): return not game.players.has(id) or game.players[id].alive).size()


func _good() -> void:
	_praise = CHEER
	game.fx.play("streak", game.camera.get_screen_center_position(), 1.0, -4.0)


func _next(me) -> void:
	step += 1
	game.bots.clear()
	if step == SHOOT or step == NADE:
		# on the other end of the island, away from you
		var side := -1.0 if me.global_position.x > MIDDLE else 1.0
		_add_target(MIDDLE + side * 215.0)
		if step == NADE:
			_add_target(MIDDLE + side * 145.0)
	_slot = me.slot
	if step == DONE:
		_show_end()


# ---------------------------------------------------------------- what you see

func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _goal() -> Vector2:
	if _praise > 0.0:
		return Vector2.INF
	if step == RUN:
		return _ground(GOAL)
	return RINGS[_rings_done] if step == FLY else Vector2.INF


func _draw() -> void:
	var goal := _goal()
	if goal == Vector2.INF:
		return
	var beat := 0.5 + 0.5 * sin(_t * 5.0)
	if step == RUN:                             # a column of light
		var foot := goal + Vector2(0, 34)
		var none := Color(Kit.CYAN, 0.0)
		draw_polygon(PackedVector2Array([foot + Vector2(-46, 0), foot + Vector2(46, 0), foot + Vector2(46, -260), foot + Vector2(-46, -260)]),
				PackedColorArray([Color(Kit.CYAN, 0.6), Color(Kit.CYAN, 0.6), none, none]))
		draw_arc(foot + Vector2(0, -150 - beat * 14.0), 20.0, 0, TAU, 24, Color.WHITE, 4.0, true)
	else:
		for i in range(_rings_done, RINGS.size()):
			var now := i == _rings_done
			var c := Kit.AMBER if now else Color(Kit.CYAN, 0.45)
			draw_arc(RINGS[i], RING_R + (beat * 6.0 if now else 0.0), 0, TAU, 48, Color(c, c.a * 0.35), 16.0, true)
			draw_arc(RINGS[i], RING_R + (beat * 6.0 if now else 0.0), 0, TAU, 48, c, 6.0, true)
	var me = game.players.get(1)
	if me and me.alive:                         # the way to go
		var from: Vector2 = me.shown_pos() + Vector2(0, -30)
		var way := goal - from
		if way.length() > 190.0:
			var d := way.normalized()
			var tip := from + d * (122.0 + beat * 8.0)
			draw_colored_polygon(PackedVector2Array([tip, tip - d * 32.0 + d.orthogonal() * 20.0, tip - d * 22.0, tip - d * 32.0 - d.orthogonal() * 20.0]), Kit.AMBER)


func _help() -> Array:
	var touch: bool = game.touch.used
	match step:
		RUN:
			return ["RUN", "Push the LEFT stick to the right." if touch else "Hold D to run to the right.", "Run to the light."]
		FLY:
			return ["FLY", "Push the LEFT stick up, to the side you want." if touch else "Hold W or SPACE. Steer with A and D.", "Fly through the rings:  %d of %d" % [_rings_done, RINGS.size()]]
		SHOOT:
			return ["SHOOT", "Push the RIGHT stick towards the soldier." if touch else "Aim with the mouse, hold the left button.", "Push it far to fire." if touch else "Shoot the soldier."]
		NADE:
			return ["GRENADE", "Aim at the targets, then tap the GRENADE button." if touch else "Aim at the targets, then press G.", "In a match it explodes after two seconds."]
		SWAP:
			return ["CHANGE GUN", "Tap the guns at the top right." if touch else "Press Q.", "You always carry two guns."]
	return []


## The sentence at the top, and a pulsing ring around the control you need. Drawn by the HUD.
func draw_signs(on: Control, vs: Vector2, font: Font) -> void:
	if step == DONE or not game.map.painted:
		return
	var box := Rect2(vs.x / 2.0 - 310, 122, 620, 112)
	on.draw_style_box(Kit.box(Color(Kit.NAVY, 0.86), Kit.GOOD if _praise > 0.0 else Kit.CYAN, 3, 20), box)
	if _praise > 0.0:
		on.draw_string(Kit.title_font(), box.position + Vector2(0, 72), "VERY GOOD!", HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 46, Kit.GOOD)
		return
	var h := _help()
	on.draw_string(Kit.title_font(), box.position + Vector2(0, 40), h[0], HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 34, Kit.AMBER)
	on.draw_string(font, box.position + Vector2(0, 70), h[1], HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 23, Color.WHITE)
	on.draw_string(font, box.position + Vector2(0, 98), h[2], HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 23, Kit.MUTED)
	if not game.touch.used:
		return
	var k := fmod(_t, 1.0)
	var col := Color(1, 1, 1, 1.0 - k)
	var stick: float = game.touch.STICK_R * Settings.stick_size
	if step == SWAP:
		on.draw_rect(game.hud.gun_row.get_global_rect().grow(4.0 + k * 16.0), col, false, 5.0)
	elif step == NADE:
		var b: Array = game.touch._buttons()["grenade"]
		on.draw_arc(b[0], b[1] + 6.0 + k * 34.0, 0, TAU, 40, col, 6.0, true)
	else:
		on.draw_arc(game.touch._aim_c() if step == SHOOT else game.touch._move_c(), stick + 8.0 + k * 40.0, 0, TAU, 48, col, 6.0, true)


func _show_end() -> void:
	_end = CenterContainer.new()
	_end.set_anchors_preset(Control.PRESET_FULL_RECT)
	game.hud.add_child(_end)
	game.hud.touch_blockers.append(_end)
	game.hud.practice_over = true
	var frame := PanelContainer.new()
	var sb := Kit.box(Kit.PANEL, Kit.CYAN, 2, 26)
	sb.set_content_margin_all(36)
	frame.add_theme_stylebox_override("panel", sb)
	_end.add_child(frame)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	frame.add_child(v)
	for line in [["YOU ARE READY!", 48, Kit.TEXT], ["Now try it in a real match.", 24, Kit.MUTED]]:
		var l := Label.new()
		l.text = line[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", Kit.title_font() if line[1] > 40 else Kit.FONT)
		l.add_theme_font_size_override("font_size", line[1])
		l.add_theme_color_override("font_color", line[2])
		v.add_child(l)
	v.add_child(game.hud.menu_button("PLAY A MATCH", func():
		Menu.after_practice = true
		game.hud.leave_pressed.emit(), true))
	v.add_child(game.hud.menu_button("HOME", func(): game.hud.leave_pressed.emit(), false))
