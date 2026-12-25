extends CanvasLayer
## Menus, built in code: home, match setup (map cards + rules), join a room, lobby, controls, credits.
## Colours and boxes come from ui_kit.gd.

const Maps := preload("res://scripts/map2d.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Weapons := preload("res://scripts/weapons.gd")
const SoldierRig := preload("res://scripts/soldier_rig.gd")
const Kit := preload("res://scripts/ui_kit.gd")
const ACCENT := Kit.FIRE
const HEAD := Kit.CYAN             # small headings
const DARK := Kit.PANEL
const FONT := "res://assets2d/ui/Barlow-Bold.ttf"

static var random_map := false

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
var _start_btn: Button
var _map_pic: TextureRect
var _scene: Control                 # islands and the ring behind the soldier
var _islands := []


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
	Network.rooms_changed.connect(_refresh_rooms)
	Network.lobby_changed.connect(_on_lobby_changed)
	if message != "":
		_show_join()
		_status.text = message
	else:
		_show_home()


func _process(delta: float) -> void:
	_t += delta
	var vs := get_viewport().get_visible_rect().size
	var mat: ShaderMaterial = _sky.material
	mat.set_shader_parameter("aspect", vs.x / vs.y)
	_scene.queue_redraw()
	_soldier.position = Vector2(vs.x * 0.68, vs.y - 285 + sin(_t * 1.6) * 9.0)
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
		var c := Vector2(vs.x * 0.68, vs.y * 0.5 - 20)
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
		_page.add_child(shade)


func _show_home() -> void:
	_save_name()
	_new_page(true)
	var logo := Control.new()
	logo.position = Vector2(56, 40)
	logo.size = Vector2(520, 190)
	logo.draw.connect(_draw_logo.bind(logo))
	_page.add_child(logo)
	var box := VBoxContainer.new()
	box.position = Vector2(56, 262)
	box.add_theme_constant_override("separation", 14)
	_page.add_child(box)
	_loadout()
	box.add_child(_menu_button("PLAY VS BOTS", "Fight alone against bots", "singleplayer", func(): _show_setup(false), true))
	box.add_child(_menu_button("MULTIPLAYER", "Play with friends on Wi-Fi or hotspot", "multiplayer", _show_join))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	var small := [["CONTROLS", _show_controls], ["CREDITS", _show_credits]]
	if not OS.has_feature("mobile"):
		small.append(["QUIT", func(): get_tree().quit()])
	for it in small:
		var b := _button(it[0], it[1], false, 0, 56)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 20)
		row.add_child(b)
	var ver := _label("v" + str(ProjectSettings.get_setting("application/config/version", "")), 15, Kit.MUTED)
	ver.position = Vector2(58, 684)
	_page.add_child(ver)


func _draw_logo(c: Control) -> void:
	var f := Kit.title_font()
	c.draw_string_outline(f, Vector2(0, 104), "SKYFIRE", HORIZONTAL_ALIGNMENT_LEFT, -1, 124, 22, Color(Kit.NAVY, 0.9))
	c.draw_string(f, Vector2(0, 104), "SKYFIRE", HORIZONTAL_ALIGNMENT_LEFT, -1, 124, Color.WHITE)
	var w := f.get_string_size("SKYFIRE", HORIZONTAL_ALIGNMENT_LEFT, -1, 124).x
	# a flame stripe with SQUAD in it
	c.draw_colored_polygon(PackedVector2Array([Vector2(10, 124), Vector2(w, 124), Vector2(w - 22, 172), Vector2(-12, 172)]), Kit.FIRE)
	var cell := (w - 50.0) / 5.0
	for i in 5:
		c.draw_string(f, Vector2(24.0 + i * cell, 163), "SQUAD"[i], HORIZONTAL_ALIGNMENT_CENTER, cell, 44, Kit.NAVY)


## Big button of the home page: picture, name and one line of explanation.
func _menu_button(text: String, info: String, icon: String, action: Callable, main := false) -> Button:
	var b := _button("", action, main, 440, 84)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 24
	row.add_theme_constant_override("separation", 20)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	var pic := TextureRect.new()
	pic.texture = load("res://assets2d/icons/%s.png" % icon)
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
	for l in [_label(text, 29, Kit.NAVY if main else Kit.TEXT), _label(info, 16, Color(Kit.NAVY, 0.85) if main else Kit.MUTED)]:
		l.add_theme_constant_override("outline_size", 0)
		v.add_child(l)
	return b


func _dress() -> void:
	_soldier.skin = Network.skin
	_soldier.slots = [Weapons.START_CHOICES[Network.start_gun], Weapons.PISTOL]
	_soldier.slot = 0


## Bottom right of the home page: your name, soldier and starting gun.
func _loadout() -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _sb(DARK, 14, Kit.LINE))
	p.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	p.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	p.offset_right = -36
	p.offset_bottom = -22
	_page.add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	p.add_child(row)
	var v := VBoxContainer.new()
	row.add_child(v)
	v.add_child(_label("YOUR NAME", 15, HEAD))
	_name_edit = LineEdit.new()
	_name_edit.text = Network.player_name
	_name_edit.max_length = 16
	_name_edit.custom_minimum_size = Vector2(190, 50)
	_name_edit.add_theme_font_size_override("font_size", 20)
	v.add_child(_name_edit)
	var guns := Weapons.START_CHOICES.map(func(w): return String(Weapons.LIST[w]["name"]).to_upper())
	row.add_child(_picker("SOLDIER", SoldierRig.LOOK_NAMES, Network.skin, func(i): Network.skin = i))
	row.add_child(_picker("STARTING GUN", guns, Network.start_gun, func(i): Network.start_gun = i))


func _picker(title: String, names: Array, now: int, action: Callable) -> Control:
	var v := VBoxContainer.new()
	v.add_child(_label(title, 15, HEAD))
	var row := HBoxContainer.new()
	v.add_child(row)
	var name_l := _label(names[now], 20, Color.WHITE)
	name_l.custom_minimum_size.x = 112
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var state := [now]
	var step := func(d: int):
		state[0] = posmod(state[0] + d, names.size())
		name_l.text = names[state[0]]
		action.call(state[0])
		_dress()
		Network.save_profile()
	row.add_child(_arrow(-1, step.bind(-1), false, 50, 50))
	row.add_child(name_l)
	row.add_child(_arrow(1, step.bind(1), false, 50, 50))
	return v


func _arrow(side: int, action: Callable, _main: bool, w: int, h: int) -> Button:
	var b := _button("", action, false, w, h)
	b.draw.connect(func():
		var c := b.size / 2
		b.draw_colored_polygon(PackedVector2Array([c + Vector2(9 * side, 0), c + Vector2(-7 * side, -11), c + Vector2(-7 * side, 11)]), ACCENT))
	return b


func _header(text: String) -> void:
	var row := HBoxContainer.new()
	row.position = Vector2(32, 22)
	row.add_theme_constant_override("separation", 22)
	_page.add_child(row)
	row.add_child(_button("BACK", _show_home, false, 130, 48))
	row.add_child(_title(text))


func _show_setup(online: bool) -> void:
	_save_name()
	_online = online
	_new_page(false)
	_header("CREATE ROOM" if online else "CHOOSE YOUR BATTLE")

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 32
	col.offset_right = -32
	col.offset_top = 96
	col.offset_bottom = -24
	col.add_theme_constant_override("separation", 14)
	_page.add_child(col)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 12)
	col.add_child(grid)
	for i in Maps.MAPS.size() + 1:
		grid.add_child(_map_card(i))
	_mark_cards()

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	row.add_child(_option("MODE", GameRules.MODE_NAMES, GameRules.mode, func(i): GameRules.mode = i))
	if not online:                       # in a room the host chooses bots in the lobby
		var counts := []
		for i in range(1, Network.MAX_PLAYERS):
			counts.append(str(i))
		if GameRules.bot_count < 1:
			GameRules.bot_count = 5
		row.add_child(_option("BOTS", counts, GameRules.bot_count - 1, func(i): GameRules.bot_count = i + 1))
		row.add_child(_option("DIFFICULTY", GameRules.DIFFICULTY_NAMES, GameRules.bot_difficulty, func(i): GameRules.bot_difficulty = i))
	var checks := VBoxContainer.new()
	checks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	checks.add_theme_constant_override("separation", 0)
	row.add_child(checks)
	checks.add_child(_check("Unlimited jetpack", GameRules.unlimited_nitro, func(on): GameRules.unlimited_nitro = on))
	checks.add_child(_check("Unlimited ammo + grenades", GameRules.unlimited_ammo, func(on): GameRules.unlimited_ammo = on))
	row.add_child(_button("CREATE" if online else "START", _start, true, 210, 76))
	if online:
		_status = _label("Next you wait in the lobby for your friends. The match starts when you press START GAME.", 18, Color(1, 1, 1, 0.85))
		col.add_child(_status)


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
	left.add_child(_name_edit)
	left.add_child(_button("CREATE ROOM", func(): _show_setup(true), true, 0))
	var sep := Control.new()
	sep.custom_minimum_size.y = 12
	left.add_child(sep)
	left.add_child(_label("JOIN WITH HOST IP", 20, HEAD))
	_ip_edit = LineEdit.new()
	_ip_edit.placeholder_text = "192.168.43.1"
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
	top.position = Vector2(32, 22)
	top.add_theme_constant_override("separation", 22)
	_page.add_child(top)
	top.add_child(_button("LEAVE", _show_join, false, 130, 48))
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
		row.add_child(_option("MODE", GameRules.MODE_NAMES, GameRules.mode, changed.bind("mode")))
		var counts := ["No bots"]
		for i in range(1, Network.MAX_PLAYERS):
			counts.append("%d bot%s" % [i, "" if i == 1 else "s"])
		var row2 := HBoxContainer.new()
		row2.add_theme_constant_override("separation", 12)
		right.add_child(row2)
		row2.add_child(_option("PLAY WITH BOTS?", counts, GameRules.bot_count, changed.bind("bot_count")))
		row2.add_child(_option("BOT DIFFICULTY", GameRules.DIFFICULTY_NAMES, GameRules.bot_difficulty, changed.bind("bot_difficulty")))
	_lobby_info = _label("", 18, Color(1, 1, 1, 0.85))
	_lobby_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_lobby_info)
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
			_players_box.add_child(_slot(i, "Bot", "BOT", Kit.CYAN))
		else:
			_players_box.add_child(_slot(i, "Waiting for a friend..." if i == people + bots else "Open", "", Color(0, 0, 0, 0)))
	var picture := "res://assets2d/maps/map%d.png" % GameRules.map_index
	if _map_pic.texture == null or _map_pic.texture.resource_path != picture:
		_map_pic.texture = load(picture)
	if not Network.is_host:
		_lobby_info.text = "MAP:  %s\nMODE:  %s\nBOTS:  %s\n\nWaiting for the host to start the game..." % [
				Maps.MAPS[GameRules.map_index]["name"], GameRules.MODE_NAMES[GameRules.mode],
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
	p.custom_minimum_size.y = 48
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	p.add_child(row)
	var num := _label(str(i + 1), 20, Kit.MUTED if free else col)
	num.custom_minimum_size.x = 20
	row.add_child(num)
	var l := _label(who, 22 if not free else 18, Color(Kit.MUTED, 0.6) if free else Kit.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	if not free:
		row.add_child(_label(tag, 16, col))
	return p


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
	for part in [["SKYFIRE SQUAD", "Soldiers, weapons, maps, menus and most sounds were made for this game."],
			["GUN AND EXPLOSION SOUNDS", "Michel Baradari, apollo-music.de. Licensed under Creative Commons Attribution 3.0 (creativecommons.org/licenses/by/3.0). Pitch and volume are changed in the game."],
			["EFFECTS AND ICONS", "Kenney, kenney.nl (Creative Commons Zero)"],
			["FONT", "Barlow, Copyright 2017 The Barlow Project Authors (github.com/jpt/barlow). SIL Open Font License 1.1, scripts.sil.org/OFL"],
			["GAME ENGINE", "This game uses Godot Engine, available under the following license:\n\n" + Engine.get_license_text()]]:
		v.add_child(_label(part[0], 21, HEAD))
		var l := _label(part[1], 18, Kit.TEXT)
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
		var tip := _label("Join the same Wi-Fi or hotspot as your friend. If their room does not show up, turn off mobile data and VPN on this phone.", 17, Color(1, 1, 1, 0.6))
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
		var q := _label("?", 110, ACCENT)
		q.set_anchors_preset(Control.PRESET_FULL_RECT)
		q.offset_bottom = -44
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(q)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", _sb(Color(0.03, 0.06, 0.13, 0.88), 0))
	strip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	strip.offset_left = 5
	strip.offset_right = -5
	strip.offset_bottom = -5
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(strip)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(v)
	v.add_child(_label("RANDOM MAP" if is_random else String(Maps.MAPS[i]["name"]).to_upper(), 22, Color.WHITE))
	v.add_child(_label("Surprise me" if is_random else Maps.MAPS[i]["info"], 15, Color(1, 1, 1, 0.72)))
	_cards.append(b)
	return b


func _mark_cards() -> void:
	var chosen := Maps.MAPS.size() if random_map else GameRules.map_index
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
	v.add_theme_constant_override("separation", 2)
	v.add_child(_label(title, 16, HEAD))
	var o := OptionButton.new()
	for it in items:
		o.add_item(it)
	o.selected = selected
	o.item_selected.connect(action)
	o.custom_minimum_size.y = 50
	v.add_child(o)
	return v


func _check(text: String, on: bool, action: Callable) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(action)
	c.add_theme_font_size_override("font_size", 17)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		c.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	return c


func _panel_box(parent: Control) -> VBoxContainer:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.0
	var sb := _sb(DARK, 22, Kit.LINE)
	sb.set_content_margin_all(24)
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
