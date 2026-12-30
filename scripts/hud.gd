extends CanvasLayer
## In-match HUD (mobile shooter layout):
##   top-left  : health bar (+ HP) and jetpack fuel bar, mini scoreboard
##   top-centre: score / mode + timer, pause/leave
##   top-right : two weapon slots (gun pictures, active one highlighted, ammo), grenades, kill feed
##   centre    : pick-up prompt, respawn countdown, damage flash, winner banner

signal leave_pressed

const Weapons := preload("res://scripts/weapons.gd")
const PlayerScript := preload("res://scripts/player.gd")
const Kit := preload("res://scripts/ui_kit.gd")
const ACCENT := Kit.AMBER
const FONT := "res://assets2d/ui/Barlow-Bold.ttf"

var touch_blockers := []
var _game
var _me
var _font: FontFile

var _vitals: Control           # health and jetpack
var _vital_now := []
var _board_lbl: Label
var _score_lbl: Label
var _clock_lbl: Label
var _secs := -1                # what the clock shows
var _slots := []
var _gren_lbl: Label
var _feed: VBoxContainer
var _prompt: Label
var _dead_lbl: Label
var _banner: PanelContainer
var _banner_lbl: Label
var _overlay: Control
var _hint: Label
var _dmg := 0.0
var _pause_menu: Control
var practice_over := false        # the end of the practice shows two buttons
var _settings: ColorRect          # open settings, above the pause menu
var _hint_t := 14.0
var _last_hp := 100.0
var _map_tex: Texture2D
var _radar: Control
var _heard := {}               # player id -> [shots seen, seconds left on the radar]
var _mark_t := 0.0             # hit marker
var _mark_kill := false
var _call_t := 0.0             # big kill message
var _call := ["", ""]
var _call_len := 2.0
var _call_col := ACCENT
var _told_team := false
var _hurt_dir := Vector2.ZERO
var _touch_used := false
var _vignette: ColorRect
var _shown_slots := []         # what the weapon boxes show now, to rebuild them only when it changes
var _danger := -1.0
var _radar_t := 0.0
var gun_row: Control           # the gun boxes; phones tap them to change gun
var _left: Control
var _right: Control
var nade_box: Control          # which grenade you throw; phones tap it to change
var _nade_icon: TextureRect
var _nade_shown := -1
var _swap_hint: Label


static func panel_style(alpha := 0.55, cut := 10, border := Color(0, 0, 0, 0), bw := 2) -> StyleBoxFlat:
	var sb := Kit.box(Color(Kit.NAVY, minf(1.0, alpha + 0.12)), border, bw, cut)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	return sb


func _label(text: String, size: int, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 6)
	return l





func _icon(path: String, size: float, col := Color.WHITE) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(path)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(size, size)
	t.modulate = col
	return t





## Health (ten blocks, no number) and, below it, the jetpack fuel.
func _draw_vitals() -> void:
	if _vital_now.is_empty():
		return
	var c := _vitals
	var hp: int = _vital_now[0]
	var col := Kit.GOOD if hp > 50 else (Kit.AMBER if hp > 25 else Kit.RED)
	var frame := PackedVector2Array([Vector2(14, 0), Vector2(286, 0), Vector2(286, 44), Vector2(272, 58), Vector2(0, 58), Vector2(0, 14)])
	c.draw_colored_polygon(frame, Color(Kit.NAVY, 0.72))
	Kit.outline(c, frame, Color(Kit.LINE, 0.9), 2.0)
	c.draw_rect(Rect2(0, 14, 5, 44), col)
	# a cross for health, a flame for the jetpack
	c.draw_rect(Rect2(23, 11, 7, 19), col)
	c.draw_rect(Rect2(17, 17, 19, 7), col)
	c.draw_colored_polygon(PackedVector2Array([Vector2(27, 33), Vector2(33, 42), Vector2(33, 48), Vector2(29, 53), Vector2(24, 53), Vector2(20, 48), Vector2(20, 43), Vector2(23, 45)]), Kit.FIRE)
	Kit.blocks(c, Vector2(46, 11), Vector2(226, 19), 10, hp / 100.0, col)
	Kit.blocks(c, Vector2(46, 38), Vector2(200, 9), 14, _vital_now[1], Kit.FIRE)
	if _vital_now[2]:
		c.draw_string(_font, Vector2(247, 50), "∞", HORIZONTAL_ALIGNMENT_CENTER, 28, 20, Kit.FIRE)


func _ready() -> void:
	_font = load(FONT)

	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vm := ShaderMaterial.new()
	vm.shader = load("res://shaders/vignette.gdshader")
	_vignette.material = vm
	add_child(_vignette)
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)

	# ---- top-left: health + jetpack
	var left := VBoxContainer.new()
	left.position = Vector2(14, 12)
	_left = left
	left.add_theme_constant_override("separation", 6)
	add_child(left)
	_vitals = Control.new()
	_vitals.custom_minimum_size = Vector2(288, 60)
	_vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vitals.draw.connect(_draw_vitals)
	left.add_child(_vitals)
	_radar = Control.new()
	_radar.custom_minimum_size = Vector2(216, 108)
	_radar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar.draw.connect(_draw_radar)
	left.add_child(_radar)
	_board_lbl = _label("", 13, Color(1, 1, 1, 0.8))
	left.add_child(_board_lbl)

	# ---- top-centre: score + clock + pause
	var top := PanelContainer.new()
	top.add_theme_stylebox_override("panel", panel_style(0.6, 14, Color(Kit.LINE, 0.9)))
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.position.y = 8
	add_child(top)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 16)
	top.add_child(th)
	_score_lbl = _label("", 20)
	th.add_child(_score_lbl)
	_clock_lbl = _label("5:00", 20, ACCENT)
	th.add_child(_clock_lbl)
	var pause := TextureButton.new()
	pause.texture_normal = load("res://assets2d/icons/pause.png")
	pause.ignore_texture_size = true
	pause.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	pause.custom_minimum_size = Vector2(30, 30)
	pause.focus_mode = Control.FOCUS_NONE
	pause.pressed.connect(_toggle_pause)
	th.add_child(pause)
	touch_blockers.append(pause)

	# ---- top-right: grenades + weapon slots + feed
	var right := VBoxContainer.new()
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.position = Vector2(-14, 10)
	_right = right
	right.add_theme_constant_override("separation", 6)
	add_child(right)
	var wrow := HBoxContainer.new()
	wrow.alignment = BoxContainer.ALIGNMENT_END
	wrow.add_theme_constant_override("separation", 6)
	right.add_child(wrow)
	gun_row = wrow
	var gp := PanelContainer.new()
	gp.add_theme_stylebox_override("panel", panel_style(0.55, 12, Color(Kit.LINE, 0.9)))
	nade_box = gp
	var gv := VBoxContainer.new()
	gv.alignment = BoxContainer.ALIGNMENT_CENTER
	gp.add_child(gv)
	_nade_icon = _icon(Weapons.NADE_TEX[0], 34)
	gv.add_child(_nade_icon)
	_gren_lbl = _label("3", 16)
	_gren_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_gren_lbl)
	for i in 2:
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(130, 74)
		wrow.add_child(p)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		p.add_child(v)
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(110, 40)
		v.add_child(icon)
		var row := HBoxContainer.new()
		v.add_child(row)
		var nm := _label("", 12, Color(1, 1, 1, 0.8))
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		var am := _label("", 14, ACCENT)
		row.add_child(am)
		_slots.append({"panel": p, "icon": icon, "name": nm, "ammo": am})
	wrow.add_child(gp)                 # right of the guns
	_swap_hint = _label("TAP TO CHANGE GRENADE" if GameRules.mode == GameRules.MODE_RACE else "TAP TO CHANGE GUN / GRENADE", 14, ACCENT)
	_swap_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_swap_hint.visible = false
	right.add_child(_swap_hint)
	_feed = VBoxContainer.new()
	right.add_child(_feed)

	# ---- centre texts
	_prompt = _label("", 22, ACCENT)
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.position.y = 52
	add_child(_prompt)
	_dead_lbl = _label("", 36, Kit.RED)
	_dead_lbl.add_theme_font_override("font", Kit.title_font())
	_dead_lbl.set_anchors_preset(Control.PRESET_CENTER)
	_dead_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_dead_lbl.position.y = -80
	add_child(_dead_lbl)
	_banner = PanelContainer.new()
	var bs := panel_style(0.82, 18, ACCENT, 4)
	bs.content_margin_left = 56
	bs.content_margin_right = 56
	bs.content_margin_top = 26
	bs.content_margin_bottom = 26
	_banner.add_theme_stylebox_override("panel", bs)
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	_banner.visible = false
	add_child(_banner)
	_banner_lbl = _label("", 44, Color(1, 0.9, 0.6))
	_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_child(_banner_lbl)

	_hint = _label("A/D run   W/SPACE jetpack   S crouch   MOUSE aim   CLICK fire   Q swap   R reload   G grenade   T grenade / gas   F melee   E pick up   Z zoom", 12, Color(1, 1, 1, 0.6))
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_top = -30
	_hint.offset_bottom = -10
	add_child(_hint)
	_build_pause_menu()


func _build_pause_menu() -> void:
	_pause_menu = ColorRect.new()
	_pause_menu.color = Color(0.02, 0.04, 0.1, 0.65)
	_pause_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_menu.visible = false
	add_child(_pause_menu)
	touch_blockers.append(_pause_menu)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 14)
	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_CENTER)
	frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	frame.grow_vertical = Control.GROW_DIRECTION_BOTH
	var fs := Kit.box(Kit.PANEL, Kit.CYAN, 2, 26)
	fs.set_content_margin_all(34)
	frame.add_theme_stylebox_override("panel", fs)
	frame.add_child(box)
	_pause_menu.add_child(frame)
	var title := _label("PAUSED", 52, Kit.TEXT)
	title.add_theme_font_override("font", Kit.title_font())
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	for item in [["RESUME", _toggle_pause], ["SETTINGS", _open_settings], ["LEAVE PRACTICE" if GameRules.practice else "LEAVE MATCH", func(): leave_pressed.emit()]]:
		box.add_child(menu_button(item[0], item[1], item[0] == "RESUME"))
	if Network.is_host and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		var ip := _label("ROOM IP: " + "  or  ".join(Network.get_local_ips().slice(0, 3)), 18)
		ip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(ip)


func menu_button(text: String, action: Callable, main: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 64)
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_stylebox_override("normal", Kit.box(Kit.FIRE if main else Color(0.07, 0.13, 0.24), Color(0, 0, 0, 0) if main else Kit.LINE))
	b.add_theme_stylebox_override("hover", Kit.box(Kit.FIRE.lightened(0.2) if main else Color(0.1, 0.2, 0.36), Color(0, 0, 0, 0) if main else Kit.CYAN))
	b.add_theme_stylebox_override("pressed", Kit.box(Kit.FIRE.darkened(0.2) if main else Color(0.1, 0.27, 0.44), Color(0, 0, 0, 0) if main else Kit.CYAN))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, Kit.NAVY if main else Kit.TEXT)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	return b


func _open_settings() -> void:
	_settings = ColorRect.new()
	_settings.color = Color(0.03, 0.06, 0.13, 0.97)
	_settings.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_settings)
	touch_blockers.append(_settings)
	var page := preload("res://scripts/settings_page.gd").new()
	page.closed.connect(_close_settings)
	_settings.add_child(page)
	page.offset_left = 40                  # away from a camera hole
	page.offset_right = -40


func _close_settings() -> void:
	touch_blockers.erase(_settings)
	_settings.queue_free()
	_settings = null


## Offline the match really stops; online it keeps running for the others.
func _toggle_pause() -> void:
	_pause_menu.visible = not _pause_menu.visible
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		get_tree().paused = _pause_menu.visible


func is_menu_open() -> bool:
	return _pause_menu.visible or practice_over


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _settings:
			_settings.get_child(0).close()
		else:
			_toggle_pause()


func font() -> Font:
	return _font


func hit_marker(killed: bool) -> void:
	_mark_t = 0.35 if killed else 0.18
	_mark_kill = killed


func announce(big: String, small: String, secs := 2.0, col := ACCENT) -> void:
	_call = [big, small]
	_call_t = secs
	_call_len = secs
	_call_col = col


## Team matches: tell the player once who is who.
func _tell_team(game, me) -> void:
	if me == null or me.team < 0 or _told_team or game.zombies or not game.map.painted:
		return
	_told_team = true
	announce("YOUR TEAM IS BLUE", "Shoot the RED soldiers!  Green arrow = your team.", 4.0, me.player_color().lightened(0.15))


func hurt_from(dir: Vector2) -> void:
	_hurt_dir = -dir


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Phones have the zoom and reload buttons in the top corners: move the bars and guns inwards.
func _make_room(side: float) -> void:
	_left.position.x = side
	_right.offset_left = -side
	_right.offset_right = -side


func refresh(game, me, touch_used: bool) -> void:
	_tell_team(game, me)
	if touch_used != _touch_used:
		_touch_used = touch_used
		_make_room(168.0 if touch_used else 14.0)
	if game.practice:
		_radar.visible = false
		_board_lbl.visible = false
	if _map_tex == null:
		_map_tex = game.map.make_minimap()
	var dt := get_process_delta_time()
	_mark_t -= dt
	_call_t -= dt
	for id in game.players:
		var p = game.players[id]
		var h: Array = _heard.get(id, [p.shots, 0.0])
		h[1] = 2.0 if p.shots != h[0] else h[1] - dt
		h[0] = p.shots
		_heard[id] = h
	_radar_t -= dt
	if _radar_t <= 0.0:              # 15 times a second is plenty for the small map
		_radar_t = 0.066
		_radar.queue_redraw()
	var want_mouse := Input.MOUSE_MODE_VISIBLE if touch_used or is_menu_open() else Input.MOUSE_MODE_HIDDEN
	if Input.mouse_mode != want_mouse:
		Input.mouse_mode = want_mouse
	var danger := clampf(1.0 - me.hp / 35.0, 0.0, 1.0) if me and me.alive else 0.0
	if danger != _danger:
		_danger = danger
		(_vignette.material as ShaderMaterial).set_shader_parameter("danger", danger)
	_game = game
	_me = me
	if me:
		var vital := [maxi(int(me.hp), 0), 1.0 if GameRules.unlimited_nitro else snappedf(me.nitro / GameRules.max_nitro, 0.01), GameRules.unlimited_nitro]
		if vital != _vital_now:
			_vital_now = vital
			_vitals.queue_redraw()
		_gren_lbl.text = "∞" if me.unlimited_grenades() else "x%d" % (me.gas if game.nade_kind == Weapons.GAS else me.grenades)
		if _nade_shown != game.nade_kind:
			_nade_shown = game.nade_kind
			_nade_icon.texture = load(Weapons.NADE_TEX[_nade_shown])
		var race: bool = GameRules.mode == GameRules.MODE_RACE
		var now_slots := [me.slots[0], me.slots[1], me.slot]
		var new_slots: bool = now_slots != _shown_slots
		_shown_slots = now_slots
		for i in 2:
			var s: Dictionary = _slots[i]
			var wd: Dictionary = Weapons.LIST[me.slots[i]]
			var active: bool = i == me.slot
			if new_slots:
				(s["icon"] as TextureRect).texture = load(wd["tex"])
				(s["icon"] as TextureRect).texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
				(s["icon"] as TextureRect).modulate = Color.WHITE if active else Color(1, 1, 1, 0.45)
				(s["name"] as Label).text = String(wd["name"]).to_upper()
				(s["panel"] as PanelContainer).add_theme_stylebox_override("panel", panel_style(0.65 if active else 0.35, 12, Kit.CYAN if active else Color(Kit.LINE, 0.8), 3 if active else 1))
			var ammo_txt := "∞"
			if not GameRules.unlimited_ammo:
				ammo_txt = ("..." if me.reloading > 0.0 else str(me.ammo[i])) if active else ""
			if race and i == 1:          # the second box shows the gun you get next
				ammo_txt = "NEXT"
				(s["panel"] as Control).modulate.a = 1.0 if me.kills < Weapons.RACE.size() - 1 else 0.0
			(s["ammo"] as Label).text = ammo_txt
		if not me.alive:
			var by = game.players.get(me.last_attacker)
			_dead_lbl.text = ("KILLED BY %s\n" % by.display_name if by and by != me else "") + ("BACK IN %d" % ceili(maxf(me.respawn_t, 0.0)) if not game.last else "BACK IN THE NEXT ROUND")
			_dead_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_dead_lbl.visible = game.winner_text == "" and not _pause_menu.visible and not (game.last and game.last.watching())
		else:
			_dead_lbl.text = ""
		if me.hp < _last_hp - 0.5 and me.alive:
			_dmg = 1.0
		_last_hp = me.hp
		_prompt.text = ""
		if game.near_pickup >= 0 and me.alive and game.winner_text == "":
			var pk = game.pickups[game.near_pickup]
			var item: int = pk["item"] if pk is Dictionary else pk[1]
			var nm: String = "HEALTH" if item == game.HEALTH_PICKUP else String(Weapons.LIST[item]["name"]).to_upper()
			_prompt.text = ("TAP PICK UP: " if touch_used else "PRESS E: ") + nm

	var secs := maxi(0, int(ceil(game.time_left)))
	if secs != _secs:
		_clock_lbl.text = "%d:%02d" % [secs / 60, secs % 60]
		var ends: bool = GameRules.chosen_time() > 0.0 and game.winner_text == ""
		if ends and secs == 60 and _secs == 61:
			announce("1 MINUTE LEFT", "")
		_clock_lbl.modulate = Color(1.0, 0.45, 0.35) if ends and secs <= 10 else Color.WHITE
		_secs = secs
	if game.practice:
		_score_lbl.text = game.practice.label()
	elif game.zombies:
		_score_lbl.text = game.zombies.label()
	elif game.king:
		_score_lbl.text = game.king.label()
	elif game.last:
		_score_lbl.text = game.last.label()
	elif GameRules.is_team_mode():
		_score_lbl.text = _team_score(_overlay.size.x < 1430.0)      # the long text would push the pause button under the guns
	elif GameRules.mode == GameRules.MODE_RACE:
		_score_lbl.text = "GUN %d / %d" % [mini((me.kills if me else 0) + 1, GameRules.race_guns()), GameRules.race_guns()]
	else:
		_score_lbl.text = "YOU %d   BEST %d" % [me.kills if me else 0, game.players.values().reduce(func(a, p): return maxi(a, p.kills), 0)]

	var ranked: Array = game.players.values().filter(func(p): return not p.is_zombie())
	ranked.sort_custom(func(a, b): return a.kills > b.kills)
	var scored = game.king if game.king else game.last      # points or rounds count more than kills
	if scored:
		ranked.sort_custom(func(a, b): return scored.score(a.peer_id) > scored.score(b.peer_id))
	var lines := []
	for i in mini(ranked.size(), 4):
		var p = ranked[i]
		lines.append("%d  %s  %d/%d" % [i + 1, p.display_name, p.kills, p.deaths] if not scored else "%d  %s  %d%s" % [i + 1, p.display_name, scored.score(p.peer_id), "  OUT" if game.last and not p.alive else ""])
	_board_lbl.text = "\n".join(lines)

	while _feed.get_child_count() < game.kill_feed.size():
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", panel_style(0.4, 8))
		row.size_flags_horizontal = Control.SIZE_SHRINK_END
		row.add_child(_label("", 13))
		_feed.add_child(row)
	for i in _feed.get_child_count():
		var row: PanelContainer = _feed.get_child(i)
		row.visible = i < game.kill_feed.size()
		if row.visible:
			(row.get_child(0) as Label).text = _feed_text(game.kill_feed[i])

	_hint_t -= get_process_delta_time()
	_hint.visible = not touch_used and _hint_t > 0.0
	_swap_hint.visible = touch_used and _hint_t > 0.0
	_banner.visible = false            # the score table is drawn in _draw_overlay
	_dmg = maxf(0.0, _dmg - get_process_delta_time() * 2.5)
	_overlay.queue_redraw()


func _text(c: Control, pos: Vector2, text: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	var font: Font = Kit.title_font() if size >= 30 else _font      # big words lean forward
	c.draw_string_outline(font, pos, text, align, w, size, maxi(4, size / 5), Color(Kit.NAVY, 0.85 * col.a))
	c.draw_string(font, pos, text, align, w, size, col)


## Small map: you, your team, and any enemy that fired in the last 2 seconds.
func _draw_radar() -> void:
	if _game == null:
		return
	var box := Rect2(Vector2.ZERO, _radar.size)
	_radar.draw_rect(box, Color(Kit.NAVY, 0.72))
	_radar.draw_texture_rect(_map_tex, box, false, Color(1, 1, 1, 0.85))
	_radar.draw_rect(box, Color(Kit.LINE, 0.9), false, 2.0)
	for x in [0.0, box.size.x]:            # bright corners
		for y in [0.0, box.size.y]:
			var to := Vector2(1.0 if x == 0.0 else -1.0, 1.0 if y == 0.0 else -1.0)
			_radar.draw_line(Vector2(x, y), Vector2(x + to.x * 14, y), Kit.CYAN, 3.0)
			_radar.draw_line(Vector2(x, y), Vector2(x, y + to.y * 14), Kit.CYAN, 3.0)
	var k: Vector2 = box.size / _game.map.WORLD.size
	if _game.flags:
		_game.flags.draw_on_map(_radar, k)
	if _game.king:
		_game.king.draw_on_map(_radar, k)
	if _game.last:
		_game.last.draw_on_map(_radar, k)
	if _game.airdrop:
		_game.airdrop.draw_on_map(_radar, k)
	for id in _game.players:
		var p = _game.players[id]
		if not p.alive:
			continue
		var at: Vector2 = (p.global_position * k).clamp(Vector2(3, 3), box.size - Vector2(3, 3))
		if p == _me:
			_radar.draw_circle(at, 5.0, Color.BLACK)
			_radar.draw_circle(at, 4.0, Color.WHITE)
		elif _me and _game._same_team(id, _me.peer_id):
			_radar.draw_circle(at, 3.5, Color(0.4, 1.0, 0.5))
		elif p.is_zombie():
			_radar.draw_circle(at, 3.0, Color(1, 0.3, 0.22, 0.9))
		elif _heard.has(id) and _heard[id][1] > 0.0:
			_radar.draw_circle(at, 4.0, Color(1, 0.25, 0.2, minf(1.0, _heard[id][1])))


func _draw_overlay() -> void:
	if _game == null:
		return
	var vs := _overlay.get_viewport_rect().size
	if _dmg > 0.0:
		var a := 0.4 * _dmg
		for i in 8:                       # red edge, strongest on the side the shot came from
			var t := 10.0
			var o := i * t
			var c := Color(0.8, 0, 0, a * (1.0 - i / 8.0))
			_overlay.draw_rect(Rect2(o, o, vs.x - o * 2, vs.y - o * 2), c, false, t)
		if _hurt_dir != Vector2.ZERO:
			_overlay.draw_arc(vs / 2, 150, _hurt_dir.angle() - 0.4, _hurt_dir.angle() + 0.4, 16, Color(1, 0.15, 0.1, _dmg), 12.0, true)
	if _game.winner_text != "":
		_draw_table(vs, true)
		return
	if _me and _me.alive:
		_draw_enemy_arrow(vs)
	if _game.practice and not _pause_menu.visible:
		_game.practice.draw_signs(_overlay, vs, _font)
	if _game.flags and not _pause_menu.visible:
		_game.flags.draw_signs(_overlay, vs, _me, _font)
	if _game.king and not _pause_menu.visible:
		_game.king.draw_signs(_overlay, vs, _me, _font)
	if _game.last and not _pause_menu.visible:
		_game.last.draw_signs(_overlay, vs, _me, _font)
	if _game.airdrop and not _pause_menu.visible:
		_game.airdrop.draw_signs(_overlay, vs, _me, _font)
	var aim_at := _overlay.get_local_mouse_position()
	if _touch_used and _me:
		aim_at = _overlay.get_viewport().get_canvas_transform() * (_me.shoulder() + _me.aim_dir() * 330.0)
	if not _pause_menu.visible:
		if not _touch_used:
			var gap := 9.0 + (6.0 if _mark_t > 0.0 else 0.0)
			for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				_overlay.draw_line(aim_at + d * gap, aim_at + d * (gap + 10), Color(0, 0, 0, 0.7), 5.0)
				_overlay.draw_line(aim_at + d * gap, aim_at + d * (gap + 10), Color.WHITE, 2.5)
			_overlay.draw_circle(aim_at, 2.0, Color(1, 0.3, 0.2))
		if _mark_t > 0.0:
			var c := Color(1, 0.25, 0.2) if _mark_kill else Color.WHITE
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				_overlay.draw_line(aim_at + d * 8, aim_at + d * 19, c, 4.0, true)
	if _call_t > 0.0:
		var a := clampf(_call_t * 2.0, 0.0, 1.0)
		var pop := 1.0 + maxf(0.0, _call_t - _call_len + 0.2) * 3.0
		_overlay.draw_set_transform(Vector2(vs.x / 2, vs.y * 0.24), 0.0, Vector2(pop, pop))      # new letter sizes are slow to make
		_text(_overlay, Vector2(-vs.x / 2, 0), _call[0], 44, Color(_call_col, a), HORIZONTAL_ALIGNMENT_CENTER, vs.x)
		_overlay.draw_set_transform(Vector2.ZERO)
		_text(_overlay, Vector2(0, vs.y * 0.24 + 32), _call[1], 22, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, vs.x)
	if Input.is_key_pressed(KEY_TAB) or _pause_menu.visible:
		_draw_table(vs, false)


## The maps are big: a small arrow at the edge of the screen shows the way to the nearest enemy.
func _draw_enemy_arrow(vs: Vector2) -> void:
	var best = null
	var bd := INF
	for id in _game.players:
		var p = _game.players[id]
		if p == _me or not p.alive or _game._same_team(id, _me.peer_id):
			continue
		var d: float = p.global_position.distance_to(_me.global_position)
		if d < bd:
			bd = d
			best = p
	if best == null:
		return
	var at: Vector2 = _overlay.get_viewport().get_canvas_transform() * (best.global_position + Vector2(0, -30))
	if Rect2(Vector2.ZERO, vs).has_point(at):
		return
	var dir := (at - vs / 2).normalized()
	var k := minf((vs.x / 2 - 60) / maxf(absf(dir.x), 0.001), (vs.y / 2 - 100) / maxf(absf(dir.y), 0.001))
	var c := vs / 2 + dir * k
	var o := dir.orthogonal()
	_overlay.draw_colored_polygon(PackedVector2Array([c + dir * 16, c - dir * 8 + o * 12, c - dir * 2, c - dir * 8 - o * 12]), Color(1, 0.3, 0.22, 0.85))
	_text(_overlay, c - dir * 30 + Vector2(-30, 5), "%dm" % int(bd / 40.0), 13, Color(1, 1, 1, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 60)


## The host calls the teams RED and BLUE. Everybody reads "your team" and "enemy" instead.
func _team_score(short := false) -> String:
	var mine: int = _me.team if _me and _me.team >= 0 else 0
	return ("BLUE %d - %d RED" if short else "YOUR TEAM %d - %d ENEMY") % [_game.team_scores[mine], _game.team_scores[1 - mine]]


func _result_text() -> String:
	if not GameRules.is_team_mode() or _game.zombies or _me == null or _me.team < 0:
		return _game.winner_text
	var ahead: int = signi(_game.team_scores[_me.team] - _game.team_scores[1 - _me.team])
	return ["YOUR TEAM LOSES", "DRAW", "YOUR TEAM WINS!"][ahead + 1] + "\n" + _team_score()


func _feed_text(line: String) -> String:
	if _game.flags and _me and _me.team >= 0:
		for i in 2:
			var flag := "%s flag" % ["RED", "BLUE"][i]
			var ours: bool = i == _me.team
			line = line.replace("the " + flag, "your flag" if ours else "the enemy flag").replace(flag + " ", "Your flag " if ours else "Enemy flag ")
	return line


## Under the final table: what this match gave you. The bar fills up and starts again at every new level.
func _draw_xp(vs: Vector2, y: float) -> void:
	var r: Dictionary = _game.career.result
	var gained: int = r["after"] - r["before"]
	var now: Array = Progress.place(r["before"] + int(gained * clampf((r["t"] - 0.4) / 1.6, 0.0, 1.0)))
	var first: int = Progress.place(r["before"])[0]
	var up: bool = now[0] > first
	var x := vs.x / 2.0 - 320.0
	_overlay.draw_style_box(Kit.box(Color(Kit.NAVY, 0.96), Kit.AMBER if up else Kit.LINE, 2, 16), Rect2(x - 10, y, 660, 76))
	_text(_overlay, Vector2(x + 14, y + 31), "LEVEL %d" % now[0], 22, Kit.TEXT)
	Kit.blocks(_overlay, Vector2(x + 128, y + 14), Vector2(380, 20), 20, float(now[1]) / now[2], Kit.FIRE)
	_text(_overlay, Vector2(x + 500, y + 31), "+%d XP" % gained, 22, Kit.AMBER, HORIZONTAL_ALIGNMENT_RIGHT, 126)
	var line := ("YOU WON!   " if r["won"] else "") + "MISSIONS TODAY  %d / 3" % Progress.missions_done()
	if up:
		line = "LEVEL UP!"
		var new: Array = Progress.opened_between(first, now[0])
		if not new.is_empty():
			line += "   NEW:  " + "  +  ".join(new)
	_text(_overlay, Vector2(x, y + 62), line, 19, Kit.AMBER if up else Kit.MUTED, HORIZONTAL_ALIGNMENT_CENTER, 640)


func _draw_table(vs: Vector2, final: bool) -> void:
	var list: Array = _game.players.values().filter(func(p): return not p.is_zombie())
	list.sort_custom(func(a, b): return a.kills > b.kills if a.kills != b.kills else a.deaths < b.deaths)
	var caps: Dictionary = _game.flags.caps if _game.flags else {}
	var scored = _game.king if _game.king else _game.last
	if scored:
		for p in list:
			caps[p.peer_id] = scored.score(p.peer_id)
	if _game.flags or scored:      # flags, king points and rounds count more than kills
		list.sort_custom(func(a, b): return [caps.get(a.peer_id, 0), a.kills, -a.deaths] > [caps.get(b.peer_id, 0), b.kills, -b.deaths])
	var w := 640.0
	var row := 38.0
	var h := 64.0 + row * list.size()
	var at := Vector2((vs.x - w) / 2, (vs.y - h) / 2 + 40) if final else Vector2(vs.x - w - 20, vs.y - h - 20)
	if final:
		_overlay.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.02, 0.04, 0.1, 0.72))
		var lines: PackedStringArray = _result_text().split("\n")
		for i in lines.size():
			_text(_overlay, Vector2(0, at.y - 30 - (lines.size() - 1 - i) * 46), lines[i], 46 if i == 0 else 32, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, vs.x)
		if _game.career and not _game.career.result.is_empty():
			_draw_xp(vs, at.y + h + 54)
		_text(_overlay, Vector2(0, at.y + h + 38), "NEXT MATCH IN %d" % ceili(maxf(_game._over_t, 0.0)), 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, vs.x)
	_overlay.draw_style_box(Kit.box(Color(Kit.NAVY, 0.94), Kit.LINE, 2, 22), Rect2(at - Vector2(10, 10), Vector2(w + 20, h + 26)))
	_overlay.draw_rect(Rect2(at + Vector2(16, 48), Vector2(w - 32, 2)), Color(Kit.CYAN, 0.7))
	for c in [["SOLDIER", 70.0], ["KILLS", 420.0], ["DEATHS", 520.0]]:
		_text(_overlay, at + Vector2(c[1], 36), c[0], 16, Kit.CYAN)
	if _game.flags or scored:
		_text(_overlay, at + Vector2(320, 36), "FLAGS" if _game.flags else ("POINTS" if _game.king else "ROUNDS"), 16, Kit.CYAN)
	for i in list.size():
		var p = list[i]
		var y := at.y + 52 + i * row
		if p == _me:
			_overlay.draw_rect(Rect2(at.x, y, w, row), Color(Kit.FIRE, 0.28))
		_overlay.draw_rect(Rect2(at.x + 44, y + 9, 10, row - 18), p.player_color())
		_text(_overlay, Vector2(at.x + 16, y + 27), str(i + 1), 20, [Kit.AMBER, Color("cfe0f2"), Color("e0935a")][i] if i < 3 else Kit.MUTED)
		_text(_overlay, Vector2(at.x + 70, y + 27), p.display_name, 20, Color.WHITE)
		var lv: int = Progress.level() if p == _me else p.level
		if lv > 0:
			_text(_overlay, Vector2(at.x + 262, y + 26), "LV %d" % lv, 14, Kit.CYAN)
		if _game.flags or scored:
			_text(_overlay, Vector2(at.x + 320, y + 27), str(caps.get(p.peer_id, 0)), 20, Kit.AMBER)
		_text(_overlay, Vector2(at.x + 420, y + 27), str(p.kills), 20, Color.WHITE)
		_text(_overlay, Vector2(at.x + 520, y + 27), str(p.deaths), 20, Color(1, 1, 1, 0.75))
