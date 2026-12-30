extends Node2D
## Battle maps. Each map is described with a few shapes (hills, rooms, tunnels, ledges)
## that are combined into a distance field: > 0 is inside rock, < 0 is open air.
## The same field gives the smooth collision outline, the bullet test (solid_at),
## the picture (shaders/terrain.gdshader) and the bots' path grid.
## To make a new map: add an entry to MAPS and a _layout_xxx() function.

const WORLD := Rect2(0, 0, 7680, 3840)
const CELL := 16
const FW := 481                    # field points across / down
const FH := 241
const NAV := 32                    # path grid cell
const NW := 240
const NH := 120
const CEILING := -1700.0           # how high you can fly above open maps

const MAPS := [
	{"name": "Jungle Outpost", "info": "Hills, bunkers and tunnels", "style": 0, "night": false,
		"sky": ["3b82b4", "d6ead0"], "ridge": ["8db8b4", "23452f"], "sun": "fff0c0",
		"rock": ["8a7355", "43352a"], "top": ["86b944", "3f6c22"], "top_size": 15.0, "back": 0.36},
	{"name": "Deep Caverns", "info": "Close fights underground", "style": 1, "night": true,
		"sky": ["10161f", "2a3a44"], "ridge": ["26343f", "10161c"], "sun": "5a7f90",
		"rock": ["777b8c", "343746"], "top": ["5f9a7c", "2d5547"], "top_size": 9.0, "back": 0.3},
	{"name": "Frozen Ridge", "info": "Snowy peaks and ice caves", "style": 2, "night": false,
		"sky": ["5d94c4", "e6f1f8"], "ridge": ["a9c4d8", "4a6b84"], "sun": "ffffff",
		"rock": ["73869a", "39485a"], "top": ["ffffff", "b4cfe6"], "top_size": 20.0, "back": 0.36},
	{"name": "Dust Canyon", "info": "Wide open for snipers", "style": 3, "night": false,
		"sky": ["d98a4e", "fde6b4"], "ridge": ["dba06c", "8c4a2c"], "sun": "fff1c4",
		"rock": ["bd7c4a", "693a22"], "top": ["edc684", "bd8748"], "top_size": 11.0, "back": 0.36},
	{"name": "Steel Foundry", "info": "Night fight on catwalks", "style": 4, "night": true,
		"sky": ["0d1424", "5a3c44"], "ridge": ["332f3f", "11131b"], "sun": "9fb4d8",
		"rock": ["6c737d", "33373e"], "top": ["8d949d", "5a6068"], "top_size": 5.0, "back": 0.62},
	{"name": "Lava Peak", "info": "Fly into the volcano", "style": 5, "night": false,
		"sky": ["1f0d18", "c4502c"], "ridge": ["6a2c2a", "1b0d12"], "sun": "ff8a48",
		"rock": ["685457", "281c20"], "top": ["93868a", "4b4145"], "top_size": 8.0, "back": 0.42},
	{"name": "Sky Temple", "info": "Islands high in the sky", "style": 6, "night": false,
		"sky": ["5f7fd2", "ffd8e4"], "ridge": ["cdbbe0", "7a74b0"], "sun": "fff0d8",
		"rock": ["a8999c", "574e64"], "top": ["a4d070", "56935a"], "top_size": 14.0, "back": 0.4},
	{"name": "Neon Rooftops", "info": "City towers at night", "style": 7, "night": true,
		"sky": ["0a0924", "64306f"], "ridge": ["3d2766", "110d28"], "sun": "cdb6ff",
		"rock": ["565d7c", "262a40"], "top": ["7a83a6", "434966"], "top_size": 5.0, "back": 0.55},
]
const FOUNDRY := 4
const LAVA := 5
const TEMPLE := 6
const NEON := 7

var index := 0
var field := PackedFloat32Array()      # rock
var back := PackedFloat32Array()       # wall drawn behind caves
var rects := []                        # built things: {rect, kind}
var barrels := []                      # exploding barrels: ground position of each (state is in game.gd)
var sandbags := []
var lamps := []                        # light positions
var spawns_red := []
var spawns_blue := []
var spawns_all := []
var pickup_spots := []
var flag_spots := []                   # Capture the Flag: ground position of the red and the blue flag
var nav: AStarGrid2D

var _warp_x := PackedFloat32Array()
var _warp_y := PackedFloat32Array()
var _rect_cells := {}                  # nav cell -> list of Rect2 (fast lookup)
var _sky_mat: ShaderMaterial
var _surface := []                     # upward-facing outline segments [a, b]
const SIDE := 200                      # ground painted past the left and right edge, only to look at
const TILE := 3840                     # the ground is painted in square tiles
static var phone := OS.has_feature("mobile") or "--phone" in OS.get_cmdline_user_args()
var _rng := RandomNumberGenerator.new()
var _front: Node2D
var _ground_mats := []                 # one per tile
var _paint_mats := []                  # paints the picture of that tile
var _bakes := []                       # SubViewports holding the painted rock
const STRIP := 1000000                 # pixels painted in one frame: more can crash a weak graphics chip
var painted := false                   # the loading picture stays until then
var _paint_no := 0
var _sky_view: SubViewport             # phones: the sky is drawn at half size
var _flashes := []                     # short lights: muzzle flashes, explosions {pos, col, r, t, life}
var _lamp_col := Color.WHITE
var _barrel_nodes := []
var _pics := {}                        # keeps the prop pictures loaded while they are drawn


static func make_noise_texture() -> ImageTexture:
	var fn := FastNoiseLite.new()
	fn.seed = 11
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = 0.018
	fn.fractal_octaves = 4
	var img := fn.get_seamless_image(256, 256)
	img.convert(Image.FORMAT_RGB8)
	var soft := img.get_data()
	fn.noise_type = FastNoiseLite.TYPE_CELLULAR          # stone blocks and the cracks between them
	fn.fractal_type = FastNoiseLite.FRACTAL_NONE
	fn.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	fn.frequency = 0.03
	var cracks := fn.get_seamless_image(256, 256)
	cracks.convert(Image.FORMAT_RGB8)
	fn.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	var blocks := fn.get_seamless_image(256, 256)
	blocks.convert(Image.FORMAT_RGB8)
	var g := cracks.get_data()
	var b := blocks.get_data()
	for i in range(0, soft.size(), 3):
		soft[i + 1] = g[i]
		soft[i + 2] = b[i]
	img = Image.create_from_data(256, 256, false, Image.FORMAT_RGB8, soft)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func sky_material(i: int, noise: Texture2D) -> ShaderMaterial:
	var m: Dictionary = MAPS[i]
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/sky.gdshader")
	mat.set_shader_parameter("noise_tex", noise)
	mat.set_shader_parameter("sky_top", Color(m["sky"][0]))
	mat.set_shader_parameter("sky_low", Color(m["sky"][1]))
	mat.set_shader_parameter("far_col", Color(m["ridge"][0]))
	mat.set_shader_parameter("near_col", Color(m["ridge"][1]))
	mat.set_shader_parameter("sun_col", Color(m["sun"]))
	mat.set_shader_parameter("style", m["style"])
	mat.set_shader_parameter("night", m["night"])
	mat.set_shader_parameter("cam", Vector2(2112, 1300))
	return mat


func _ready() -> void:
	z_index = -10
	index = clampi(GameRules.map_index, 0, MAPS.size() - 1)
	_rng.seed = 100 + index
	_make_warp()
	field.resize(FW * FH)
	back.resize(FW * FH)
	field.fill(-400.0)
	back.fill(-400.0)
	match index:
		0: _layout_jungle()
		1: _layout_caverns()
		2: _layout_frozen()
		3: _layout_canyon()
		4: _layout_foundry()
		LAVA: _layout_lava()
		TEMPLE: _layout_temple()
		NEON: _layout_neon()
	_build_collisions()
	_build_nav()
	_place_points()
	_build_visuals()


## Maps made of steel: straight edges, no plants.
func _steel() -> bool:
	return index == FOUNDRY or index == NEON


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_2d()
	if cam:
		_sky_mat.set_shader_parameter("cam", cam.get_screen_center_position() * 0.75)
		_update_lights(delta, cam.get_screen_center_position())
	var vs := get_viewport_rect().size
	_sky_mat.set_shader_parameter("aspect", vs.x / vs.y)
	if _sky_view:
		var want := Vector2i(get_window().size / 2).max(Vector2i(2, 2))
		if _sky_view.size != want:
			_sky_view.size = want


## Android can drop pictures while the game is in the background: paint the rock again.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_paint()


func add_flash(pos: Vector2, col: Color, radius: float, life: float) -> void:
	if _flashes.size() < 12:
		_flashes.append({"pos": pos, "col": col, "r": radius, "t": life, "life": life})


## Gunfire and explosions light up the rock (lamps are already in the painted picture).
func _update_lights(delta: float, eye: Vector2) -> void:
	var pos := PackedVector4Array()
	var cols := PackedVector4Array()
	for f in _flashes:
		f["t"] -= delta
	_flashes = _flashes.filter(func(f): return f["t"] > 0.0)
	for f in _flashes:
		if pos.size() < 4 and f["pos"].distance_to(eye) < 1500.0:
			pos.append(Vector4(f["pos"].x, f["pos"].y, f["r"], f["t"] / f["life"]))
			cols.append(Vector4(f["col"].r, f["col"].g, f["col"].b, 1))
	var count := pos.size()
	pos.resize(4)
	cols.resize(4)
	for mat in _ground_mats:
		mat.set_shader_parameter("light_count", count)
		if count > 0:
			mat.set_shader_parameter("lights", pos)
			mat.set_shader_parameter("light_cols", cols)


## Colour for soldiers standing here: darker in caves, warmer next to a lamp.
func light_at(p: Vector2) -> Color:
	if not _is_cave(p):
		return Color(0.8, 0.84, 0.95) if _steel() else (Color(1.0, 0.9, 0.86) if index == LAVA else Color.WHITE)
	var c := Color(0.62, 0.62, 0.68)
	for q in lamps:
		var a := 1.0 - p.distance_to(q) / 430.0
		if a > 0.0:
			c += _lamp_col * a * 0.65
	return Color(minf(c.r, 1.25), minf(c.g, 1.25), minf(c.b, 1.25))


func set_barrel(i: int, alive: bool) -> void:
	_barrel_nodes[i].visible = alive


## Small picture of the whole map for the minimap.
func make_minimap() -> ImageTexture:
	var img := Image.create(FW / 2, FH / 2, false, Image.FORMAT_RGBA8)
	var rock := Color("2d6ea8")
	for y in FH / 2:
		for x in FW / 2:
			var i := y * 2 * FW + x * 2
			img.set_pixel(x, y, Color(rock, 0.9) if field[i] > 0.0 else Color(0.02, 0.06, 0.13, 0.55 if back[i] > 0.0 else 0.2))
	for r in rects:
		if r["kind"] != "crate":
			var q: Rect2 = r["rect"]
			img.fill_rect(Rect2i(Vector2i(q.position / CELL / 2), Vector2i((q.size / CELL / 2).ceil())), Color(0.55, 0.85, 1.0, 0.95))
	return ImageTexture.create_from_image(img)


# ---------------------------------------------------------------- shapes

func _make_warp() -> void:
	# wobbles every shape a little so edges look like natural rock
	var fn := FastNoiseLite.new()
	fn.seed = 40 + index
	fn.frequency = 0.0065
	fn.fractal_octaves = 3
	var amp := 0.0 if _steel() else 46.0
	_warp_x.resize(FW * FH)
	_warp_y.resize(FW * FH)
	for y in FH:
		for x in FW:
			_warp_x[y * FW + x] = fn.get_noise_2d(x * CELL, y * CELL) * amp
			_warp_y[y * FW + x] = fn.get_noise_2d(x * CELL + 5000, y * CELL) * amp


func _apply(bounds: Rect2, dist: Callable, carve: bool) -> void:
	var b := bounds.grow(170.0)
	var x0 := clampi(int(b.position.x / CELL), 0, FW - 1)
	var x1 := clampi(int(b.end.x / CELL) + 1, 0, FW - 1)
	var y0 := clampi(int(b.position.y / CELL), 0, FH - 1)
	var y1 := clampi(int(b.end.y / CELL) + 1, 0, FH - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var i := y * FW + x
			var d: float = dist.call(Vector2(x * CELL + _warp_x[i], y * CELL + _warp_y[i]))
			field[i] = minf(field[i], -d) if carve else maxf(field[i], d)


func _line(a: Vector2, b: Vector2, r: float, carve: bool) -> void:
	var ab := b - a
	var l2 := maxf(ab.length_squared(), 0.01)
	_apply(Rect2(a, Vector2.ZERO).expand(b).grow(r), func(p: Vector2) -> float:
		return r - p.distance_to(a + ab * clampf((p - a).dot(ab) / l2, 0.0, 1.0)), carve)


func _box(c: Vector2, half: Vector2, r: float, carve: bool) -> void:
	var h := half - Vector2(r, r)
	_apply(Rect2(c - half, half * 2.0), func(p: Vector2) -> float:
		var q := (p - c).abs() - h
		return r - q.max(Vector2.ZERO).length() - minf(maxf(q.x, q.y), 0.0), carve)


## Joined tunnel through several points.
func _tunnel(pts: Array, r: float) -> void:
	for i in pts.size() - 1:
		_line(pts[i], pts[i + 1], r, true)


func _hills(pts: Array) -> void:
	var hs := PackedFloat32Array()
	for x in FW + 8:
		var wx := x * CELL - 4 * CELL
		var h: float = pts[-1].y
		for i in pts.size() - 1:
			if wx < pts[i + 1].x:
				var t := clampf((wx - pts[i].x) / (pts[i + 1].x - pts[i].x), 0.0, 1.0)
				h = lerpf(pts[i].y, pts[i + 1].y, t * t * (3.0 - 2.0 * t))
				break
		hs.append(h)
	_apply(WORLD, func(p: Vector2) -> float:
		var fx := clampf(p.x / CELL + 4.0, 0.0, hs.size() - 2.0)
		var i := int(fx)
		return p.y - lerpf(hs[i], hs[i + 1], fx - i), false)


## Remember the rock before tunnels are cut: it is drawn as the wall behind caves.
func _start_carving() -> void:
	back = field.duplicate()


func _mirror(v: Vector2) -> Vector2:
	return Vector2(WORLD.size.x - v.x, v.y)


func _rect(x: float, y: float, w: float, h: float, kind: String, mirrored := false) -> void:
	_add_rect(Rect2(x, y, w, h), kind)
	if mirrored:
		_add_rect(Rect2(WORLD.size.x - x - w, y, w, h), kind)


func _add_rect(r: Rect2, kind: String) -> void:
	rects.append({"rect": r, "kind": kind})
	_index_rect(r)


## Box or barrel standing on the ground below (x, from_y).
func _on_ground(x: float, from_y: float, kind: String, stack := 1) -> void:
	var size := Vector2(60, 60)
	var y := from_y
	while y < WORLD.size.y - 40 and not (solid_at(Vector2(x - 14, y)) and solid_at(Vector2(x + 14, y))):
		y += 4.0
	if kind == "barrel":
		barrels.append(Vector2(x, y + 3))
		return
	for i in stack:
		var r := Rect2(x - size.x / 2, y - size.y * (i + 1) + 4, size.x, size.y)
		_add_rect(r, kind)


# ---------------------------------------------------------------- layouts
# W/2 is the middle: the *2 helpers build the same thing on both sides, so teams are even.

func _tunnel2(pts: Array, r: float) -> void:
	_tunnel(pts, r)
	_tunnel(pts.map(_mirror), r)


func _room2(c: Vector2, half: Vector2) -> void:
	var r := minf(half.x, half.y) * 0.8
	_box(c, half, r, true)
	_box(_mirror(c), half, r, true)


func _ledge(c: Vector2, half: float, r := 34.0) -> void:
	_line(c - Vector2(half, 0), c + Vector2(half, 0), r, false)


func _ledge2(c: Vector2, half: float, r := 34.0) -> void:
	_ledge(c, half, r)
	_ledge(_mirror(c), half, r)


## Hill outline: give the left half, the right half is mirrored.
func _hills2(pts: Array) -> void:
	var all := pts.duplicate()
	for i in range(pts.size() - 2, -1, -1):
		all.append(_mirror(pts[i]))
	_hills(all)


## Concrete bunker you can stand on and shoot out of.
func _bunker2(x: float, y: float, w: float, h: float) -> void:
	_rect(x, y, w, 26, "wall", true)
	_rect(x, y + 26, 26, h * 0.42, "wall", true)
	_rect(x + w - 26, y + 26, 26, h * 0.3, "wall", true)


func _layout_jungle() -> void:
	_hills2([Vector2(0, 1500), Vector2(500, 1720), Vector2(1150, 2050), Vector2(1700, 1800), Vector2(2250, 1980),
		Vector2(2750, 1640), Vector2(3300, 2020), Vector2(3840, 2420)])
	_start_carving()
	_tunnel2([Vector2(420, 2900), Vector2(1400, 3180), Vector2(2600, 3080), Vector2(3840, 3260)], 135)       # deep tunnel
	_tunnel2([Vector2(800, 2480), Vector2(1650, 2580), Vector2(2450, 2420), Vector2(3150, 2650), Vector2(3840, 2800)], 105)
	_tunnel2([Vector2(1010, 1900), Vector2(900, 2250), Vector2(640, 2560), Vector2(460, 2900)], 92)
	_tunnel2([Vector2(2300, 1850), Vector2(2200, 2150), Vector2(2380, 2430)], 88)
	_tunnel2([Vector2(1650, 2580), Vector2(1500, 3100)], 88)
	_tunnel2([Vector2(3150, 2650), Vector2(2950, 3080)], 88)
	_tunnel([Vector2(3840, 2250), Vector2(3840, 3260)], 150)
	_room2(Vector2(1650, 2560), Vector2(330, 160))
	_room2(Vector2(2650, 3060), Vector2(380, 190))
	_box(Vector2(3840, 3220), Vector2(620, 220), 170, true)
	_ledge(Vector2(3840, 3130), 150)
	_ledge2(Vector2(3560, 2880), 90, 28)
	for v in [[Vector2(640, 1050), 230], [Vector2(1500, 1180), 200], [Vector2(2350, 1130), 260], [Vector2(3150, 1330), 180],
			[Vector2(1050, 560), 200], [Vector2(1950, 640), 180], [Vector2(2950, 700), 240]]:
		_ledge2(v[0], v[1], 48.0)
	_ledge(Vector2(3840, 1040), 330, 56)
	_ledge(Vector2(3840, 420), 190, 44)
	_rect(3390, 2090, 900, 24, "wood")
	_rect(1820, 1500, 300, 22, "wood", true)
	_rect(3260, 1720, 260, 22, "wood", true)
	_rect(2560, 1380, 220, 22, "wood", true)
	_bunker2(1000, 1830, 330, 190)


func _layout_caverns() -> void:
	field.fill(200.0)
	_start_carving()
	for v in [[Vector2(850, 700), Vector2(560, 340)], [Vector2(2300, 640), Vector2(560, 300)], [Vector2(720, 1900), Vector2(480, 370)],
			[Vector2(2100, 1850), Vector2(620, 330)], [Vector2(1250, 3130), Vector2(780, 330)], [Vector2(2750, 3050), Vector2(520, 300)]]:
		_room2(v[0], v[1])
	_box(Vector2(3840, 760), Vector2(680, 380), 250, true)
	_box(Vector2(3840, 1950), Vector2(860, 480), 280, true)
	_box(Vector2(3840, 3150), Vector2(620, 320), 210, true)
	for t in [[Vector2(850, 800), Vector2(1500, 900), Vector2(2300, 720)], [Vector2(2300, 700), Vector2(3000, 860), Vector2(3840, 800)],
			[Vector2(600, 800), Vector2(480, 1300), Vector2(700, 1900)], [Vector2(2300, 750), Vector2(2250, 1300), Vector2(2100, 1800)],
			[Vector2(800, 1950), Vector2(1400, 1820), Vector2(2100, 1900)], [Vector2(2200, 1900), Vector2(2900, 2060), Vector2(3700, 1980)],
			[Vector2(650, 2000), Vector2(560, 2600), Vector2(1100, 3100)], [Vector2(1900, 1950), Vector2(1750, 2550), Vector2(1500, 3000)],
			[Vector2(1500, 3200), Vector2(2100, 3260), Vector2(2750, 3150)], [Vector2(2750, 3150), Vector2(3300, 3280), Vector2(3840, 3200)],
			[Vector2(3250, 2150), Vector2(2950, 2550), Vector2(2800, 3000)]]:
		_tunnel2(t, 118)
	_tunnel([Vector2(3840, 900), Vector2(3840, 1700)], 125)
	_tunnel([Vector2(3840, 2200), Vector2(3840, 3000)], 125)
	for v in [[Vector2(760, 740), 150], [Vector2(1080, 560), 80], [Vector2(2250, 690), 160], [Vector2(560, 1820), 110], [Vector2(880, 2030), 110],
			[Vector2(1900, 1880), 130], [Vector2(2350, 1720), 110], [Vector2(950, 3080), 160], [Vector2(1550, 3180), 130], [Vector2(2700, 3060), 150],
			[Vector2(3450, 800), 110], [Vector2(3420, 1850), 150], [Vector2(3560, 2150), 100], [Vector2(3500, 3190), 110]]:
		_ledge2(v[0], v[1], 28.0)
	_ledge(Vector2(3840, 1900), 210, 34)
	_rect(3700, 1330, 280, 22, "wood")
	_rect(3700, 2560, 280, 22, "wood")
	_rect(1620, 1010, 240, 22, "wood", true)


func _layout_frozen() -> void:
	_hills2([Vector2(0, 1900), Vector2(480, 2020), Vector2(980, 1500), Vector2(1500, 880), Vector2(1900, 1080), Vector2(2350, 1640),
		Vector2(2800, 1480), Vector2(3250, 1900), Vector2(3840, 2350)])
	_start_carving()
	_tunnel2([Vector2(330, 1950), Vector2(800, 2150), Vector2(1550, 2050), Vector2(2250, 2200), Vector2(3000, 2150), Vector2(3840, 2350)], 112)
	_tunnel2([Vector2(1560, 830), Vector2(1500, 1300), Vector2(1550, 2050)], 105)
	_tunnel2([Vector2(1050, 1430), Vector2(1500, 1560), Vector2(2280, 1640)], 88)
	_tunnel2([Vector2(800, 2150), Vector2(600, 2700), Vector2(1200, 3080)], 105)
	_tunnel2([Vector2(2250, 2200), Vector2(2150, 2700), Vector2(2300, 3050)], 100)
	_tunnel2([Vector2(1550, 2050), Vector2(1450, 2600), Vector2(1500, 3000)], 90)
	_room2(Vector2(1530, 2030), Vector2(430, 230))
	_room2(Vector2(1500, 3080), Vector2(620, 220))
	_box(Vector2(3840, 3080), Vector2(1700, 230), 180, true)
	_tunnel([Vector2(3840, 2250), Vector2(3840, 3080)], 140)
	_ledge2(Vector2(1530, 2070), 160, 30)
	_ledge2(Vector2(2800, 3090), 180, 30)
	_ledge(Vector2(3840, 3060), 200, 32)
	_ledge2(Vector2(1300, 3110), 140, 28)
	for v in [[Vector2(520, 1250), 200], [Vector2(850, 700), 180], [Vector2(2350, 1000), 200], [Vector2(2900, 780), 220], [Vector2(3300, 1300), 190], [Vector2(2150, 420), 170]]:
		_ledge2(v[0], v[1], 46.0)
	_ledge(Vector2(3840, 940), 280, 52)
	_ledge(Vector2(3840, 1540), 210, 44)
	_rect(3420, 2020, 840, 24, "wood")
	_rect(1820, 780, 260, 22, "wood", true)
	_rect(2660, 1240, 250, 22, "wood", true)
	_bunker2(2640, 1290, 300, 180)


func _layout_canyon() -> void:
	_hills2([Vector2(0, 1420), Vector2(900, 1450), Vector2(1100, 2250), Vector2(1750, 2330), Vector2(1930, 1560), Vector2(2650, 1540),
		Vector2(2850, 2620), Vector2(3840, 2700)])
	_start_carving()
	_tunnel2([Vector2(380, 1350), Vector2(380, 1950), Vector2(1200, 2180)], 100)
	_tunnel2([Vector2(380, 1950), Vector2(520, 2800), Vector2(1500, 3120), Vector2(2700, 3180), Vector2(3840, 3260)], 125)
	_tunnel2([Vector2(1650, 2240), Vector2(2300, 2100), Vector2(2950, 2380)], 105)
	_tunnel2([Vector2(1430, 2250), Vector2(1400, 3080)], 98)
	_tunnel2([Vector2(2300, 1480), Vector2(2300, 2080)], 90)
	_tunnel2([Vector2(2350, 2150), Vector2(2450, 2700), Vector2(2350, 3150)], 92)
	_tunnel([Vector2(3840, 2600), Vector2(3840, 3260)], 135)
	_room2(Vector2(2300, 2080), Vector2(320, 180))
	_room2(Vector2(620, 2720), Vector2(300, 190))
	_room2(Vector2(2500, 3170), Vector2(420, 190))
	for v in [[Vector2(1420, 1250), 220], [Vector2(620, 820), 210], [Vector2(1900, 780), 200], [Vector2(2950, 1050), 210], [Vector2(3250, 1900), 170], [Vector2(1330, 1750), 150]]:
		_ledge2(v[0], v[1], 50.0)
	_ledge(Vector2(3840, 760), 260, 52)
	_line(Vector2(3560, 1540), Vector2(3840, 1440), 62, false)      # stone arch over the canyon
	_line(Vector2(4120, 1540), Vector2(3840, 1440), 62, false)
	_ledge(Vector2(3840, 2260), 190, 48)
	_rect(2640, 1535, 420, 22, "wood", true)
	_rect(3420, 2020, 200, 22, "wood", true)
	_rect(1080, 1500, 240, 22, "wood", true)
	_bunker2(560, 1250, 330, 190)


func _layout_foundry() -> void:
	var w := WORLD.size.x
	_box(Vector2(w / 2, 3780), Vector2(w / 2 + 200, 300), 10, false)
	var solid_floor := field.duplicate()
	_box(Vector2(w / 2, 2300), Vector2(w / 2 + 200, 1400), 10, false)
	_start_carving()
	field = solid_floor
	_box(Vector2(0, 2300), Vector2(110, 1500), 8, false)
	_box(Vector2(w, 2300), Vector2(110, 1500), 8, false)
	for b in [[Vector2(1150, 3400), Vector2(360, 160)], [Vector2(2650, 3420), Vector2(240, 220)], [Vector2(1900, 2450), Vector2(170, 170)], [Vector2(3250, 1900), Vector2(150, 200)], [Vector2(900, 1700), Vector2(200, 130)]]:
		_box(b[0], b[1], 8, false)
		_box(_mirror(b[0]), b[1], 8, false)
	_box(Vector2(w / 2, 2500), Vector2(330, 120), 8, false)
	# walkways: [x, y, length]
	for r in [[110, 2950, 620], [1650, 3080, 520], [2950, 3120, 460], [900, 2720, 560], [2350, 2780, 420], [110, 2430, 480], [1050, 2300, 420],
			[2400, 2380, 640], [420, 2050, 520], [1500, 1980, 520], [2300, 1950, 430], [110, 1500, 420], [1450, 1560, 640], [2500, 1500, 420],
			[700, 1150, 520], [1700, 1100, 420], [2750, 1120, 420], [350, 760, 360], [1250, 700, 420], [2300, 640, 380]]:
		_rect(r[0], r[1], r[2], 24, "metal", true)
	for r in [[w / 2 - 320, 3050, 640], [w / 2 - 480, 2050, 960], [w / 2 - 260, 1560, 520], [w / 2 - 400, 1080, 800], [w / 2 - 220, 620, 440]]:
		_rect(r[0], r[1], r[2], 24, "metal")
	for r in [[1430, 2324, 200], [2380, 2560, 200], [900, 2074, 190], [2040, 1584, 200], [1190, 1174, 190], [2720, 1300, 190]]:
		_rect(r[0], r[1], 32, r[2], "wall", true)
	_rect(w / 2 - 16, 1860, 32, 190, "wall")
	_rect(w / 2 - 16, 900, 32, 180, "wall")


## A volcano with an open crater. Tunnels lead from its sides to the big lava hall inside.
func _layout_lava() -> void:
	_hills2([Vector2(0, 1900), Vector2(520, 2120), Vector2(1050, 1760), Vector2(1650, 2180), Vector2(2250, 2060), Vector2(2800, 1420),
		Vector2(3250, 800), Vector2(3480, 780), Vector2(3840, 1450)])
	_start_carving()
	_tunnel([Vector2(3840, 1300), Vector2(3840, 2500)], 165)                                                  # the crater
	_box(Vector2(3840, 2560), Vector2(860, 310), 230, true)                                                   # the lava hall
	_tunnel([Vector2(3840, 2700), Vector2(3840, 3300)], 135)
	_tunnel2([Vector2(300, 2950), Vector2(1200, 3230), Vector2(2300, 3130), Vector2(3100, 3290), Vector2(3840, 3280)], 128)      # deep tunnel
	_tunnel2([Vector2(2560, 1640), Vector2(2850, 2050), Vector2(3250, 2430)], 105)
	_tunnel2([Vector2(3060, 1020), Vector2(3260, 1400), Vector2(3300, 1800), Vector2(3840, 1900)], 92)
	_tunnel2([Vector2(1840, 2090), Vector2(1780, 2420), Vector2(1500, 2640)], 96)
	_tunnel2([Vector2(560, 2040), Vector2(600, 2450), Vector2(380, 2930)], 100)
	_tunnel2([Vector2(600, 2450), Vector2(1400, 2660), Vector2(2300, 2560), Vector2(3150, 2620)], 108)
	_tunnel2([Vector2(1420, 2660), Vector2(1300, 3200)], 92)
	_tunnel2([Vector2(2400, 2560), Vector2(2520, 3140)], 92)
	_room2(Vector2(1420, 2640), Vector2(400, 200))
	_room2(Vector2(2350, 3150), Vector2(380, 180))
	_ledge(Vector2(3840, 2470), 230, 36)
	_ledge2(Vector2(3340, 2690), 120, 28)
	_ledge2(Vector2(1420, 2690), 140, 28)
	_ledge(Vector2(3840, 3190), 120, 28)
	for v in [[Vector2(480, 1380), 230], [Vector2(1250, 1130), 210], [Vector2(2050, 1420), 220], [Vector2(850, 640), 200], [Vector2(1800, 720), 210],
			[Vector2(2600, 900), 190], [Vector2(2900, 300), 200]]:
		_ledge2(v[0], v[1], 48.0)
	_ledge(Vector2(3840, 420), 230, 50)
	_rect(3500, 1090, 680, 24, "wood")
	_rect(3700, 1560, 280, 22, "wood")
	_rect(3700, 2140, 280, 22, "wood")
	_rect(1480, 1660, 280, 22, "wood", true)
	_rect(2360, 1240, 240, 22, "wood", true)
	_bunker2(870, 1580, 330, 190)


## Floating island: flat on top, round below.
func _island(c: Vector2, half: float, deep: float) -> void:
	_apply(Rect2(c.x - half, c.y, half * 2.0, deep), func(p: Vector2) -> float:
		var t := (p.x - c.x) / half
		return minf(p.y - c.y, (c.y + deep * (1.0 - t * t) - p.y) * 0.6), false)


func _island2(c: Vector2, half: float, deep: float) -> void:
	_island(c, half, deep)
	_island(_mirror(c), half, deep)


## Big islands with caves, temples on top, and soft hills far below.
func _layout_temple() -> void:
	_hills2([Vector2(0, 3230), Vector2(700, 3440), Vector2(1500, 3240), Vector2(2350, 3480), Vector2(3150, 3270), Vector2(3840, 3450)])
	_island(Vector2(3840, 1900), 680, 470)
	_island(Vector2(3840, 960), 430, 270)
	_island(Vector2(3840, 2760), 460, 300)
	for v in [[Vector2(1300, 2080), 720, 520], [Vector2(2560, 2560), 440, 310], [Vector2(480, 2820), 400, 270], [Vector2(2480, 1400), 420, 270],
			[Vector2(820, 1260), 400, 260], [Vector2(1650, 720), 280, 180], [Vector2(2950, 640), 260, 170], [Vector2(560, 480), 260, 170], [Vector2(1620, 2920), 300, 190]]:
		_island2(v[0], v[1], v[2])
	_start_carving()
	_tunnel2([Vector2(830, 2010), Vector2(1060, 2290), Vector2(1540, 2290), Vector2(1770, 2010)], 90)
	_room2(Vector2(1300, 2310), Vector2(260, 115))
	_tunnel([Vector2(3400, 1830), Vector2(3600, 2095), Vector2(4080, 2095), Vector2(4280, 1830)], 90)
	_box(Vector2(3840, 2105), Vector2(270, 115), 90, true)
	_rect(3560, 1540, 560, 30, "temple")
	_rect(3700, 700, 280, 28, "temple")
	_rect(1080, 1740, 440, 30, "temple", true)
	_rect(2350, 1130, 260, 28, "temple", true)
	_rect(2060, 2180, 260, 26, "stone", true)
	_rect(2930, 2150, 230, 26, "stone", true)
	_rect(1420, 1290, 420, 26, "stone", true)
	_rect(3080, 1180, 260, 26, "stone", true)
	_rect(2060, 960, 220, 26, "stone", true)
	_rect(3000, 2960, 300, 26, "stone", true)
	_rect(980, 2790, 220, 26, "stone", true)


## A cut-open tower: floors with a hole to fly through, and walls with doors on both sides.
func _tower(x0: float, x1: float, roof: float, storey: float, sides: Array) -> void:
	var middle := WORLD.size.x / 2
	var both := x0 < middle and x1 > middle       # the tower in the middle is not mirrored
	var y := roof + storey
	var n := 0
	while y < 3480.0 - 250.0:
		var hole := lerpf(x0, x1, 0.5 if both and n % 2 == 0 else ([0.28, 0.72][n % 2]))
		if both and n % 2 == 1:
			_rect(x0 + 230, y, x1 - x0 - 460, 24, "floor")
		else:
			var from := -float(SIDE) if x0 < 100.0 else x0      # up to the painted edge
			_rect(from, y, hole - 105 - from, 24, "floor", not both)
			_rect(hole + 105, y, x1 - hole - 105, 24, "floor", not both)
		y += storey
		n += 1
	y = roof
	while y < 3480.0 - 250.0:
		var h := minf(storey, 3480.0 - y) - 215.0      # the door is as high as a flying soldier needs
		for x in sides:
			_rect(x, y + 44, 28, h - 44, "panel", not both)
		y += storey


func _layout_neon() -> void:
	var w := WORLD.size.x
	var towers := [[-300.0, 860.0, 1560.0], [1180.0, 2160.0, 1040.0], [2480.0, 3140.0, 1960.0]]
	_box(Vector2(w / 2, 3780), Vector2(w / 2 + 200, 300), 10, false)
	var street := field.duplicate()
	for t in towers:
		for m in [false, true]:
			var c := Vector2((t[0] + t[1]) / 2, (t[2] + 3600.0) / 2)
			_box(_mirror(c) if m else c, Vector2((t[1] - t[0]) / 2, (3600.0 - t[2]) / 2), 6, false)
	_box(Vector2(w / 2, 2480), Vector2(420, 1120), 6, false)
	_start_carving()
	field = street
	for t in towers:                               # roofs
		for m in [false, true]:
			var c := Vector2((t[0] + t[1]) / 2, t[2] + 24)
			_box(_mirror(c) if m else c, Vector2((t[1] - t[0]) / 2, 24), 6, false)
	_box(Vector2(w / 2 - 260, 1384), Vector2(160, 24), 6, false)
	_box(Vector2(w / 2 + 260, 1384), Vector2(160, 24), 6, false)
	_tower(20, 860, 1560, 420, [832.0])
	_tower(1180, 2160, 1040, 420, [1180.0, 2132.0])
	_tower(2480, 3140, 1960, 420, [2480.0, 3112.0])
	_tower(3420, 4260, 1360, 420, [3420.0, 4232.0])
	for b in [[860, 2400, 320], [2160, 2090, 320], [2160, 2880, 320], [3140, 2620, 280], [860, 1810, 190]]:      # bridges between the towers
		_rect(b[0], b[1], b[2], 24, "floor", true)
	for b in [[230, 1120, 400], [760, 660, 360], [1500, 560, 340], [2280, 1420, 380], [2700, 900, 420], [3080, 1660, 180]]:   # flying platforms
		_rect(b[0], b[1], b[2], 26, "floor", true)
	_rect(3620, 820, 440, 26, "floor")
	_rect(3720, 300, 240, 26, "floor")


## Crates, sandbags and fuel barrels spread over the ground (the same on every phone).
func _scatter_cover() -> void:
	var used := []
	var flat := _surface.filter(func(s): return absf(s[0].y - s[1].y) < 3.0)
	for i in 900:
		if used.size() >= 44 or flat.is_empty():
			break
		var p: Vector2 = flat[_rng.randi() % flat.size()][0]
		if solid_at(p + Vector2(0, -20)) or solid_at(p + Vector2(0, -170)) or p.x < 250 or p.x > WORLD.size.x - 250:
			continue
		if index >= LAVA and not (solid_at(p + Vector2(-60, 26)) and solid_at(p + Vector2(110, 26))):      # not over an edge
			continue
		if used.any(func(q): return q.distance_to(p) < 330.0):
			continue
		used.append(p)
		match used.size() % 5:
			0, 2: _on_ground(p.x, p.y - 40, "barrel")
			1: _on_ground(p.x, p.y - 40, "crate", 1 if _is_cave(p) else 1 + _rng.randi() % 2)
			3: sandbags.append(p)
			4:
				_on_ground(p.x, p.y - 40, "crate")
				_on_ground(p.x + 60, p.y - 60, "barrel")


# ---------------------------------------------------------------- queries

func _index_rect(r: Rect2) -> void:
	for y in range(int(r.position.y / NAV), int(r.end.y / NAV) + 1):
		for x in range(int(r.position.x / NAV), int(r.end.x / NAV) + 1):
			var k := y * 1000 + x
			if not _rect_cells.has(k):
				_rect_cells[k] = []
			_rect_cells[k].append(r)


func solid_at(p: Vector2) -> bool:
	if p.x <= 0.0 or p.x >= WORLD.size.x or p.y >= WORLD.size.y:
		return true
	if p.y < 0.0:
		return p.y < CEILING
	var gx := p.x / CELL
	var gy := p.y / CELL
	var x := int(gx)
	var y := int(gy)
	var i := y * FW + x
	var tx := gx - x
	var top := lerpf(field[i], field[i + 1], tx)
	var low := lerpf(field[i + FW], field[i + FW + 1], tx)
	if lerpf(top, low, gy - y) > 0.0:
		return true
	for r in _rect_cells.get(int(p.y / NAV) * 1000 + int(p.x / NAV), []):
		if r.has_point(p):
			return true
	return false


# ---------------------------------------------------------------- collision

func _build_collisions() -> void:
	var body := StaticBody2D.new()
	add_child(body)
	var segs := PackedVector2Array()
	for y in FH - 1:
		for x in FW - 1:
			var i := y * FW + x
			var a := field[i]
			var b := field[i + 1]
			var c := field[i + FW + 1]
			var d := field[i + FW]
			var m := int(a > 0.0) | int(b > 0.0) << 1 | int(c > 0.0) << 2 | int(d > 0.0) << 3
			if m == 0 or m == 15:
				continue
			var o := Vector2(x, y) * CELL
			var pts := []
			if (a > 0.0) != (b > 0.0):
				pts.append(o + Vector2(CELL * a / (a - b), 0))
			if (b > 0.0) != (c > 0.0):
				pts.append(o + Vector2(CELL, CELL * b / (b - c)))
			if (c > 0.0) != (d > 0.0):
				pts.append(o + Vector2(CELL * d / (d - c), CELL))
			if (d > 0.0) != (a > 0.0):
				pts.append(o + Vector2(0, CELL * a / (a - d)))
			for k in range(0, pts.size() - 1, 2):
				if pts[k].distance_squared_to(pts[k + 1]) < 0.01:
					continue
				segs.append(pts[k])
				segs.append(pts[k + 1])
				# flat enough and open above = ground surface (used for plants and grass)
				var dir: Vector2 = pts[k + 1] - pts[k]
				if absf(dir.y) < absf(dir.x) * 1.1 and (c > 0.0 or d > 0.0) and not (a > 0.0 and b > 0.0):
					_surface.append([pts[k], pts[k + 1]] if dir.x > 0.0 else [pts[k + 1], pts[k]])
	var shape := ConcavePolygonShape2D.new()
	shape.segments = segs
	var cs := CollisionShape2D.new()
	cs.shape = shape
	body.add_child(cs)
	_scatter_cover()
	var all := []
	for r in rects:
		all.append(r["rect"])
	# world edges
	all.append(Rect2(-100, CEILING - 100, 100, WORLD.size.y - CEILING + 300))
	all.append(Rect2(WORLD.size.x, CEILING - 100, 100, WORLD.size.y - CEILING + 300))
	all.append(Rect2(0, CEILING - 100, WORLD.size.x, 100))
	all.append(Rect2(0, WORLD.size.y, WORLD.size.x, 100))
	for r in all:
		var box := RectangleShape2D.new()
		box.size = r.size
		var c2 := CollisionShape2D.new()
		c2.shape = box
		c2.position = r.get_center()
		body.add_child(c2)


# ---------------------------------------------------------------- bot paths, spawns, pickups

func _body_fits(p: Vector2) -> bool:
	for y in [28, 0, -28, -56, -84]:
		if solid_at(p + Vector2(0, y)) or solid_at(p + Vector2(-23, y)) or solid_at(p + Vector2(23, y)):
			return false
	return true


func _build_nav() -> void:
	nav = AStarGrid2D.new()
	nav.region = Rect2i(0, 0, NW, NH)
	nav.cell_size = Vector2(NAV, NAV)
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.update()
	var open := {}
	for y in NH:
		for x in NW:
			var c := Vector2i(x, y)
			if _body_fits(nav_pos(c)):
				open[c] = 0
	# keep only the biggest connected area, so nobody spawns in a sealed pocket
	var best := 0
	var best_n := 0
	var area := 0
	for start in open:
		if open[start] != 0:
			continue
		area += 1
		var stack := [start]
		open[start] = area
		var count := 0
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			count += 1
			for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if open.get(c + d, -1) == 0:
					open[c + d] = area
					stack.append(c + d)
		if count > best_n:
			best_n = count
			best = area
	for y in NH:
		for x in NW:
			if open.get(Vector2i(x, y), -1) != best:
				nav.set_point_solid(Vector2i(x, y))


func nav_pos(c: Vector2i) -> Vector2:
	return Vector2(c.x + 0.5, c.y + 0.5) * NAV


func nav_cell(p: Vector2) -> Vector2i:
	var c := Vector2i(clampi(int(p.x / NAV), 0, NW - 1), clampi(int(p.y / NAV), 0, NH - 1))
	if not nav.is_point_solid(c):
		return c
	var best := Vector2i(-1, -1)
	var bd := INF
	for y in range(maxi(0, c.y - 3), mini(NH, c.y + 4)):
		for x in range(maxi(0, c.x - 3), mini(NW, c.x + 4)):
			var q := Vector2i(x, y)
			if not nav.is_point_solid(q) and nav_pos(q).distance_squared_to(p) < bd:
				bd = nav_pos(q).distance_squared_to(p)
				best = q
	return best


## Route for a bot, as body positions. Empty if there is none.
func find_path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := nav_cell(from)
	var b := nav_cell(to)
	if a.x < 0 or b.x < 0:
		return PackedVector2Array()
	var out := nav.get_point_path(a, b)
	for i in out.size():
		out[i] += Vector2(NAV, NAV) * 0.5
	return out


func _place_points() -> void:
	var stand := []
	for y in range(4, NH - 1):
		for x in NW:
			var c := Vector2i(x, y)
			if nav.is_point_solid(c) or not nav.is_point_solid(c + Vector2i.DOWN):
				continue
			var p := nav_pos(c)
			while _body_fits(p + Vector2(0, 4)) and p.y < WORLD.size.y:
				p.y += 4.0
			if solid_at(p + Vector2(0, 40)):
				stand.append(p)
	spawns_all = _spread(stand, 26)
	for p in spawns_all:
		if p.x < WORLD.size.x * 0.45:
			spawns_red.append(p)
		elif p.x > WORLD.size.x * 0.55:
			spawns_blue.append(p)
	for p in _spread(stand, 26):
		pickup_spots.append(p + Vector2(0, 12))
	_place_flags(stand)


## Two flat, open places near the ends of the map, as equal as possible for both teams.
func _place_flags(stand: Array) -> void:
	var sides := [[], []]
	for p in stand:
		var red: bool = p.x < WORLD.size.x / 2
		var x: float = p.x if red else WORLD.size.x - p.x
		if x < 500.0 or x > 1500.0:
			continue
		var y: float = p.y
		while not solid_at(Vector2(p.x, y)) and y < p.y + 60.0:
			y += 1.0
		var flat := true
		for dx in [-44.0, -22.0, 22.0, 44.0]:
			flat = flat and solid_at(Vector2(p.x + dx, y + 12)) and not solid_at(Vector2(p.x + dx, y - 14))
		for up in [40.0, 80.0, 120.0]:
			flat = flat and not solid_at(Vector2(p.x - 40, y - up)) and not solid_at(Vector2(p.x + 40, y - up))
		for b in barrels + pickup_spots:
			flat = flat and b.distance_to(p) > 110.0
		if flat:
			sides[0 if red else 1].append(Vector2(p.x, y))
	var best := INF
	for a in sides[0]:
		for b in sides[1]:
			var score: float = _mirror(b).distance_to(a) + absf(a.x - 950.0) * 0.3
			if score < best:
				best = score
				flag_spots = [a, b]
	if flag_spots.is_empty():              # never expected: use the outermost standing places
		stand.sort_custom(func(a, b): return a.x < b.x)
		flag_spots = [stand.front() + Vector2(0, 34), stand.back() + Vector2(0, 34)]


## Pick n points that are far from each other.
func _spread(points: Array, n: int) -> Array:
	var out := [points[_rng.randi() % points.size()]]
	while out.size() < mini(n, points.size()):
		var best: Vector2 = points[0]
		var bd := -1.0
		for p in points:
			var d := INF
			for q in out:
				d = minf(d, p.distance_squared_to(q))
			d *= _rng.randf_range(0.6, 1.0)
			if d > bd:
				bd = d
				best = p
		out.append(best)
	return out


# ---------------------------------------------------------------- visuals

func _build_visuals() -> void:
	var m: Dictionary = MAPS[index]
	var noise := make_noise_texture()
	var layer := CanvasLayer.new()
	layer.layer = -10
	add_child(layer)
	var sky := ColorRect.new()
	sky.set_anchors_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sky_mat = sky_material(index, noise)
	sky.material = _sky_mat
	if phone:
		_sky_view = SubViewport.new()
		_sky_view.disable_3d = true
		_sky_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_sky_view.add_child(sky)
		layer.add_child(_sky_view)
		var show := TextureRect.new()
		show.set_anchors_preset(Control.PRESET_FULL_RECT)
		show.mouse_filter = Control.MOUSE_FILTER_IGNORE
		show.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		show.texture = _sky_view.get_texture()
		layer.add_child(show)
	else:
		layer.add_child(sky)

	var data := PackedFloat32Array()
	data.resize(FW * FH * 2)
	for i in FW * FH:
		data[i * 2] = clampf(field[i], -400, 400)
		data[i * 2 + 1] = clampf(back[i], -400, 400)
	var img := Image.create_from_data(FW, FH, false, Image.FORMAT_RGF, data.to_byte_array())
	img.convert(Image.FORMAT_RGH)
	var field_tex := ImageTexture.create_from_image(img)
	var ground := Node2D.new()
	for x in range(0, int(WORLD.size.x), TILE):
		ground.add_child(_ground_tile(Vector2(x, 0), Vector2(TILE, TILE), field_tex, noise, m))
	for x in [-SIDE, int(WORLD.size.x)]:      # the edge of the map simply continues
		ground.add_child(_ground_tile(Vector2(x, 0), Vector2(SIDE, TILE), field_tex, noise, m))

	var scenery := Node2D.new()       # trees behind the ground line
	scenery.draw.connect(_draw_scenery.bind(scenery))
	scenery.name = "Scenery"            # the ship of the airdrop flies in front of it
	add_child(scenery)
	add_child(ground)
	var built := Node2D.new()
	built.draw.connect(_draw_built.bind(built))
	add_child(built)
	for p in barrels:
		var b := Sprite2D.new()
		b.texture = load("res://assets2d/props/barrel.png")
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		b.scale = Vector2(0.33, 0.33)
		b.position = p + Vector2(0, -31)
		add_child(b)
		_barrel_nodes.append(b)
	_front = Node2D.new()             # grass and bushes in front of the soldiers
	_front.z_as_relative = false
	_front.z_index = 4
	for n in [scenery, built, _front]:
		n.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_front.draw.connect(_draw_front.bind(_front))
	add_child(_front)
	_add_lamps()
	for mat in _paint_mats:
		_set_lamps(mat)
	_paint()
	for i in barrels.size():
		_barrel_nodes[i].self_modulate = light_at(barrels[i])


## One tile: a SubViewport that paints the rock once, and a rectangle that shows it.
func _ground_tile(at: Vector2, size: Vector2, field_tex: Texture2D, noise: Texture2D, m: Dictionary) -> ColorRect:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/terrain_bake.gdshader")
	mat.set_shader_parameter("noise_tex", noise)
	mat.set_shader_parameter("rock_a", Color(m["rock"][0]))
	mat.set_shader_parameter("rock_b", Color(m["rock"][1]))
	mat.set_shader_parameter("top_a", Color(m["top"][0]))
	mat.set_shader_parameter("top_b", Color(m["top"][1]))
	mat.set_shader_parameter("top_size", m["top_size"])
	mat.set_shader_parameter("back_light", m["back"])
	mat.set_shader_parameter("metal", _steel())
	mat.set_shader_parameter("lava", 1.0 if index == LAVA else 0.0)
	mat.set_shader_parameter("world", WORLD.size)
	var paper := ColorRect.new()
	paper.material = mat
	var view := SubViewport.new()
	view.disable_3d = true
	view.transparent_bg = true
	view.size = Vector2i(size if not phone else size * 0.6)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED      # see _paint
	view.render_target_clear_mode = SubViewport.CLEAR_MODE_ONCE
	paper.size = view.size
	view.add_child(paper)
	add_child(view)
	_bakes.append(view)

	var tile := ColorRect.new()
	tile.position = at
	tile.size = size
	tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var show := ShaderMaterial.new()
	show.shader = load("res://shaders/terrain.gdshader")
	show.set_shader_parameter("baked", view.get_texture())
	tile.material = show
	_ground_mats.append(show)
	_paint_mats.append(mat)
	for each in [mat, show]:
		each.set_shader_parameter("field", field_tex)
		each.set_shader_parameter("dims", Vector2(FW, FH))
		each.set_shader_parameter("tile_pos", at)
		each.set_shader_parameter("tile_size", size)
	return tile


## Paints the rock strip by strip, one in every frame. All at once is too much work for one frame.
func _paint() -> void:
	_paint_no += 1
	var mine := _paint_no
	for i in _bakes.size():
		var view: SubViewport = _bakes[i]
		var paper: ColorRect = view.get_child(0)
		var at: Vector2 = _ground_mats[i].get_shader_parameter("tile_pos")
		var size: Vector2 = _ground_mats[i].get_shader_parameter("tile_size")
		var rows := maxi(1, STRIP / view.size.x)
		for y in range(0, view.size.y, rows):
			var h := mini(rows, view.size.y - y)
			paper.position = Vector2(0, y)
			paper.size = Vector2(view.size.x, h)
			_paint_mats[i].set_shader_parameter("tile_pos", at + Vector2(0, size.y * y / view.size.y))
			_paint_mats[i].set_shader_parameter("tile_size", Vector2(size.x, size.y * h / view.size.y))
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			if mine != _paint_no:             # started again meanwhile
				return
	painted = true


## Lamps never change, so their light is painted together with the rock.
func _set_lamps(mat: ShaderMaterial) -> void:
	var area := Rect2(mat.get_shader_parameter("tile_pos"), mat.get_shader_parameter("tile_size")).grow(470)
	var pos := PackedVector4Array()
	var cols := PackedVector4Array()
	for p in lamps:
		if pos.size() < 32 and area.has_point(p):
			pos.append(Vector4(p.x, p.y, 470.0, 1.15))
			cols.append(Vector4(_lamp_col.r, _lamp_col.g, _lamp_col.b, 1))
	mat.set_shader_parameter("light_count", pos.size())
	pos.resize(32)
	cols.resize(32)
	mat.set_shader_parameter("lights", pos)
	mat.set_shader_parameter("light_cols", cols)


func _covered(p: Vector2) -> bool:
	return solid_at(p + Vector2(0, -30)) or solid_at(p + Vector2(0, -90))


func _is_cave(p: Vector2) -> bool:
	var x := clampi(int(p.x / CELL), 0, FW - 1)
	var y := clampi(int((p.y - 60) / CELL), 0, FH - 1)
	return back[y * FW + x] > 0.0


func _pic(name: String) -> Texture2D:
	if not _pics.has(name):
		_pics[name] = load("res://assets2d/props/%s.png" % name)
	return _pics[name]


## Draw a prop picture standing on p. k = scale, may be mirrored.
func _prop(n: Node2D, name: String, p: Vector2, k: float, flip: bool, col := Color.WHITE, turn := 0.0) -> void:
	_in_section(n, p, [_pic(name), p, k, flip, col, turn])


## Props are drawn by one child node per 800 pixels of map, so Godot can skip the sections
## that are not on the screen.
func _in_section(n: Node2D, p: Vector2, what: Array) -> void:
	var name := "s%d" % int(p.x / 800.0)
	var part := n.get_node_or_null(name) as Node2D
	if part == null:
		part = Node2D.new()
		part.name = name
		part.set_meta("props", [])
		part.draw.connect(_draw_section.bind(part))
		n.add_child(part)
	part.get_meta("props").append(what)
	part.queue_redraw()


func _draw_section(n: Node2D) -> void:
	for d in n.get_meta("props"):
		if d[0] is Texture2D:
			var s: Vector2 = d[0].get_size() * d[2]
			n.draw_set_transform(d[1], d[5], Vector2(-1 if d[3] else 1, 1))
			n.draw_texture_rect(d[0], Rect2(-s.x / 2, -s.y, s.x, s.y), false, d[4])
		else:
			n.draw_set_transform(Vector2.ZERO)
			n.draw_polygon(d[0], d[1])


func _clear_sections(n: Node2D) -> void:
	for part in n.get_children():
		n.remove_child(part)
		part.queue_free()


func _draw_scenery(n: Node2D) -> void:
	_clear_sections(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + index
	var last := Vector2(-900, 0)
	for s in _surface:
		var p: Vector2 = s[0]
		if index in [1, 4] or p.distance_to(last) < (210.0 if index in [0, 1, 2] else 330.0) or rng.randf() > 0.12 or _is_cave(p) or _covered(p):
			continue
		last = p
		var flip := rng.randf() < 0.5
		var tone := Color.WHITE.darkened(rng.randf() * 0.22)
		match index:
			0: _prop(n, "tree%d" % (rng.randi() % 3), p + Vector2(0, 26), rng.randf_range(0.55, 0.9), flip, tone)
			2: _prop(n, "pine%d" % (rng.randi() % 2), p + Vector2(0, 26), rng.randf_range(0.45, 0.8), flip, tone)
			3: _prop(n, "cactus0", p + Vector2(0, 14), rng.randf_range(0.35, 0.6), flip, tone)
			LAVA: _prop(n, "deadtree%d" % (rng.randi() % 2), p + Vector2(0, 22), rng.randf_range(0.4, 0.75), flip, tone)
			TEMPLE: _prop(n, "blossom%d" % (rng.randi() % 2), p + Vector2(0, 26), rng.randf_range(0.5, 0.8), flip, tone)
			NEON: _prop(n, "antenna" if rng.randf() < 0.55 else "tank", p + Vector2(0, 6), rng.randf_range(0.55, 0.8), flip, tone)


func _grad(n: Node2D, r: Rect2, top: Color, low: Color) -> void:
	n.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, low, low]))


func _draw_built(n: Node2D) -> void:
	_clear_sections(n)
	var line := Color(0.07, 0.07, 0.08)
	for item in rects:
		var r: Rect2 = item["rect"]
		match item["kind"]:
			"wood":
				for x in [r.position.x + 24, r.end.x - 34]:       # braces under the deck
					_grad(n, Rect2(x, r.end.y - 2, 10, 34), Color("5a3b22"), Color("38230f"))
				var x := r.position.x
				var i := 0
				while x < r.end.x - 1:
					var w := minf(38.0, r.end.x - x)
					var tone := 0.12 * float((i * 7) % 5) / 4.0
					_grad(n, Rect2(x, r.position.y, w, r.size.y), Color("a87443").darkened(tone), Color("5e3a1d").darkened(tone))
					n.draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(0.16, 0.09, 0.04), 2.0)
					n.draw_circle(Vector2(x + 7, r.position.y + 7), 1.8, Color(0.2, 0.18, 0.17))
					x += w
					i += 1
				n.draw_line(r.position + Vector2(0, 2), Vector2(r.end.x, r.position.y + 2), Color("d3a06a"), 2.0)
				n.draw_rect(r, line, false, 2.0)
			"metal":
				var x := r.position.x + 8
				while x < r.end.x - 30:                            # lattice under the walkway
					n.draw_line(Vector2(x, r.end.y), Vector2(x + 20, r.end.y + 20), Color("2c3036"), 4.0)
					n.draw_line(Vector2(x + 20, r.end.y + 20), Vector2(x + 40, r.end.y), Color("3a3f47"), 4.0)
					x += 40
				n.draw_line(Vector2(r.position.x + 10, r.end.y + 20), Vector2(r.end.x - 10, r.end.y + 20), Color("3a3f47"), 5.0)
				_grad(n, r, Color("8b929c"), Color("3b4048"))
				var hx := r.position.x
				while hx < r.end.x:                                 # hazard stripes along the edge
					var a := hx
					var b := minf(hx + 12, r.end.x)
					n.draw_line(Vector2(a, r.position.y + 15), Vector2(b, r.position.y + 15), Color("d9a62e"), 6.0)
					hx += 24
				n.draw_line(r.position + Vector2(0, 2), Vector2(r.end.x, r.position.y + 2), Color("c5ccd5"), 3.0)
				n.draw_rect(r, line, false, 2.0)
			"wall":
				_grad(n, r, Color("6d747e"), Color("353a41"))
				n.draw_line(r.position + Vector2(3, 0), Vector2(r.position.x + 3, r.end.y), Color("949ca6"), 3.0)
				var y := r.position.y + 14
				while y < r.end.y:
					n.draw_circle(Vector2(r.position.x + 11, y), 2.2, Color("2a2e34"))
					n.draw_circle(Vector2(r.end.x - 7, y), 2.2, Color("2a2e34"))
					y += 34
				n.draw_rect(r, line, false, 2.0)
			"stone", "temple":
				if item["kind"] == "temple":                      # pillars down to the ground, only to look at
					var count := maxi(2, roundi(r.size.x / 150.0) + 1)
					for i in count:
						var px := lerpf(r.position.x + 30, r.end.x - 30, float(i) / (count - 1))
						var py := r.end.y
						while py < r.end.y + 420.0 and not solid_at(Vector2(px, py + 4)):
							py += 4.0
						n.draw_texture_rect(_pic("pillar"), Rect2(px - 20, r.end.y - 2, 40, py - r.end.y + 12), false, Color(0.86, 0.84, 0.92))
					n.draw_polygon(PackedVector2Array([Vector2(r.position.x - 14, r.position.y), Vector2(r.get_center().x, r.position.y - 9), Vector2(r.end.x + 14, r.position.y)]),
							PackedColorArray([Color("b9abb9"), Color("fff4ee"), Color("8d7f9b")]))
				_grad(n, r, Color("efe4e2"), Color("8c7f97"))
				for i in range(1, int(r.size.x / 74.0) + 1):
					n.draw_line(Vector2(r.position.x + i * 74, r.position.y), Vector2(r.position.x + i * 74, r.end.y), Color(0.4, 0.34, 0.46, 0.6), 2.0)
				n.draw_line(r.position + Vector2(0, 2), Vector2(r.end.x, r.position.y + 2), Color("fffaf4"), 3.0)
				n.draw_rect(r, Color(0.2, 0.16, 0.25), false, 2.0)
			"floor":                                              # a dark deck with a line of light
				var glow := Color("ff3da8") if int(r.position.y / 60.0) % 2 == 0 else Color("2fd8ff")
				_grad(n, r, Color("565d80"), Color("23273c"))
				n.draw_line(r.position + Vector2(0, 2), Vector2(r.end.x, r.position.y + 2), Color("aab4d8"), 3.0)
				n.draw_line(Vector2(r.position.x, r.end.y - 5), Vector2(r.end.x, r.end.y - 5), Color(glow, 0.3), 12.0)
				n.draw_line(Vector2(r.position.x, r.end.y - 5), Vector2(r.end.x, r.end.y - 5), glow.lightened(0.35), 3.0)
				n.draw_rect(r, line, false, 2.0)
			"panel":
				_grad(n, r, Color("4d5475"), Color("262a40"))
				n.draw_line(r.position + Vector2(3, 0), Vector2(r.position.x + 3, r.end.y), Color("7f88ad"), 3.0)
				n.draw_rect(r, line, false, 2.0)
			"crate":
				n.draw_texture_rect(_pic("crate"), r, false, light_at(r.get_center()))
	if index == NEON:                                             # signs on the walls behind the rooms
		for s in [[640, 2320, 0], [330, 1880, 1], [450, 3110, 2], [1320, 1420, 0], [1700, 1370, 2], [1960, 2240, 3], [1560, 2670, 1], [1330, 3455, 0], [1900, 3370, 3],
				[2640, 2330, 3], [2990, 2740, 0], [2760, 3400, 1], [3590, 1730, 1], [3560, 2560, 0]]:
			for x in [float(s[0]), WORLD.size.x - s[0]]:
				_prop(n, "neon%d" % s[2], Vector2(x, s[1]), 0.62, false, Color(0.92, 0.92, 0.95))
	for p in sandbags:
		_prop(n, "sandbags", p + Vector2(0, 10), 0.42, false, light_at(p))


func _draw_front(n: Node2D) -> void:
	_clear_sections(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21 + index
	var rock := Color(MAPS[index]["rock"][0]).lightened(0.35)
	var last_bush := Vector2(-900, 0)
	var steps := _surface.duplicate()
	steps.sort_custom(func(u, v): return u[0].x < v[0].x if absf(u[0].x - v[0].x) > 0.01 else u[0].y < v[0].y)
	for s in steps:
		var a: Vector2 = s[0]
		if _steel() or solid_at(a + Vector2(0, -14)):
			continue
		var cave := _is_cave(a)
		var flip := rng.randf() < 0.5
		var lit := light_at(a)
		var slope: float = (s[1] - s[0]).angle()
		var blocked := barrels.any(func(q): return q.distance_squared_to(a) < 6400.0) or pickup_spots.any(func(q): return q.distance_squared_to(a) < 5000.0)
		if index in [0, TEMPLE] and rng.randf() < (0.62 if not cave else 0.12):
			var h := rng.randf_range(0.2, 0.42)
			_prop(n, "tuft", a + Vector2(0, 5), h, flip, lit.darkened(rng.randf() * 0.25), slope)
		if index == 3 and rng.randf() < 0.1:
			_prop(n, "drybush", a + Vector2(0, 6), rng.randf_range(0.2, 0.45), flip, lit, slope)
		if blocked or a.distance_to(last_bush) < 150.0 or rng.randf() > 0.14:
			continue
		last_bush = a
		if index == 0 and not cave:
			_prop(n, "bush%d" % (rng.randi() % 3), a + Vector2(0, 14), rng.randf_range(0.4, 0.72), flip)
		elif index == TEMPLE and not cave:
			_prop(n, "blossombush" if rng.randf() < 0.5 else "bush%d" % (rng.randi() % 3), a + Vector2(0, 14), rng.randf_range(0.35, 0.6), flip)
		elif index == 1 or (index in [2, LAVA] and cave):   # glowing crystals
			var col := Color("4cc9ad") if index == 1 else (Color("8fcdf0") if index == 2 else Color("ff7a2c"))
			for i in 5:
				var h := rng.randf_range(22, 46) * (1.0 - absf(i - 2) * 0.22)
				var c := a + Vector2(-16 + i * 8, 5)
				var tip := c + Vector2((i - 2) * h * 0.2, -h)
				_in_section(n, a, [PackedVector2Array([c + Vector2(-5, 0), tip + Vector2(-2, 3), tip, c]), PackedColorArray([col.darkened(0.7), col.lightened(0.2), col.lightened(0.7), col.darkened(0.4)])])
				_in_section(n, a, [PackedVector2Array([c, tip, tip + Vector2(2, 3), c + Vector2(5, 0)]), PackedColorArray([col.darkened(0.6), col, col.darkened(0.2), col.darkened(0.8)])])
		else:
			_prop(n, "rock%d" % (rng.randi() % 3), a + Vector2(0, 10), rng.randf_range(0.2, 0.5), flip, rock * lit, slope)


func _add_lamps() -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	var tint: Color = [Color(1, 0.72, 0.38), Color(0.35, 0.95, 0.8), Color(0.55, 0.82, 1), Color(1, 0.72, 0.38), Color(1, 0.8, 0.5),
			Color(1, 0.5, 0.2), Color(1, 0.84, 0.55), Color(0.86, 0.6, 1)][index]
	var spots := []                                   # lamps hang from a cave ceiling or a walkway
	if index == 4:
		for item in rects:
			if item["kind"] == "metal":
				spots.append(item["rect"].get_center() + Vector2(0, 32))
	if index == NEON:
		for item in rects:
			var under: Vector2 = item["rect"].get_center() + Vector2(0, 14)
			if item["kind"] == "floor" and _is_cave(under) and spots.all(func(q): return q.distance_to(under) > 430.0):
				spots.append(under)
	for seg in _surface:
		var p: Vector2 = seg[0]
		if not _is_cave(p) or solid_at(p + Vector2(0, -80)):
			continue
		var hook := p + Vector2(0, -80)
		while hook.y > p.y - 330.0 and not solid_at(hook + Vector2(0, -8)):
			hook.y -= 8
		if hook.y > p.y - 330.0 and spots.all(func(q): return q.distance_to(hook) > 430.0):
			spots.append(hook)
	_lamp_col = tint
	for hook in spots:
		lamps.append(hook + Vector2(0, 24))
		var glow := Sprite2D.new()
		glow.texture = load("res://assets2d/fx/circle_05.png")
		glow.material = add
		glow.modulate = Color(tint, 0.2)
		glow.scale = Vector2(0.7, 0.7)
		glow.position = hook + Vector2(0, 18)
		add_child(glow)
		var lamp := Polygon2D.new()
		lamp.polygon = PackedVector2Array([Vector2(-4, 0), Vector2(4, 0), Vector2(13, 13), Vector2(-13, 13)])
		lamp.color = Color(0.16, 0.17, 0.19)
		lamp.position = hook
		add_child(lamp)
		var bulb := Polygon2D.new()
		bulb.polygon = PackedVector2Array([Vector2(-9, 13), Vector2(9, 13), Vector2(5, 19), Vector2(-5, 19)])
		bulb.color = tint.lightened(0.6)
		bulb.position = hook
		add_child(bulb)
