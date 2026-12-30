extends Control
## The settings, opened from the home page and from the pause menu. The values live in settings.gd.
## Phones also get the touch controls: how they feel, how big they are, and a screen to move them.

signal closed

const Kit := preload("res://scripts/ui_kit.gd")
const Maps := preload("res://scripts/map2d.gd")
const TouchControls := preload("res://scripts/touch_controls.gd")

var _bars := []
var _switch: Array[Button] = []
var _mover: CanvasLayer             # the screen where you move the buttons
var _touch: Control                 # the real touch controls, only to look at and to drag
var _over: Control
var _held := ""
var _from := Vector2.ZERO           # how far the held control was moved before you took it
var _grip := Vector2.ZERO
var _says: Label
var _middle: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.position = Vector2(32, 18)
	row.add_theme_constant_override("separation", 22)
	add_child(row)
	row.add_child(_button("BACK", close, 140, 56))
	var title := _text("SETTINGS", 42, Kit.TEXT)
	title.add_theme_font_override("font", Kit.title_font())
	row.add_child(title)
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 96
	cols.offset_bottom = -24
	cols.add_theme_constant_override("separation", 20)
	add_child(cols)

	var a := _panel(cols, "SOUND AND VIBRATION" if Maps.phone else "SOUND")
	_slider(a, "MUSIC", "music")
	_slider(a, "SOUND EFFECTS", "sound")
	if Maps.phone:
		a.add_child(_text("VIBRATION", 21, Kit.TEXT))
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 12)
		a.add_child(pair)
		for on in [true, false]:
			var b := _button("ON" if on else "OFF", _set_vibration.bind(on), 0, 56)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pair.add_child(b)
			_switch.append(b)
	var space := Control.new()
	space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	a.add_child(space)
	a.add_child(_button("SET EVERYTHING BACK TO NORMAL", _reset, 0, 56))

	if Maps.phone:
		var b := _panel(cols, "TOUCH CONTROLS")
		_slider(b, "STICK SENSITIVITY", "sense")
		_slider(b, "STICK SIZE", "stick")
		_slider(b, "BUTTON SIZE", "button")
		var gap := Control.new()
		gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_child(gap)
		b.add_child(_button("MOVE THE BUTTONS", _open_mover, 0, 64, true))
	else:
		var empty := Control.new()
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cols.add_child(empty)
	_show_values()


func _exit_tree() -> void:
	Settings.save()


func close() -> void:
	if _mover:
		_close_mover()
	else:
		closed.emit()


func _set_vibration(on: bool) -> void:
	Settings.change("vibration", on)
	Settings.buzz(120, 0.8)
	_show_values()


func _reset() -> void:
	Settings.reset()
	_show_values()


func _show_values() -> void:
	for b in _bars:
		b[1].text = "%d%%" % Settings.percent(b[2])
		b[0].queue_redraw()
	for i in _switch.size():
		var on: bool = Settings.values["vibration"] == (i == 0)
		for state in ["normal", "hover", "pressed"]:
			_switch[i].add_theme_stylebox_override(state, Kit.box(Color(0.16, 0.13, 0.14, 0.96) if on else Kit.PANEL, Kit.FIRE if on else Kit.LINE, 4 if on else 2, 12))


# ---------------------------------------------------------------- pieces

func _text(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", Kit.FONT)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_constant_override("outline_size", 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, action: Callable, w: int, h: int, main := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, h)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", Kit.FONT)
	b.add_theme_font_size_override("font_size", 23)
	b.add_theme_stylebox_override("normal", Kit.box(Kit.FIRE if main else Kit.PANEL, Color(0, 0, 0, 0) if main else Kit.LINE))
	b.add_theme_stylebox_override("hover", Kit.box(Kit.FIRE.lightened(0.2) if main else Color(0.08, 0.17, 0.31, 0.95), Color(0, 0, 0, 0) if main else Kit.CYAN))
	b.add_theme_stylebox_override("pressed", Kit.box(Kit.FIRE.darkened(0.2) if main else Color(0.1, 0.27, 0.44, 0.95), Color(0, 0, 0, 0) if main else Kit.CYAN))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, Kit.NAVY if main else Kit.TEXT)
	b.pressed.connect(action)
	return b


func _panel(parent: Control, heading: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := Kit.box(Kit.PANEL, Kit.LINE, 2, 22)
	sb.set_content_margin_all(24)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	v.add_child(_text(heading, 26, Kit.CYAN))
	return v


## Name and value, and under it:  -  a bar to tap or drag  +
func _slider(parent: Control, title: String, key: String) -> void:
	var head := HBoxContainer.new()
	parent.add_child(head)
	var l := _text(title, 21, Kit.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var value := _text("", 21, Kit.AMBER)
	head.add_child(value)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	parent.add_child(row)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(120, 56)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.draw.connect(func(): Kit.blocks(bar, Vector2(0, 13), Vector2(bar.size.x - 14, 30), 10, int(Settings.values[key]) / 10.0, Kit.FIRE))
	bar.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed or e is InputEventMouseMotion and e.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_choose(key, roundi(e.position.x / bar.size.x * 10.0)))
	row.add_child(_button("-", func(): _choose(key, int(Settings.values[key]) - 1), 64, 56))
	row.add_child(bar)
	row.add_child(_button("+", func(): _choose(key, int(Settings.values[key]) + 1), 64, 56))
	_bars.append([bar, value, key])


func _choose(key: String, v: int) -> void:
	v = clampi(v, 0, 10)
	if v == int(Settings.values[key]):
		return
	Settings.change(key, v)
	if key == "sound":
		Settings.try_sound()
	_show_values()


# ---------------------------------------------------------------- moving the buttons

func _open_mover() -> void:
	_mover = CanvasLayer.new()                 # not inside the page: that one stays away from the camera hole
	_mover.layer = 60
	add_child(_mover)
	var back := ColorRect.new()
	back.color = Color(0.03, 0.06, 0.13)
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mover.add_child(back)
	_over = Control.new()
	_over.set_anchors_preset(Control.PRESET_FULL_RECT)
	_over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_over.draw.connect(_draw_taken)
	_mover.add_child(_over)
	_touch = TouchControls.new()
	_touch.used = true
	_touch.show_all = true
	_mover.add_child(_touch)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.offset_top = -40
	box.offset_bottom = -40
	box.add_theme_constant_override("separation", 12)
	_mover.add_child(box)
	_middle = box
	_says = _text("", 23, Kit.TEXT)
	_says.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_says.custom_minimum_size.x = 380
	box.add_child(_says)
	box.add_child(_button("DONE", _close_mover, 0, 62, true))
	box.add_child(_button("BACK TO NORMAL", func():
		Settings.places = {}
		Settings.changes += 1
		_tell(), 0, 56))
	_tell()


func _close_mover() -> void:
	_held = ""
	_mover.queue_free()
	_mover = null
	Settings.save()


func _tell(text := "Drag a stick or a button to its new place", col := Kit.TEXT) -> void:
	_says.text = text
	_says.add_theme_color_override("font_color", col)


## Places that belong to the bars, the score with the pause button, the guns, and the soldier in the middle.
func _taken() -> Array:
	var w := _over.size.x
	return [[Rect2(168, 12, 288, 176), "HEALTH AND MAP"], [Rect2(w / 2.0 - 130, 8, 262, 48), "SCORE"], [Rect2(w - 508, 10, 340, 84), "GUNS"], [_middle.get_global_rect(), ""]]


func _draw_taken() -> void:
	for t in _taken():
		if t[1] != "":
			_over.draw_style_box(Kit.box(Color(0.07, 0.13, 0.24, 0.7), Color(Kit.LINE, 0.7)), t[0])
			_over.draw_string(Kit.FONT, t[0].position + Vector2(0, t[0].size.y / 2.0 + 7), t[1], HORIZONTAL_ALIGNMENT_CENTER, t[0].size.x, 18, Kit.MUTED)


## name -> [centre, radius] of everything that can be moved
func _controls() -> Dictionary:
	var all: Dictionary = _touch._buttons()
	var r: float = TouchControls.STICK_R * Settings.stick_size
	all["move"] = [_touch._move_c(), r]
	all["aim"] = [_touch._aim_c(), r]
	return all


func _fits(control: String) -> bool:
	var all := _controls()
	var c: Vector2 = all[control][0]
	var r: float = all[control][1]
	for other in all:
		if other != control and c.distance_to(all[other][0]) < r + all[other][1] - 4.0:
			return false
	for t in _taken():
		var box: Rect2 = t[0]
		if c.distance_to(c.clamp(box.position, box.end)) < r * 0.9:
			return false
	# running stays on the left half, aiming on the right half
	return not (control == "move" and c.x > _over.size.x * 0.42) and not (control == "aim" and c.x < _over.size.x * 0.58)


func _input(event: InputEvent) -> void:
	if _mover == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var all := _controls()
			for k in all:
				if event.position.distance_to(all[k][0]) <= all[k][1]:
					_held = k
					_from = Settings.places.get(k, Vector2.ZERO)
					_grip = event.position
					_tell()
		elif _held != "":
			if _fits(_held):
				_tell("Good! Tap DONE when you are ready", Kit.GOOD)
			else:
				_move_held(_from)
				_tell("There is no room at that place", Kit.RED)
			_held = ""
	elif event is InputEventMouseMotion and _held != "":
		_move_held(_from + event.position - _grip)


func _move_held(by: Vector2) -> void:
	Settings.places.erase(_held)
	if by != Vector2.ZERO:
		var normal: Vector2 = _controls()[_held][0]
		Settings.places[_held] = by
		Settings.places[_held] = _controls()[_held][0] - normal      # it stops at the edge of the screen
	Settings.changes += 1
