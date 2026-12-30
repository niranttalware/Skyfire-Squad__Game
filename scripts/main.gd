extends Node
## Switches between the menu (scripts/menu.gd) and a match (scripts/game.gd).

const GameScript := preload("res://scripts/game.gd")
const MenuScript := preload("res://scripts/menu.gd")
const MapScript := preload("res://scripts/map2d.gd")
const Kit := preload("res://scripts/ui_kit.gd")
const TIPS := ["Shoot the red barrels when enemies stand next to them.", "Headshots do 50% more damage.",
	"Stay out of trouble for 4 seconds and your health comes back.", "The arrow at the edge of the screen points to the nearest enemy.",
	"Enemies show up on the small map when they fire.", "Rockets and grenades throw soldiers through the air."]

var menu: CanvasLayer
var game: Node2D
var _loading: CanvasLayer
var _session := 0


func _ready() -> void:
	_turn_with_phone()
	Network.game_started.connect(_on_game_started)
	Network.game_ended.connect(_show_menu)
	_show_menu("")


## The picture turns when the phone is turned to its other long side. The project setting (sensor landscape) does
## that only while the phone allows turning; this asks Android to do it also when the orientation lock is on.
func _turn_with_phone() -> void:
	if not OS.has_feature("android") or not Engine.has_singleton("AndroidRuntime"):
		return
	var activity = Engine.get_singleton("AndroidRuntime").getActivity()
	if activity:
		activity.setRequestedOrientation(6)      # ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE


func _show_menu(message: String) -> void:
	_session += 1
	get_tree().paused = false
	GameRules.end_practice()
	Progress.bank()                 # left before the end: the kills still count
	Settings.play_music("menu")
	if game:
		game.queue_free()
		game = null
	if menu:
		menu.queue_free()
	if _loading:
		_loading.queue_free()
		_loading = null
	menu = MenuScript.new()
	menu.message = message
	add_child(menu)


func _on_game_started() -> void:
	Network.stop_discovery()
	_session += 1
	var mine := _session
	if menu:
		menu.queue_free()
		menu = null
	_show_loading()
	Settings.play_music("battle")
	for i in 3:                       # let the loading picture appear before the map is built
		await get_tree().process_frame
	if mine != _session:              # left again meanwhile
		return
	game = GameScript.new()
	add_child(game)
	await get_tree().process_frame
	while mine == _session and is_instance_valid(game) and not game.map.painted:
		await get_tree().process_frame
	if mine != _session:
		return
	if _loading:
		_loading.queue_free()
		_loading = null


func _show_loading() -> void:
	_loading = CanvasLayer.new()
	_loading.layer = 50
	add_child(_loading)
	var pic := TextureRect.new()
	pic.texture = load("res://assets2d/maps/map%d.png" % GameRules.map_index)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.modulate = Color(0.42, 0.43, 0.47)
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.add_child(pic)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_CENTER)
	frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	frame.grow_vertical = Control.GROW_DIRECTION_BOTH
	var sb := Kit.box(Kit.PANEL, Kit.CYAN, 2, 26)
	sb.set_content_margin_all(34)
	frame.add_theme_stylebox_override("panel", sb)
	frame.add_child(box)
	_loading.add_child(frame)
	var tip: String = TIPS.pick_random()
	if GameRules.has_airdrop() and randf() < 0.3:
		tip = "Follow the yellow smoke: the airdrop has a strong gun, a shield or double damage."
	if GameRules.practice:
		tip = "A short practice: fly, aim and throw a grenade."
	elif GameRules.mode == GameRules.MODE_CTF:
		tip = "Take the enemy flag and bring it to your own flag. The most flags win."
	elif GameRules.mode == GameRules.MODE_RACE:
		tip = "Every kill gives you a new gun. The first to get a kill with all 11 guns wins."
	elif GameRules.mode == GameRules.MODE_ZOMBIES:
		tip = "Fight together. If nobody is left standing, the game is over."
	elif GameRules.mode == GameRules.MODE_KING:
		tip = "Stand alone on the glowing island. You get a point every second."
	elif GameRules.mode == GameRules.MODE_LAST:
		tip = "One life in every round. Stay out of the storm!"
	for line in [[String(MapScript.MAPS[GameRules.map_index]["name"]).to_upper(), 64, Kit.TEXT], [tip, 20, Kit.MUTED]]:
		var l := Label.new()
		l.text = line[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_override("font", Kit.title_font() if line[1] == 64 else Kit.FONT)
		l.add_theme_font_size_override("font_size", line[1])
		l.add_theme_color_override("font_color", line[2])
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		l.add_theme_constant_override("outline_size", 0)
		box.add_child(l)
