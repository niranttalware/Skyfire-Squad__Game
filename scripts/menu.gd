extends CanvasLayer
## Menus, built in code: home, my soldier, match setup (mode, map, rules), join a room, lobby, controls, credits.
## Colours and boxes come from ui_kit.gd.

const Maps := preload("res://scripts/map2d.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Weapons := preload("res://scripts/weapons.gd")
const SoldierRig := preload("res://scripts/soldier_rig.gd")
const Kit := preload("res://scripts/ui_kit.gd")
const King := preload("res://scripts/king.gd")
const ACCENT := Kit.FIRE
const HEAD := Kit.CYAN             # small headings
const DARK := Kit.PANEL
const LOGO := 124                 # letter size of the title
const FONT := "res://assets2d/ui/Barlow-Bold.ttf"

static var random_map := false
static var after_practice := false    # the practice ended with PLAY A MATCH
static var _last_alone := 0           # the mode you chose last on each page
static var _last_team := 1

var message := ""
var _root: Control
var _page: Control
var _soldier
var _sky: ColorRect
var _t := 0.0
var _online := false
var _name_edit: LineEdit
var _ip_edit: LineEdit
var _rooms_box: VBoxContainer
var _status: Label
var _cards := []
var _players_box: VBoxContainer     # lobby page only
var _lobby_info: Label
var _lobby_help: VBoxContainer
var _help_mode := -1
var _start_btn: Button
var _map_pic: TextureRect
var _scene: Control                 # islands and the ring behind the soldier
var _islands := []
var _stage := 0.68                  # where the soldier stands, part of the screen width
var _lower := 0.0                  # home page: soldier and ring stand lower, away from your name
var _mode_rows := {}                # mode -> its button
var _map_info: Label               # heading above the maps: what the chosen one is like
var _times: HBoxContainer           # the match time buttons
var _gun_bars: Control
var _pics := {}                     # keeps pictures loaded while they are drawn


func _ready() -> void:
	_sky = ColorRect.new()
	_sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sky := ShaderMaterial.new()
	sky.shader = load("res://shaders/menu_sky.gdshader")
	sky.set_shader_parameter("noise_tex", Maps.make_noise_texture())
	_sky.material = sky
	add_child(_sky)
	_make_islands()
	_scene = Control.new()
	_scene.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scene.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scene.draw.connect(_draw_scene)
	add_child(_scene)
	_soldier = PlayerScript.new()
	_soldier.peer_id = 1
	_soldier.set_physics_process(false)
	_soldier.on_floor = false          # hovering on the jetpack
	_soldier.jetting = true
	_soldier.scale = Vector2(3.6, 3.6)
	add_child(_soldier)
	_soldier.tint = 1
	_dress()
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = _make_theme()
	add_child(_root)
	_keep_clear()
	get_viewport().size_changed.connect(_keep_clear)
	if OS.has_feature("mobile"):                # a turned phone has its camera hole on the other side, with the same size
		var look := Timer.new()
		look.timeout.connect(_keep_clear)
		add_child(look)
		look.start(0.5)
	Network.rooms_changed.connect(_refresh_rooms)
	Network.lobby_changed.connect(_on_lobby_changed)
	if after_practice:
		after_practice = false
		_show_battle(false)
	elif message != "":
		_show_join()
		_status.text = message
	else:
		_show_home()


## Keeps the pages away from the camera hole and the round corners of a phone.
func _keep_clear() -> void:
	if not OS.has_feature("mobile"):
		return
	var win := Vector2(DisplayServer.window_get_size())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0.0 or win.x <= 0.0:
		return
	var k := get_viewport().get_visible_rect().size.x / win.x
	_root.offset_left = clampf(safe.position.x * k - 20.0, 0.0, 90.0)      # pages have a border of their own
	_root.offset_right = -clampf((win.x - safe.end.x) * k - 20.0, 0.0, 90.0)


func _process(delta: float) -> void:
	_t += delta
	var vs := get_viewport().get_visible_rect().size
	var mat: ShaderMaterial = _sky.material
	mat.set_shader_parameter("aspect", vs.x / vs.y)
	_scene.queue_redraw()
	_soldier.position = Vector2(vs.x * _stage, vs.y - 285 + _lower + sin(_t * 1.6) * 9.0)
	_soldier.aim = -0.12 + sin(_t * 0.8) * 0.07


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_show_home()


## Dark floating islands in front of the horizon: [place on the screen, size, outline, speed]
func _make_islands() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for d in [[Vector2(0.50, 0.30), 0.42, 0.9], [Vector2(0.93, 0.62), 0.75, 0.7], [Vector2(0.40, 0.72), 0.6, 1.1], [Vector2(0.27, 0.90), 1.1, 0.5]]:
		var w := 190.0
		var top := PackedVector2Array()
		var low := PackedVector2Array()
		for i in 13:
			var x := lerpf(-w, w, i / 12.0)
			top.append(Vector2(x, rng.randf_range(-7, 5)))
			var deep := (1.0 - pow(absf(x) / w, 1.6)) * rng.randf_range(70, 135)
			low.append(Vector2(x * 0.96, 8.0 + deep))
		var all := top.duplicate()
		for i in range(12, -1, -1):
			all.append(low[i])
		_islands.append([d[0], d[1], all, top, d[2]])


func _draw_scene() -> void:
	var vs := _scene.size
	for isl in _islands:
		var at: Vector2 = isl[0] * vs + Vector2(sin(_t * 0.21 * isl[4]) * 14.0, sin(_t * 0.6 * isl[4] + isl[1] * 9.0) * 7.0)
		_scene.draw_set_transform(at, 0.0, Vector2.ONE * float(isl[1]))
		_scene.draw_colored_polygon(isl[2], Color(0.035, 0.07, 0.15))
		_scene.draw_polyline(isl[3], Color(1.0, 0.62, 0.35, 0.9), 4.0, true)
		# a small base with a beacon
		for r in [Rect2(-70, -34, 52, 34), Rect2(-12, -78, 26, 80), Rect2(20, -24, 74, 26)]:
			_scene.draw_rect(r, Color(0.035, 0.07, 0.15))
		for i in 5:
			_scene.draw_rect(Rect2(-62 + i * 34, -18, 9, 6), Color(Kit.CYAN, 0.85))
		_scene.draw_line(Vector2(1, -78), Vector2(1, -112), Color(0.035, 0.07, 0.15), 4.0)
		_scene.draw_circle(Vector2(1, -114), 5.0, Color(Kit.FIRE, 0.35 + 0.65 * maxf(0.0, sin(_t * 2.4 + isl[1] * 5.0))))
	_scene.draw_set_transform(Vector2.ZERO)
	if _soldier.visible:                       # a slowly turning ring behind the soldier
		var c := Vector2(vs.x * _stage, vs.y * 0.5 - 20 + _lower)
		_scene.draw_circle(c, 232.0, Color(Kit.CYAN, 0.07))
		for i in 6:
			_scene.draw_arc(c, 232.0, _t * 0.12 + i * TAU / 6.0, _t * 0.12 + i * TAU / 6.0 + 0.8, 20, Color(Kit.CYAN, 0.75), 4.0, true)
		for i in 3:
			_scene.draw_arc(c, 250.0, -_t * 0.2 + i * TAU / 3.0, -_t * 0.2 + i * TAU / 3.0 + 0.5, 16, Color(Kit.FIRE, 0.9), 7.0, true)


# ---------------------------------------------------------------- pages

func _new_page(with_soldier: bool, keep_room := false) -> void:
	if not keep_room:
		Network.close_connection()       # going back leaves the room / stops joining
	if _page:
		_page.queue_free()
	Network.stop_discovery()
	_rooms_box = null
	_status = null
	_cards = []
	_mode_rows = {}
	_gun_bars = null
	_stage = 0.68
	_lower = 0.0
	_players_box = null
	_lobby_info = null
	_start_btn = null
	_map_pic = null
	_soldier.visible = with_soldier
	_page = Control.new()
	_page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_page)
	if not with_soldier:
		var shade := ColorRect.new()
		shade.color = Color(0.02, 0.04, 0.1, 0.5)
		shade.set_anchors_preset(Control.PRESET_FULL_RECT)
		shade.offset_left = -100          # also beside the camera hole
		shade.offset_right = 100
		_page.add_child(shade)


func _show_home() -> void:
	_save_name()
	_new_page(true)
	_lower = 48.0
	_add_logo(Vector2(56, 30))
	var box := VBoxContainer.new()
	box.position = Vector2(56, 232)
	box.add_theme_constant_override("separation", 11)
	_page.add_child(box)
	box.add_child(_menu_button("SOLO BATTLE", "You alone against the computer", "icons/singleplayer.png", _show_battle.bind(false), true))
	box.add_child(_menu_button("TEAM BATTLE", "You and computer team mates", "icons/multiplayer.png", _show_battle.bind(true)))
	box.add_child(_menu_button("MULTIPLAYER", "Play with friends on Wi-Fi or hotspot", "ui/wifi.svg", _show_join))
	box.add_child(_menu_button("MY SOLDIER", "Change your name, soldier and gun", "icons/star.png", _show_soldier))
	_profile_chip()
	_gear_button()
	Progress.today()
	_missions_button()
	if Settings.offer_practice:
		_offer_practice()
	elif Progress.level() > Progress.seen_level:
		_congratulate()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var small := [["PRACTICE", _start_practice], ["CONTROLS", _show_controls], ["CREDITS", _show_credits]]
	if not OS.has_feature("mobile"):
		small.append(["QUIT", func(): get_tree().quit()])
	for it in small:
		var b := _button(it[0], it[1], false, 0, 56)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 20)
		row.add_child(b)
	var ver := _label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 15, Kit.MUTED)
	ver.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	ver.offset_left = 58
	ver.offset_top = -40
	_page.add_child(ver)


## The name of the game: SKY in icy blue, FIRE like a flame, SQUAD between two stripes under it.
func _add_logo(at: Vector2) -> void:
	var f := Kit.title_font()
	var sky := f.get_string_size("SKY", HORIZONTAL_ALIGNMENT_LEFT, -1, LOGO).x
	var all := sky + f.get_string_size("FIRE", HORIZONTAL_ALIGNMENT_LEFT, -1, LOGO).x
	var words := [["SKY", 0.0, "ffffff", "9fe2ff", "2492f0"], ["FIRE", sky, "fff2a0", "ffac1c", "f5300f"]]
	var back := Control.new()
	back.position = at
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.draw.connect(func():
		for w in words:                       # thick dark edge, deeper at the bottom
			for d in [9, 5, 0]:
				back.draw_string_outline(f, Vector2(w[1], 104 + d), w[0], HORIZONTAL_ALIGNMENT_LEFT, -1, LOGO, 22, Kit.NAVY)
		var wide := f.get_string_size("SQUAD", HORIZONTAL_ALIGNMENT_LEFT, -1, 50).x + 4 * 16.0
		var x := (all - wide) / 2.0
		for side in [[0.0, x - 24.0, Kit.CYAN], [all - 12.0, x + wide + 24.0, Kit.FIRE]]:
			for y in [[143.0, 6.0, 1.0], [155.0, 3.0, 0.6]]:
				var a := Vector2(side[0], y[0])
				var b := Vector2(side[1], y[0])
				var h := Vector2(0, y[1])
				var lean := Vector2(-y[1] * 0.2, 0)
				var c := Color(side[2], y[2])
				var none := Color(side[2], 0.0)
				back.draw_polygon(PackedVector2Array([a, b, b + h + lean, a + h + lean]), PackedColorArray([none, c, c, none]))
		for letter in "SQUAD":
			back.draw_string_outline(f, Vector2(x, 169), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, 14, Kit.NAVY)
			back.draw_string(f, Vector2(x, 169), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, Color.WHITE)
			x += f.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 50).x + 16.0)
	_page.add_child(back)
	for w in words:
		var front := Control.new()
		front.position = at
		front.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/logo.gdshader")
		for i in 3:
			mat.set_shader_parameter(["top", "mid", "low"][i], Color(w[2 + i]))
		front.material = mat
		front.draw.connect(func(): front.draw_string(f, Vector2(w[1], 104), w[0], HORIZONTAL_ALIGNMENT_LEFT, -1, LOGO, Color.WHITE))
		_page.add_child(front)


## Big button of the home page: picture, name and one line of explanation.
func _menu_button(text: String, info: String, icon: String, action: Callable, main := false) -> Button:
	var b := _button("", action, main, 440, 80)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 24
	row.add_theme_constant_override("separation", 20)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var pic := TextureRect.new()
	pic.texture = load("res://assets2d/" + icon)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = Vector2(46, 46)
	pic.modulate = Kit.NAVY if main else Kit.CYAN
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(pic)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -3)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	for l in [_label(text, 29, Kit.NAVY if main else Kit.TEXT), _label(info, 19, Color(Kit.NAVY, 0.85) if main else Kit.MUTED)]:
		l.add_theme_constant_override("outline_size", 0)
		v.add_child(l)
	return b


func _dress() -> void:
	_soldier.skin = Network.skin
	_soldier.flame = Network.flame
	_soldier.slots = [Weapons.START_CHOICES[Network.start_gun], Weapons.PISTOL]
	_soldier.slot = 0


## Top right of the home page: who you are. Only to look at, MY SOLDIER changes it.
func _profile_chip() -> void:
	var b := Panel.new()
	b.add_theme_stylebox_override("panel", _sb(DARK, 12, Kit.LINE))
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	b.offset_left = -316
	b.offset_right = -36
	b.offset_top = 28
	b.offset_bottom = 112
	_page.add_child(b)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 14
	row.offset_right = -14
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	row.add_child(_portrait(Network.skin, 70))
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	var who := _label(Network.player_name, 24, Kit.TEXT)
	who.clip_text = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(who)
	var at := Progress.place(Progress.xp)
	v.add_child(_label("LEVEL %d  %s" % [at[0], Progress.rank(at[0])], 18, Kit.CYAN))
	var bar := Control.new()
	bar.custom_minimum_size.y = 12
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.draw.connect(func(): Kit.blocks(bar, Vector2(0, 4), Vector2(bar.size.x, 8), 12, float(at[1]) / at[2], Kit.FIRE))
	v.add_child(bar)


func _pic(path: String) -> Texture2D:
	if not _pics.has(path):
		_pics[path] = load(path)
	return _pics[path]


## Head and helmet of a soldier in a picture frame.
func _portrait(look: int, size: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(size, size)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var cloth: Color = _soldier.player_color().lerp(SoldierRig.OLIVE, 0.25)
	c.draw.connect(func():
		var side := minf(c.size.x, c.size.y)
		var box := Rect2((c.size - Vector2(side, side)) / 2.0, Vector2(side, side))
		c.draw_circle(c.size / 2.0, side * 0.48, Color(Kit.CYAN, 0.12))
		c.draw_texture_rect(_pic(SoldierRig.DIR % ("head%d" % look)), box, false)
		c.draw_texture_rect(_pic(SoldierRig.DIR % ("hat%d" % look)), box, false, cloth))
	return c


## Your name, your soldier and the gun it holds on the home page. The soldier on the left shows every choice at once.
func _show_soldier() -> void:
	_save_name()
	_new_page(true)
	_stage = 0.21
	_header("MY SOLDIER")
	var panel := Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.anchor_left = 0.42
	panel.offset_right = -32
	panel.offset_top = 22
	panel.offset_bottom = -22
	_page.add_child(panel)
	var hold := HBoxContainer.new()
	hold.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(hold)
	var v := _panel_box(hold)
	v.add_theme_constant_override("separation", 8)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	v.add_child(row)
	var l := _label("YOUR NAME", 20, HEAD)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	_name_edit = LineEdit.new()
	_name_edit.text = Network.player_name
	_name_edit.max_length = 16
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size.y = 50
	_name_edit.add_theme_font_size_override("font_size", 22)
	row.add_child(_name_edit)

	v.add_child(_label("SOLDIER", 20, HEAD))
	var looks := _grid(6)
	looks.size_flags_stretch_ratio = 2.1
	v.add_child(looks)
	var gun_row := HBoxContainer.new()
	gun_row.add_theme_constant_override("separation", 14)
	gun_row.add_child(_label("HOME PAGE GUN", 20, HEAD))
	gun_row.add_child(_label("In a match everybody gets a random gun", 17, Kit.MUTED))
	v.add_child(gun_row)
	var guns := _grid(6)
	v.add_child(guns)
	var flame_row := HBoxContainer.new()
	flame_row.add_theme_constant_override("separation", 14)
	flame_row.add_child(_label("JETPACK FLAME", 20, HEAD))
	flame_row.add_child(_label("In team battles all flames are orange", 17, Kit.MUTED))
	var flames := _grid(8)
	var flame_cards := []
	var look_cards := []
	var gun_cards := []
	var mark := func():
		for i in look_cards.size():
			_mark(look_cards[i], i == Network.skin)
		for i in gun_cards.size():
			_mark(gun_cards[i], i == Network.start_gun)
		for i in flame_cards.size():
			_mark(flame_cards[i], i == Network.flame)
		_dress()
		_gun_bars.queue_redraw()
	for i in SoldierRig.LOOKS:
		var card := _card(_portrait(i, 40), SoldierRig.LOOK_NAMES[i], func():
			if Progress.is_open("skin", i):
				Network.skin = i
				Network.save_profile()
				mark.call())
		if not Progress.is_open("skin", i):
			_lock(card, Progress.opens_at("skin", i))
		look_cards.append(card)
		looks.add_child(card)
	for i in Weapons.START_CHOICES.size():
		var gun: Dictionary = Weapons.LIST[Weapons.START_CHOICES[i]]
		var pic := TextureRect.new()
		pic.texture = load(gun["tex"])
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var card := _card(pic, String(gun["name"]).to_upper(), func():
			Network.start_gun = i
			Network.save_profile()
			mark.call())
		gun_cards.append(card)
		guns.add_child(card)
	_gun_bars = Control.new()
	_gun_bars.custom_minimum_size.y = 38
	_gun_bars.draw.connect(_draw_gun_bars)
	v.add_child(_gun_bars)
	v.add_child(flame_row)
	v.add_child(flames)
	for i in SoldierRig.FLAME_NAMES.size():
		var card := _card(_flame_pic(i), SoldierRig.FLAME_NAMES[i], func():
			if Progress.is_open("flame", i):
				Network.flame = i
				Network.save_profile()
				mark.call())
		if not Progress.is_open("flame", i):
			_lock(card, Progress.opens_at("flame", i))
		(card.get_child(1) as Label).add_theme_font_size_override("font_size", 15)
		flame_cards.append(card)
		flames.add_child(card)
	v.add_child(_button("DONE", _show_home, true, 0, 56))
	mark.call()


func _grid(columns: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.size_flags_vertical = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 10)
	g.add_theme_constant_override("v_separation", 8)
	return g


## A picture with a name under it, to choose from.
func _card(pic: Control, text: String, action: Callable) -> Button:
	var b := _button("", action, false, 0, 0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.offset_left = 8
	pic.offset_right = -8
	pic.offset_top = 5
	pic.offset_bottom = -28
	b.add_child(pic)
	var l := _label(text, 18, Kit.TEXT)
	l.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_top = -29
	l.offset_bottom = -4
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_child(l)
	return b


func _mark(b: Button, on: bool) -> void:
	var sb := _sb(Color(0.16, 0.13, 0.14, 0.96) if on else DARK, 12, ACCENT if on else Kit.LINE, 4 if on else 2)
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, sb)


## How strong, how fast and how far the chosen gun shoots.
func _draw_gun_bars() -> void:
	var gun: Dictionary = Weapons.LIST[Weapons.START_CHOICES[Network.start_gun]]
	var w := (_gun_bars.size.x - 40.0) / 3.0
	var values := [["DAMAGE", sqrt(gun["damage"] * gun["pellets"] / 84.0)], ["SPEED", sqrt(0.08 / gun["interval"])], ["RANGE", gun["speed"] * gun["life"] / 1710.0]]
	for i in 3:
		var x := i * (w + 20.0)
		_gun_bars.draw_string(Kit.FONT, Vector2(x, 14), values[i][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Kit.MUTED)
		Kit.blocks(_gun_bars, Vector2(x, 21), Vector2(w, 14), 10, clampf(values[i][1], 0.1, 1.0), Kit.FIRE)


func _arrow(side: int, action: Callable, w: int, h: int) -> Button:
	var b := _button("", action, false, w, h)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.draw.connect(func():
		var c := b.size / 2
		b.draw_colored_polygon(PackedVector2Array([c + Vector2(9 * side, 0), c + Vector2(-7 * side, -11), c + Vector2(-7 * side, 11)]), ACCENT))
	return b


func _header(text: String) -> void:
	var row := HBoxContainer.new()
	row.position = Vector2(32, 18)
	row.add_theme_constant_override("separation", 22)
	_page.add_child(row)
	row.add_child(_button("BACK", _show_home, false, 140, 56))
	row.add_child(_title(text))


## Solo page: everybody fights alone. Team page: you have computer team mates.
func _show_battle(team: bool) -> void:
	GameRules.mode = _last_team if team else _last_alone
	_show_setup(false)


func _show_setup(online: bool) -> void:
	_save_name()
	_online = online
	_new_page(false)
	var team := GameRules.is_team_mode()
	_header("CREATE ROOM" if online else ("TEAM BATTLE" if team else "SOLO BATTLE"))
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 84
	cols.offset_bottom = -22
	cols.add_theme_constant_override("separation", 20)
	_page.add_child(cols)

	# left: the mode
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 316
	left.add_theme_constant_override("separation", 8)
	cols.add_child(left)
	for group in [["EVERYONE ALONE", GameRules.ALONE_MODES], ["IN TEAMS", GameRules.TEAM_MODES]]:
		if online or group[1] == (GameRules.TEAM_MODES if team else GameRules.ALONE_MODES):
			left.add_child(_label(group[0] if online else "MODE", 20, HEAD))
			for i in group[1]:
				left.add_child(_mode_row(i, online))

	# middle: the map
	var middle := VBoxContainer.new()
	middle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	middle.add_theme_constant_override("separation", 8)
	cols.add_child(middle)
	_map_info = _label("", 20, HEAD)
	_map_info.clip_text = true
	_map_info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	middle.add_child(_map_info)
	var grid := _grid(3)
	middle.add_child(grid)
	for i in Maps.MAPS.size() + 1:
		grid.add_child(_map_card(i))
	_mark_cards()
	var time_row := HBoxContainer.new()
	time_row.custom_minimum_size.y = 42
	middle.add_child(time_row)
	var time_word := _label("MATCH TIME", 20, HEAD)
	time_word.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_word.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_row.add_child(time_word)
	var drop := _check("Airdrop", GameRules.airdrop, func(on): GameRules.airdrop = on)
	time_row.add_child(drop)
	_times = HBoxContainer.new()
	_times.add_theme_constant_override("separation", 10)
	middle.add_child(_times)

	# right: how it is played, the other rules, and start
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 384
	side.add_theme_constant_override("separation", 8)
	cols.add_child(side)
	side.add_child(_label("HOW TO PLAY", 20, HEAD))
	var box := _panel_box(side, 16)
	box.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 5)
	var help := VBoxContainer.new()
	help.size_flags_vertical = Control.SIZE_EXPAND_FILL
	help.add_theme_constant_override("separation", 5)
	box.add_child(help)
	var after := [func(): drop.visible = GameRules.mode in GameRules.AIRDROP_MODES]      # what has to change when another mode is chosen
	if online:                            # in a room the host chooses the players in the lobby
		var note := _label("Next you wait in the room for your friends.", 19, Kit.MUTED)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(note)
	else:
		GameRules.bot_count = clampi(GameRules.bot_count, 1, Network.MAX_PLAYERS - 1)
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 6)
		box.add_child(line)
		var words := VBoxContainer.new()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		words.add_theme_constant_override("separation", -2)
		line.add_child(words)
		words.add_child(_label("PLAYERS", 20, HEAD))
		var who := _label("", 18, Kit.MUTED)
		words.add_child(who)
		var number := _label("", 28, Kit.TEXT)
		number.custom_minimum_size.x = 38
		number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		number.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var show := func():
			var all := GameRules.bot_count + 1
			number.text = str(all)
			if GameRules.mode == GameRules.MODE_ZOMBIES:
				who.text = "You and %d helper%s" % [all - 1, "" if all == 2 else "s"]
			elif GameRules.is_team_mode():
				who.text = "%d against %d" % [ceili(all / 2.0), all / 2]
			else:
				who.text = "You against %d" % (all - 1)
		var step := func(d: int):
			GameRules.bot_count = clampi(GameRules.bot_count + d, 1, Network.MAX_PLAYERS - 1)
			show.call()
		line.add_child(_arrow(-1, step.bind(-1), 58, 56))
		line.add_child(number)
		line.add_child(_arrow(1, step.bind(1), 58, 56))
		show.call()
		after.append(show)

		box.add_child(_label("DIFFICULTY", 20, HEAD))
		var levels := HBoxContainer.new()
		levels.add_theme_constant_override("separation", 8)
		box.add_child(levels)
		var info := _label("", 18, Kit.MUTED)
		box.add_child(info)
		var buttons := []
		var pick := func(d: int):
			GameRules.bot_difficulty = d
			info.text = GameRules.DIFFICULTY_INFO[d]
			for i in 3:
				_mark(buttons[i], i == d)
				buttons[i].add_theme_color_override("font_color", Kit.AMBER if i == d else Kit.TEXT)
		for i in 3:
			var b := _button(String(GameRules.DIFFICULTY_NAMES[i]).to_upper(), pick.bind(i), false, 0, 54)
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.add_theme_font_size_override("font_size", 20)
			buttons.append(b)
			levels.add_child(b)
		pick.call(GameRules.bot_difficulty)
	var checks := VBoxContainer.new()
	checks.add_theme_constant_override("separation", 0)
	box.add_child(checks)
	checks.add_child(_check("Unlimited jetpack", GameRules.unlimited_nitro, func(on): GameRules.unlimited_nitro = on))
	checks.add_child(_check("Unlimited ammo + grenades", GameRules.unlimited_ammo, func(on): GameRules.unlimited_ammo = on))
	if online:
		_status = _label("", 19, Kit.AMBER)
		_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(_status)
	side.add_child(_button("CREATE ROOM" if online else "START BATTLE", _start, true, 0, 68))

	var choose := func(i: int):
		GameRules.mode = i
		if GameRules.is_team_mode():
			_last_team = i
		else:
			_last_alone = i
		for k in _mode_rows:
			_mark(_mode_rows[k], k == i)
		_fill_help(help, i)
		_fill_times(help)
		for f in after:
			f.call()
	for i in _mode_rows:
		_mode_rows[i].pressed.connect(choose.bind(i))
	choose.call(GameRules.mode)


## How long the match takes. Zombie Survival has other choices than the rest.
func _fill_times(help: VBoxContainer) -> void:
	for c in _times.get_children():
		_times.remove_child(c)
		c.queue_free()
	for m in GameRules.time_choices():
		var b := _button(GameRules.time_text(m), func():
			GameRules.choose_minutes(m)
			_fill_help(help, GameRules.mode)
			_fill_times.call_deferred(help), false, 0, 54)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 20)
		var on: bool = m * 60.0 == GameRules.chosen_time()
		_mark(b, on)
		b.add_theme_color_override("font_color", Kit.AMBER if on else Kit.TEXT)
		_times.add_child(b)


## The name of the mode and three simple steps.
func _fill_help(box: VBoxContainer, mode: int, size := 19) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()
	box.add_child(_label(String(GameRules.MODE_NAMES[mode]).to_upper(), size + 5, Kit.AMBER))
	var steps: Array = GameRules.mode_help(mode)
	for i in steps.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		box.add_child(row)
		var n := _label(str(i + 1), size, Kit.FIRE)
		n.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		n.custom_minimum_size.x = 11
		row.add_child(n)
		var l := _label(steps[i], size, Kit.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_constant_override("line_spacing", -2)
		row.add_child(l)


func _mode_row(i: int, thin: bool) -> Button:
	var b := _button("", func(): pass, false, 0, 0 if thin else 96)
	if thin:
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mode_rows[i] = b
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 14
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var pic := Control.new()
	pic.custom_minimum_size = Vector2(42, 42)
	pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	pic.draw.connect(_draw_mode.bind(pic, i))
	row.add_child(pic)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", -4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	v.add_child(_label(String(GameRules.MODE_NAMES[i]).to_upper(), 19, Kit.TEXT))
	v.add_child(_label(GameRules.MODE_SHORT[i], 18, Kit.MUTED))
	return b


## A small picture for every mode.
func _draw_mode(c: Control, mode: int) -> void:
	var m := c.size / 2.0
	match mode:
		GameRules.MODE_TDM:
			for i in 2:
				var col: Color = PlayerScript.TEAM_COLORS[i]
				var x := m.x - 10 + i * 20
				c.draw_circle(Vector2(x, 13), 7.0, col)
				c.draw_colored_polygon(PackedVector2Array([Vector2(x - 9, 38), Vector2(x - 6, 23), Vector2(x + 6, 23), Vector2(x + 9, 38)]), col)
		GameRules.MODE_CTF:
			c.draw_line(Vector2(11, 3), Vector2(11, 40), Color.WHITE, 3.0)
			c.draw_colored_polygon(PackedVector2Array([Vector2(12, 4), Vector2(38, 9), Vector2(31, 16), Vector2(38, 25), Vector2(12, 23)]), PlayerScript.TEAM_COLORS[0])
		GameRules.MODE_RACE:
			c.draw_texture_rect(_pic("res://assets2d/guns2/smg.svg"), Rect2(1, 8, 40, 26), false)
		GameRules.MODE_ZOMBIES:
			c.draw_texture_rect(_pic("res://assets2d/soldier2/zhead0.svg"), Rect2(-3, -3, 48, 48), false)
		GameRules.MODE_KING:
			King.draw_crown(c, m, 1.35, Kit.AMBER)
		GameRules.MODE_LAST:
			c.draw_arc(m, 18.0, 0.0, TAU, 32, Color(0.74, 0.5, 1.0), 4.0, true)
			c.draw_circle(m + Vector2(0, -5), 4.5, Color.WHITE)
			c.draw_colored_polygon(PackedVector2Array([m + Vector2(-6, 11), m + Vector2(-4, 1), m + Vector2(4, 1), m + Vector2(6, 11)]), Color.WHITE)
		_:
			c.draw_texture_rect(_pic("res://assets2d/icons/target.png"), Rect2(1, 1, 40, 40), false, Kit.FIRE)


func _show_join() -> void:
	_save_name()
	_new_page(false)
	_header("MULTIPLAYER")
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 100
	cols.offset_bottom = -28
	cols.add_theme_constant_override("separation", 20)
	_page.add_child(cols)

	var left := _panel_box(cols)
	left.add_child(_label("YOUR NAME", 20, HEAD))
	_name_edit = LineEdit.new()
	_name_edit.text = Network.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size.y = 56
	left.add_child(_name_edit)
	left.add_child(_button("CREATE ROOM", func(): _show_setup(true), true, 0))
	var sep := Control.new()
	sep.custom_minimum_size.y = 12
	left.add_child(sep)
	left.add_child(_label("JOIN WITH HOST IP", 20, HEAD))
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "192.168.43.1"
	_ip_edit.custom_minimum_size.y = 56
	left.add_child(_ip_edit)
	left.add_child(_button("JOIN", func(): _join(_ip_edit.text), false, 0))
	_status = _label("", 20, Color(1, 0.8, 0.45))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_status)

	var right := _panel_box(cols)
	right.add_child(_label("ROOMS ON THIS WI-FI / HOTSPOT", 20, HEAD))
	_rooms_box = VBoxContainer.new()
	_rooms_box.add_theme_constant_override("separation", 10)
	right.add_child(_rooms_box)
	Network.start_discovery()
	_refresh_rooms()


## The waiting room. The host picks the settings and starts; friends see them and wait.
func _show_lobby() -> void:
	_new_page(false, true)
	var host := Network.is_host
	var top := HBoxContainer.new()
	top.position = Vector2(32, 18)
	top.add_theme_constant_override("separation", 22)
	_page.add_child(top)
	top.add_child(_button("LEAVE", _show_join, false, 140, 56))
	top.add_child(_title("YOUR ROOM" if host else "%s'S ROOM" % String(Network.lobby_names[0]).to_upper()))
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 92
	cols.offset_bottom = -24
	cols.add_theme_constant_override("separation", 20)
	_page.add_child(cols)

	_players_box = _panel_box(cols)
	_players_box.add_theme_constant_override("separation", 6)

	var right := _panel_box(cols)
	if host:
		var maps := Maps.MAPS.map(func(d): return String(d["name"]))
		var changed := func(i: int, rule: String):
			GameRules.set(rule, i)
			Network.update_lobby()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		right.add_child(row)
		row.add_child(_option("MAP", maps, GameRules.map_index, changed.bind("map_index")))
		row.add_child(_option("MODE", GameRules.MODE_NAMES, GameRules.mode, func(i: int):
			changed.call(i, "mode")
			_show_lobby.call_deferred()))              # other match times to choose from
		var counts := ["None"]
		for i in range(1, Network.MAX_PLAYERS):
			counts.append("Add %d" % i)
		var row2 := HBoxContainer.new()
		row2.add_theme_constant_override("separation", 12)
		right.add_child(row2)
		row2.add_child(_option("COMPUTERS", counts, GameRules.bot_count, changed.bind("bot_count")))
		row2.add_child(_option("THEIR LEVEL", GameRules.DIFFICULTY_NAMES, GameRules.bot_difficulty, changed.bind("bot_difficulty")))
		var times: Array = GameRules.time_choices()
		row2.add_child(_option("MATCH TIME", times.map(GameRules.time_text), maxi(0, times.find(int(GameRules.chosen_time() / 60.0))), func(i: int):
			GameRules.choose_minutes(times[i])
			_help_mode = -1
			Network.update_lobby()))
	_lobby_info = _label("", 20, Color(1, 1, 1, 0.85))
	_lobby_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_lobby_info)
	_lobby_help = VBoxContainer.new()
	_lobby_help.add_theme_constant_override("separation", 2)
	right.add_child(_lobby_help)
	_help_mode = -1
	_map_pic = TextureRect.new()               # the chosen map
	_map_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_map_pic.clip_contents = true
	_map_pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_pic.draw.connect(func(): _map_pic.draw_rect(Rect2(Vector2.ZERO, _map_pic.size), Kit.LINE, false, 3.0))
	right.add_child(_map_pic)
	if host:
		_start_btn = _button("START GAME", Network.start_match, true, 0, 76)
		_start_btn.add_theme_stylebox_override("disabled", _sb(Color(0.12, 0.18, 0.28, 0.95), 12, Kit.LINE))
		_start_btn.add_theme_color_override("font_disabled_color", Kit.MUTED)
		right.add_child(_start_btn)
		# the address changes when the hotspot is switched on after the room was made
		var timer := Timer.new()
		timer.wait_time = 2.0
		timer.autostart = true
		timer.timeout.connect(_refresh_lobby)
		_page.add_child(timer)
	_refresh_lobby()


func _on_lobby_changed() -> void:
	if is_instance_valid(_players_box):
		_refresh_lobby()
	else:
		_show_lobby()


func _refresh_lobby() -> void:
	if not is_instance_valid(_players_box) or Network.lobby_names.is_empty():
		return
	for c in _players_box.get_children():
		_players_box.remove_child(c)
		c.queue_free()
	var people := Network.lobby_names.size()
	var bots := mini(GameRules.bot_count, Network.MAX_PLAYERS - people)
	_players_box.add_child(_label("PLAYERS  %d/%d" % [people, Network.MAX_PLAYERS], 20, HEAD))
	for i in Network.MAX_PLAYERS:
		if i < people:
			_players_box.add_child(_slot(i, Network.lobby_names[i], "HOST" if i == 0 else "READY", Kit.FIRE if i == 0 else Kit.GOOD))
		elif i < people + bots:
			_players_box.add_child(_slot(i, "Computer", "CPU", Kit.CYAN))
		else:
			_players_box.add_child(_slot(i, "Waiting for a friend..." if i == people + bots else "Open", "", Color(0, 0, 0, 0)))
	var picture := "res://assets2d/maps/map%d.png" % GameRules.map_index
	if _map_pic.texture == null or _map_pic.texture.resource_path != picture:
		_map_pic.texture = load(picture)
	var look := GameRules.mode * 1000 + int(GameRules.chosen_time() / 60.0)
	if _help_mode != look:
		_help_mode = look
		_fill_help(_lobby_help, GameRules.mode, 19)
	if not Network.is_host:
		_lobby_info.text = "Waiting for the host to start the game...\nMAP:  %s      TIME:  %s\nCOMPUTER PLAYERS:  %s" % [
				Maps.MAPS[GameRules.map_index]["name"], GameRules.time_text(int(GameRules.chosen_time() / 60.0)).to_lower(),
				"%d (%s)" % [bots, GameRules.DIFFICULTY_NAMES[GameRules.bot_difficulty]] if bots > 0 else "None"]
		return
	var ips := Network.get_local_ips()
	if ips.is_empty():
		_lobby_info.text = "You are not on a network. Turn on your hotspot or Wi-Fi so friends can join."
	else:
		_lobby_info.text = "Friends on your hotspot or Wi-Fi open MULTIPLAYER and tap your room.\nHost IP:  %s" % "  or  ".join(ips.slice(0, 3))
	_start_btn.disabled = people + bots < 2
	_start_btn.text = "WAITING FOR A FRIEND" if _start_btn.disabled else "START GAME"


## One line of the player list.
func _slot(i: int, who: String, tag: String, col: Color) -> Control:
	var free := tag == ""
	var p := PanelContainer.new()
	var sb := _sb(Color(0.02, 0.05, 0.11, 0.35) if free else Color(0.09, 0.16, 0.29, 0.95), 10, Color(Kit.LINE, 0.35 if free else 1.0), 1)
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size.y = 58
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	p.add_child(row)
	var num := _label(str(i + 1), 20, Kit.MUTED if free else col)
	num.custom_minimum_size.x = 20
	row.add_child(num)
	var l := _label(who, 22 if not free else 20, Color(Kit.MUTED, 0.6) if free else Kit.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	if not free:
		row.add_child(_label(tag, 19, col))
	return p


func _show_settings() -> void:
	_save_name()
	_new_page(false)
	var page := preload("res://scripts/settings_page.gd").new()
	page.closed.connect(_show_home)
	_page.add_child(page)


## A cogwheel beside your name.
func _gear_button() -> void:
	var b := _button("", _show_settings, false, 84, 84)
	b.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	b.offset_left = -414
	b.offset_right = -330
	b.offset_top = 28
	b.offset_bottom = 112
	b.tooltip_text = "Settings"
	b.draw.connect(func():
		var c := b.size / 2.0
		var pts := PackedVector2Array()
		for i in 8:
			for d in [[-0.30, 19.0], [-0.17, 27.0], [0.17, 27.0], [0.30, 19.0]]:
				pts.append(c + Vector2.from_angle(i * TAU / 8.0 + d[0]) * d[1])
		b.draw_colored_polygon(pts, Kit.CYAN)
		b.draw_circle(c, 8.5, Kit.NAVY))
	_page.add_child(b)


func _start_practice() -> void:
	_save_name()
	Settings.offer_practice = false
	Settings.save()
	GameRules.start_practice()
	Network.start_offline()


## A box in the middle of the home page: a title, some lines and buttons. [text, action, main] each; all close it.
func _popup(title: String, lines: Array, buttons: Array) -> void:
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.04, 0.1, 0.75)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.offset_left = -100
	shade.offset_right = 100
	shade.z_index = 10
	_page.add_child(shade)
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(middle)
	var box := _panel_box(middle, 36)
	var head := _title(title)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	for line in lines:
		var l := _label(line[0], 24, line[1])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	for b in buttons:
		box.add_child(_button(b[0], func():
			shade.queue_free()
			b[1].call(), b[2], 460, 66))


## Only at the very first start of the game.
func _offer_practice() -> void:
	_popup("WELCOME, SOLDIER!", [["Learn to fly, aim and throw a grenade.\nIt takes about one minute.", Kit.TEXT]],
			[["START PRACTICE", _start_practice, true], ["NOT NOW", func():
				Settings.offer_practice = false
				Settings.save(), false]])


## The first look at the home page after a new level.
func _congratulate() -> void:
	var new := Progress.opened_between(Progress.seen_level, Progress.level())
	Progress.seen_level = Progress.level()
	Progress.save()
	var lines := [["You are now level %d,  %s" % [Progress.level(), Progress.rank(Progress.level())], Kit.TEXT]]
	for n in new:
		lines.append(["NEW:  " + n, Kit.AMBER])
	var buttons := [["OK", func(): pass, true]]
	if not new.is_empty():
		buttons = [["PUT IT ON", _show_soldier, true], ["LATER", func(): pass, false]]
	_popup("LEVEL UP!", lines, buttons)


# ---------------------------------------------------------------- level and missions

## Bottom right of the home page.
func _missions_button() -> void:
	var b := _button("", _show_missions, false, 0, 0)
	b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	b.offset_left = -316
	b.offset_right = -36
	b.offset_top = -112
	b.offset_bottom = -28
	_page.add_child(b)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(v)
	var done := Progress.missions_done()
	var l := _label("DAILY MISSIONS   %d / 3" % done, 23, Kit.GOOD if done == 3 else Kit.TEXT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	var bar := Control.new()
	bar.custom_minimum_size.y = 14
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.draw.connect(func():
		var w := (bar.size.x - 56.0) / 3.0
		for i in 3:
			Kit.blocks(bar, Vector2(20 + i * (w + 8), 0), Vector2(w, 14), 4, float(Progress.counts[i]) / Progress.missions[i][1], Kit.GOOD if Progress.counts[i] >= Progress.missions[i][1] else Kit.FIRE))
	v.add_child(bar)


func _show_missions() -> void:
	_save_name()
	Progress.today()
	_new_page(false)
	_header("MISSIONS AND LEVELS")
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 92
	cols.offset_bottom = -22
	cols.add_theme_constant_override("separation", 20)
	_page.add_child(cols)

	var left := _panel_box(cols, 22)
	var head := HBoxContainer.new()
	left.add_child(head)
	var l := _label("TODAY", 24, HEAD)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var mins := Progress.minutes_left()
	head.add_child(_label("New ones in %d h %d min" % [mins / 60, mins % 60], 19, Kit.MUTED))
	for i in 3:
		left.add_child(_mission_row(i))
	var all := Progress.missions_done() == 3
	var extra := _label("All three done!   +%d XP" % Progress.ALL_MISSIONS if all else "Do all three and get %d XP more" % Progress.ALL_MISSIONS, 20, Kit.GOOD if all else Kit.AMBER)
	extra.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	left.add_child(extra)

	var right := _panel_box(cols, 22)
	var at := Progress.place(Progress.xp)
	var top := HBoxContainer.new()
	right.add_child(top)
	var lv := _label("LEVEL %d   %s" % [at[0], Progress.rank(at[0])], 24, HEAD)
	lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(lv)
	top.add_child(_label("HIGHEST LEVEL" if at[0] == Progress.MAX_LEVEL else "%d / %d XP" % [at[1], at[2]], 19, Kit.MUTED))
	var bar := Control.new()
	bar.custom_minimum_size.y = 24
	bar.draw.connect(func(): Kit.blocks(bar, Vector2.ZERO, Vector2(bar.size.x - 8, 22), 20, float(at[1]) / at[2], Kit.FIRE))
	right.add_child(bar)
	right.add_child(_label("Kill %d     Headshot +%d     Match %d     Win +%d" % [Progress.KILL, Progress.HEADSHOT, Progress.FINISH, Progress.WIN], 18, Kit.MUTED))
	var grid := _grid(4)
	right.add_child(grid)
	for level in Progress.UNLOCKS:
		grid.add_child(_reward(level, Progress.UNLOCKS[level], at[0] >= level))


func _mission_row(i: int) -> Control:
	var m: Array = Progress.missions[i]
	var n: int = Progress.counts[i]
	var done: bool = n >= m[1]
	var p := PanelContainer.new()
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sb := _sb(Color(0.02, 0.05, 0.11, 0.7), 14, Kit.GOOD if done else Kit.LINE)
	sb.set_content_margin_all(16)
	p.add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var text := _label(m[3], 22, Kit.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(text)
	var bar := Control.new()
	bar.custom_minimum_size.y = 18
	bar.draw.connect(func(): Kit.blocks(bar, Vector2.ZERO, Vector2(bar.size.x - 8, 18), 16, float(n) / m[1], Kit.GOOD if done else Kit.FIRE))
	v.add_child(bar)
	var row := HBoxContainer.new()
	v.add_child(row)
	var state := _label("DONE" if done else "%d / %d" % [n, m[1]], 20, Kit.GOOD if done else Kit.MUTED)
	state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(state)
	row.add_child(_label("+%d XP" % m[2], 20, Kit.AMBER))
	return p


## A soldier or a flame that a level opens.
func _reward(level: int, what: Array, have: bool) -> Control:
	var p := Panel.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.add_theme_stylebox_override("panel", _sb(Color(0.02, 0.05, 0.11, 0.7), 12, Kit.AMBER if have else Kit.LINE))
	var pic := _portrait(what[1], 40) if what[0] == "skin" else _flame_pic(what[1])
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.offset_top = 6
	pic.offset_bottom = -30
	pic.modulate = Color.WHITE if have else Color(0.6, 0.62, 0.7)
	p.add_child(pic)
	var l := _label("OPEN" if have else "LEVEL %d" % level, 17, Kit.AMBER if have else Kit.MUTED)
	l.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	l.offset_top = -28
	l.offset_bottom = -4
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


func _flame_pic(i: int) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.material = CanvasItemMaterial.new()               # the picture is fire on black: only its light counts
	c.material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	c.draw.connect(func():
		var tex := _pic("res://assets2d/fx/flame_03.png")
		var from := Rect2(tex.get_size() * Vector2(0.28, 0.08), tex.get_size() * Vector2(0.44, 0.84))      # without the empty sides
		var h := c.size.y
		var box := Rect2(c.size.x / 2.0 - h * 0.3, 0, h * 0.6, h)
		var parts := 1 if i < SoldierRig.FLAMES.size() else 12           # the rainbow in stripes
		for s in parts:
			var y := float(s) / parts
			var col: Color = SoldierRig.FLAMES[i] if parts == 1 else Color.from_hsv(y * 0.9, 0.65, 1.0)
			for k in 2:
				c.draw_texture_rect_region(tex, Rect2(box.position + Vector2(0, h * y), Vector2(box.size.x, h / parts)),
						Rect2(from.position + Vector2(0, from.size.y * y), Vector2(from.size.x, from.size.y / parts)), col))
	return c


## Greys a card out and puts a lock on it.
func _lock(card: Button, level: int) -> void:
	card.get_child(0).modulate = Color(0.38, 0.4, 0.48)
	(card.get_child(1) as Label).text = "LEVEL %d" % level
	(card.get_child(1) as Label).add_theme_color_override("font_color", Kit.MUTED)
	var lock := Control.new()
	lock.set_anchors_preset(Control.PRESET_FULL_RECT)
	lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lock.draw.connect(func():
		var c := Vector2(lock.size.x - 17, 18)
		lock.draw_arc(c + Vector2(0, -2), 5.5, PI, TAU, 12, Kit.AMBER, 3.0, true)
		lock.draw_rect(Rect2(c + Vector2(-8, -2), Vector2(16, 12)), Kit.AMBER))
	card.add_child(lock)


func _show_controls() -> void:
	_save_name()
	_new_page(false)
	_header("CONTROLS")
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 100
	cols.offset_bottom = -28
	cols.add_theme_constant_override("separation", 20)
	_page.add_child(cols)
	for part in [["PC", [["A / D", "Run"], ["W or SPACE", "Jetpack"], ["S / R", "Crouch / reload"], ["MOUSE", "Aim"], ["LEFT CLICK", "Fire"], ["Q", "Swap weapon"], ["G / RIGHT CLICK", "Grenade"], ["T", "Change grenade / gas"], ["F", "Melee"], ["E", "Pick up weapon"], ["Z", "Scope zoom"], ["TAB", "Score table"], ["ESC", "Pause"]]],
			["PHONE", [["LEFT STICK", "Run, up to fly at any angle, down to crouch"], ["RIGHT STICK", "Aim, push far to fire"], ["TOP LEFT", "Zoom out and in"], ["TOP RIGHT", "Reload (not with unlimited ammo)"], ["GRENADE", "Throw a grenade"], ["KNIFE", "Hit someone close to you"], ["TAP THE GUNS", "Change gun"], ["TAP TOP GRENADE", "Change grenade / gas"], ["PICK UP", "Take the gun you stand on"]]]]:
		var box := _panel_box(cols)
		box.add_child(_label(part[0], 28, HEAD))
		for line in part[1]:
			var row := HBoxContainer.new()
			var key := _label(line[0], 21, Color.WHITE)
			key.custom_minimum_size.x = 210
			row.add_child(key)
			row.add_child(_label(line[1], 21, Color(1, 1, 1, 0.75)))
			box.add_child(row)


func _show_credits() -> void:
	_save_name()
	_new_page(false)
	_header("CREDITS")
	var cols := HBoxContainer.new()
	cols.set_anchors_preset(Control.PRESET_FULL_RECT)
	cols.offset_left = 32
	cols.offset_right = -32
	cols.offset_top = 100
	cols.offset_bottom = -28
	_page.add_child(cols)
	var box := _panel_box(cols)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	scroll.add_child(v)
	for part in [["SKYFIRE SQUAD", "Soldiers, weapons, maps, menus music and most sounds were made for this game."],
			["GUN AND EXPLOSION SOUNDS", "Michel Baradari, apollo-music.de. Licensed under Creative Commons Attribution 3.0 (creativecommons.org/licenses/by/3.0). Pitch and volume are changed in the game."],
			["EFFECTS AND ICONS", "Kenney, kenney.nl (Creative Commons Zero)"],
			["FONT", "Barlow, Copyright 2017 The Barlow Project Authors (github.com/jpt/barlow). SIL Open Font License 1.1, scripts.sil.org/OFL"],
			["GAME ENGINE", "This game uses Godot Engine, available under the following license:\n\n" + Engine.get_license_text()]]:
		v.add_child(_label(part[0], 21, HEAD))
		var l := _label(part[1], 20, Kit.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
		var gap := Control.new()
		gap.custom_minimum_size.y = 10
		v.add_child(gap)


# ---------------------------------------------------------------- actions

func _save_name() -> void:
	if is_instance_valid(_name_edit):
		var n := _name_edit.text.strip_edges()
		Network.player_name = n if n != "" else "Player"
		Network.save_profile()


func _start() -> void:
	_save_name()
	if random_map:
		GameRules.map_index = randi() % Maps.MAPS.size()
	if not _online:
		Network.start_offline()
		return
	var err := Network.host_game()
	if err != OK:
		_status.text = "Could not create room (error %d). Is another copy of the game hosting?" % err


func _join(ip: String) -> void:
	if ip.strip_edges() == "":
		_status.text = "Enter the host's IP address"
		return
	_save_name()
	var err := Network.join_game(ip)
	_status.text = "Connecting to %s..." % ip if err == OK else "Join failed (error %d)" % err


func _refresh_rooms() -> void:
	if not is_instance_valid(_rooms_box):
		return
	for c in _rooms_box.get_children():
		c.queue_free()
	if Network.rooms.is_empty():
		_rooms_box.add_child(_label("Searching for rooms...", 22, Color(1, 1, 1, 0.6)))
		var tip := _label("Join the same Wi-Fi or hotspot as your friend. If their room does not show up, turn off mobile data and VPN on this phone.", 20, Color(1, 1, 1, 0.6))
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_rooms_box.add_child(tip)
	for ip in Network.rooms:
		var r: Dictionary = Network.rooms[ip]
		var full: bool = r["players"] >= r["max"]
		var state := "FULL" if full else ("PLAYING" if r["playing"] else "WAITING")
		var b := _button("%s's room   %d/%d   %s" % [r["name"], r["players"], r["max"], state], func(): _join(ip), false, 0)
		b.add_theme_font_size_override("font_size", 21)
		b.disabled = full
		_rooms_box.add_child(b)


# ---------------------------------------------------------------- widgets

func _map_card(i: int) -> Control:
	var is_random := i == Maps.MAPS.size()
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.clip_contents = true
	b.pressed.connect(func():
		random_map = is_random
		if not is_random:
			GameRules.map_index = i
		_mark_cards())
	if not is_random:
		var pic := TextureRect.new()
		pic.texture = load("res://assets2d/maps/map%d.png" % i)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		for side in ["offset_left", "offset_top"]:
			pic.set(side, 5)
		for side in ["offset_right", "offset_bottom"]:
			pic.set(side, -5)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(pic)
	else:
		var q := _label("?", 84, ACCENT)
		q.set_anchors_preset(Control.PRESET_FULL_RECT)
		q.offset_bottom = -44
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(q)
	var strip := PanelContainer.new()
	var dark := _sb(Color(0.03, 0.06, 0.13, 0.88), 0)
	dark.content_margin_left = 9
	dark.content_margin_right = 5
	strip.add_theme_stylebox_override("panel", dark)
	strip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	strip.offset_left = 5
	strip.offset_right = -5
	strip.offset_bottom = -5
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(strip)
	var title := _label("RANDOM MAP" if is_random else String(Maps.MAPS[i]["name"]).to_upper(), 22, Color.WHITE)
	title.clip_text = true
	title.resized.connect(func():                  # as big as the card allows for the longest name
		var size := 22
		while size > 14 and title.get_theme_font("font").get_string_size("NEON ROOFTOPS ", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > title.size.x:
			size -= 1
		title.add_theme_font_size_override("font_size", size))
	strip.add_child(title)
	_cards.append(b)
	return b


func _mark_cards() -> void:
	var chosen := Maps.MAPS.size() if random_map else GameRules.map_index
	_map_info.text = "MAP:  %s" % ("Surprise me" if random_map else Maps.MAPS[chosen]["info"])
	for i in _cards.size():
		var sb := _sb(DARK, 9, ACCENT if i == chosen else Kit.LINE, 5 if i == chosen else 2)
		for state in ["normal", "hover", "pressed", "focus"]:
			_cards[i].add_theme_stylebox_override(state, sb)
		_cards[i].modulate = Color.WHITE if i == chosen else Color(0.78, 0.78, 0.78)


func _title(text: String) -> Label:
	var l := _label(text, 42, Kit.TEXT)
	l.add_theme_font_override("font", Kit.title_font())
	return l


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, action: Callable, main := false, width := 0, height := 62) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, height)
	b.pressed.connect(action)
	if main:
		b.add_theme_stylebox_override("normal", _sb(ACCENT, 14))
		b.add_theme_stylebox_override("hover", _sb(ACCENT.lightened(0.25), 14))
		b.add_theme_stylebox_override("pressed", _sb(ACCENT.darkened(0.2), 14))
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(c, Kit.NAVY)
		b.add_theme_constant_override("outline_size", 0)
	return b


func _option(title: String, items: Array, selected: int, action: Callable) -> Control:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	v.add_child(_label(title, 19, HEAD))
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.item_selected.connect(action)
	o.custom_minimum_size.y = 54
	v.add_child(o)
	return v


func _check(text: String, on: bool, action: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(action)
	c.custom_minimum_size.y = 42
	c.add_theme_font_size_override("font_size", 20)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		c.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	return c


func _panel_box(parent: Control, margin := 24) -> VBoxContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.0
	var sb := _sb(DARK, 22, Kit.LINE)
	sb.set_content_margin_all(margin)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	return v


func _sb(col: Color, cut := 12, border := Color(0, 0, 0, 0), bw := 2) -> StyleBoxFlat:
	return Kit.box(col, border, bw, cut)


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = load(FONT)
	t.default_font_size = 26
	for cls in ["Button", "OptionButton"]:
		t.set_stylebox("normal", cls, _sb(DARK, 12, Kit.LINE))
		t.set_stylebox("hover", cls, _sb(Color(0.08, 0.17, 0.31, 0.95), 12, Kit.CYAN))
		t.set_stylebox("pressed", cls, _sb(Color(0.1, 0.27, 0.44, 0.95), 12, Kit.CYAN))
		t.set_stylebox("focus", cls, _sb(Color(0, 0, 0, 0), 12, Kit.CYAN))
		t.set_color("font_color", cls, Kit.TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
	t.set_font_size("font_size", "OptionButton", 21)
	t.set_font_size("font_size", "PopupMenu", 23)
	t.set_constant("v_separation", "PopupMenu", 12)
	t.set_stylebox("panel", "PopupMenu", _sb(Color(0.04, 0.08, 0.16, 0.98), 10, Kit.CYAN))
	t.set_stylebox("hover", "PopupMenu", _sb(Color(0.1, 0.27, 0.44), 0))
	t.set_stylebox("normal", "LineEdit", _sb(Color(0.01, 0.03, 0.08, 0.8), 10, Kit.LINE))
	t.set_stylebox("focus", "LineEdit", _sb(Color(0.01, 0.03, 0.08, 0.9), 10, Kit.CYAN))
	for state in ["checked", "unchecked"]:
		t.set_icon(state, "CheckBox", load("res://assets2d/ui/%s.svg" % ("check_on" if state == "checked" else "check_off")))
	t.set_constant("outline_size", "Label", 6)
	t.set_color("font_outline_color", "Label", Color(0.01, 0.03, 0.08, 0.7))
	return t
