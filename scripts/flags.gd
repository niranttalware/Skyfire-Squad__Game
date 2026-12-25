extends Node2D
## Capture the Flag. Exists only in that mode (game.flags).
## Take the enemy flag and touch your own flag with it to score. Your own flag must be at home.
## A soldier who dies drops the flag; its own team sends it home by touching it, or it goes home by itself.
## The HOST decides everything; clients get to_state() inside the snapshots.

const PlayerScript := preload("res://scripts/player.gd")
const Kit := preload("res://scripts/ui_kit.gd")

const REACH := 62.0                # how close a soldier must be to touch a flag
const LIES_FOR := 20.0             # seconds a dropped flag waits before it goes home
const FALL := 520.0
enum { HOME, CARRIED, DROPPED }
enum { NOTHING, TAKEN, DROP, RETURNED, SCORED }

var game
var homes := []                    # ground position of each team's flag stand
var flags := []                    # one per team: {pos, state, by, t}
var caps := {}                     # player id -> flags brought home
var last := [0, NOTHING, 0, ""]    # newest event: number, what, whose flag, who did it
var _seen := 0
var _t := 0.0


func _ready() -> void:
	z_index = 1
	homes = game.map.flag_spots
	reset()


func reset() -> void:
	flags.clear()
	caps.clear()
	for h in homes:
		flags.append({"pos": h, "state": HOME, "by": 0, "t": 0.0})


# ---------------------------------------------------------------- rules (host)

func tick(delta: float) -> void:
	for team in 2:
		var f: Dictionary = flags[team]
		if f["state"] == CARRIED:
			var p = game.players.get(f["by"])
			if p and p.alive:
				f["pos"] = p.global_position + Vector2(0, 30)
			else:
				f["state"] = DROPPED
				f["by"] = 0
				f["t"] = LIES_FOR
				_event(DROP, team, "")
		elif f["state"] == DROPPED:
			f["t"] -= delta
			var way := FALL * delta
			while way > 0.0 and not game.map.solid_at(f["pos"] + Vector2(0, 3)):
				f["pos"].y += minf(way, 3.0)
				way -= 3.0
			if f["t"] <= 0.0 or f["pos"].y > game.map.WORLD.size.y:
				_send_home(team)
				_event(RETURNED, team, "")
	for id in game.players:
		var p = game.players[id]
		if p.alive and p.team >= 0:
			_touch(p)
			if game.winner_text != "":
				return


func _touch(p) -> void:
	var at: Vector2 = p.global_position + p.BODY_MID
	var mine: Dictionary = flags[p.team]
	var theirs: Dictionary = flags[1 - p.team]
	if theirs["state"] != CARRIED and _near(at, theirs):
		theirs["state"] = CARRIED
		theirs["by"] = p.peer_id
		_event(TAKEN, 1 - p.team, p.display_name)
	if mine["state"] == DROPPED and _near(at, mine):
		_send_home(p.team)
		_event(RETURNED, p.team, p.display_name)
	elif mine["state"] == HOME and theirs["by"] == p.peer_id and _near(at, mine):
		_send_home(1 - p.team)
		caps[p.peer_id] = int(caps.get(p.peer_id, 0)) + 1
		game.team_scores[p.team] += 1
		_event(SCORED, 1 - p.team, p.display_name)
		game._check_score_limit()


func _near(at: Vector2, f: Dictionary) -> bool:
	return at.distance_to(f["pos"] + Vector2(0, -30)) < REACH


func _send_home(team: int) -> void:
	flags[team] = {"pos": homes[team], "state": HOME, "by": 0, "t": 0.0}


func _event(what: int, team: int, who: String) -> void:
	last = [last[0] + 1, what, team, who]
	var flag: String = PlayerScript.TEAM_NAMES[team] + " flag"
	var line: String = {TAKEN: "%s took the %s" % [who, flag], DROP: "%s dropped" % flag,
			RETURNED: "%s is home again" % flag, SCORED: "%s captured the %s" % [who, flag]}[what]
	game.kill_feed.append(line)
	while game.kill_feed.size() > 5:
		game.kill_feed.pop_front()


# ---------------------------------------------------------------- network

func to_state() -> Array:
	var out := [last, caps]
	for f in flags:
		out.append([f["pos"], f["state"], f["by"], f["t"]])
	return out


func from_state(s: Array) -> void:
	last = s[0]
	caps = s[1]
	for i in 2:
		var f: Array = s[i + 2]
		flags[i] = {"pos": f[0], "state": f[1], "by": f[2], "t": f[3]}


# ---------------------------------------------------------------- bots

func carries(id: int) -> bool:
	return flags[0]["by"] == id or flags[1]["by"] == id


## Where this bot should go now (body position), or INF to fight as usual.
func bot_goal(me) -> Vector2:
	if me.team < 0:
		return Vector2.INF
	var up := Vector2(0, -34)
	var mine: Dictionary = flags[me.team]
	var theirs: Dictionary = flags[1 - me.team]
	var pos: Vector2 = me.global_position
	if theirs["by"] == me.peer_id:
		var home: Vector2 = homes[me.team] + up
		# our own flag is gone: wait near the stand
		return home if mine["state"] == HOME or pos.distance_to(home) > 260.0 else Vector2.INF
	if mine["state"] == DROPPED and _closest(me, mine["pos"]):
		return mine["pos"] + up
	var defends := _place(me) % 2 == 1
	if mine["state"] == CARRIED and (defends or theirs["state"] == CARRIED):
		return mine["pos"] + up if pos.distance_to(mine["pos"]) > 230.0 else Vector2.INF
	if defends:
		return homes[me.team] + up if pos.distance_to(homes[me.team]) > 620.0 else Vector2.INF
	if theirs["state"] == CARRIED:         # walk with our carrier
		return theirs["pos"] + up if pos.distance_to(theirs["pos"]) > 330.0 else Vector2.INF
	return theirs["pos"] + up


## 0, 1, 2... among the bots of its team: every second one defends.
func _place(me) -> int:
	var n := 0
	for id in game.bots:
		var p = game.players.get(id)
		if p and p.team == me.team and id > me.peer_id:
			n += 1
	return n


func _closest(me, to: Vector2) -> bool:
	for id in game.bots:
		var p = game.players.get(id)
		if p and p != me and p.alive and p.team == me.team and p.global_position.distance_to(to) < me.global_position.distance_to(to):
			return false
	return true


# ---------------------------------------------------------------- what you see and hear

func _process(delta: float) -> void:
	_t += delta
	if last[0] != _seen:
		_seen = last[0]
		_tell()
	queue_redraw()


func _tell() -> void:
	var me = game.players.get(multiplayer.get_unique_id())
	if me == null or me.team < 0 or game.winner_text != "":
		return
	var ours: bool = last[2] == me.team            # it is about our own flag
	var who: String = last[3]
	var big := ""
	match last[1]:
		TAKEN: big = "THEY TOOK YOUR FLAG!" if ours else ("YOU HAVE THE FLAG!" if carries(me.peer_id) else "WE HAVE THEIR FLAG!")
		DROP: big = "YOUR FLAG IS DROPPED!" if ours else "THEIR FLAG IS DROPPED!"
		RETURNED: big = "YOUR FLAG IS SAFE" if ours else "THEIR FLAG WENT HOME"
		SCORED: big = "THEY SCORED!" if ours else "YOUR TEAM SCORED!"
	var small := who
	if last[1] == TAKEN and not ours and carries(me.peer_id):
		small = "Bring it to your own flag"
	elif last[1] == DROP:
		small = "Touch it to send it home" if ours else "Pick it up again"
	game.hud.announce(big, small)
	var good: bool = ours == (last[1] == RETURNED) and last[1] != DROP or last[1] == DROP and ours
	game.fx.play("streak" if last[1] == SCORED else ("pickup" if good else "swap"), game.camera.get_screen_center_position(), 1.0 if good else 0.6, 0.0)


## Where the cloth of a flag starts: on the back of the carrier, or on the ground.
func _foot(f: Dictionary) -> Vector2:
	var p = game.players.get(f["by"]) if f["state"] == CARRIED else null
	return p.shown_pos() + Vector2(0, 26) if p else f["pos"]


func _draw() -> void:
	for team in 2:
		var col: Color = PlayerScript.TEAM_COLORS[team]
		var h: Vector2 = homes[team]
		if game.on_screen(h, 400.0):
			_draw_stand(h, col, flags[team]["state"] == HOME)
		var f: Dictionary = flags[team]
		var at := _foot(f)
		if not game.on_screen(at, 300.0):
			continue
		var lean := 0.0
		var way := 1.0 if team == 0 else -1.0
		if f["state"] == CARRIED:
			var p = game.players.get(f["by"])
			if p:
				way = -1.0 if cos(p.aim) >= 0.0 else 1.0      # streams behind the carrier
				lean = p.tilt + way * 0.25
				at += Vector2(way * 12.0, -8.0)
		elif f["state"] == DROPPED:
			lean = 0.3
			draw_arc(at + Vector2(0, -4), 26.0, -PI / 2, -PI / 2 + TAU * clampf(f["t"] / LIES_FOR, 0.0, 1.0), 28, Color(col, 0.9), 4.0, true)
		_draw_flag(at, col, way, lean)


func _draw_stand(at: Vector2, col: Color, full: bool) -> void:
	var glow := 0.16 + 0.05 * sin(_t * 2.5)
	if full:                               # a beam of light, easy to find from far away
		draw_polygon(PackedVector2Array([at + Vector2(-30, 0), at + Vector2(30, 0), at + Vector2(46, -330), at + Vector2(-46, -330)]),
				PackedColorArray([Color(col, glow * 2.2), Color(col, glow * 2.2), Color(col, 0), Color(col, 0)]))
	draw_colored_polygon(PackedVector2Array([at + Vector2(-46, 8), at + Vector2(-34, -7), at + Vector2(34, -7), at + Vector2(46, 8)]), Kit.NAVY)
	draw_polyline(PackedVector2Array([at + Vector2(-46, 8), at + Vector2(-34, -7), at + Vector2(34, -7), at + Vector2(46, 8)]), col.lightened(0.25), 3.0, true)
	for i in 3:
		draw_circle(at + Vector2(-18 + i * 18, 1), 3.0, Color(col.lightened(0.5), 0.5 + 0.5 * sin(_t * 4.0 + i)))


func _draw_flag(at: Vector2, col: Color, way: float, lean: float) -> void:
	draw_set_transform(at, lean)
	draw_line(Vector2.ZERO, Vector2(0, -104), Kit.NAVY, 8.0)
	draw_line(Vector2.ZERO, Vector2(0, -104), Color("dfe8f5"), 4.0)
	draw_circle(Vector2(0, -106), 5.0, Kit.AMBER)
	var top := PackedVector2Array()
	var low := PackedVector2Array()
	for i in 9:
		var k := i / 8.0
		var wave := sin(_t * 7.0 - k * 5.0) * 5.0 * k
		top.append(Vector2(way * k * 62.0, -101.0 + wave + k * 4.0))
		low.append(Vector2(way * k * 62.0, -60.0 + wave - k * 4.0))
	for i in 8:                            # light and dark folds
		draw_colored_polygon(PackedVector2Array([top[i], top[i + 1], low[i + 1], low[i]]), col.lightened(0.12 * sin(_t * 7.0 - i * 0.62) + 0.08))
	low.reverse()
	var edge := top + low
	edge.append(top[0])
	draw_polyline(edge, Kit.NAVY, 3.0, true)
	var c := (top[4] + low[4]) / 2.0       # a small flame in the middle
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -13), c + Vector2(8, 0), c + Vector2(5, 10), c + Vector2(-5, 10), c + Vector2(-8, 0)]), Color(1, 1, 1, 0.92))
	draw_set_transform(Vector2.ZERO)


## Called by the match screen: signs at the edge that show the way, and what to do now.
func draw_signs(c: Control, vs: Vector2, me, font: Font) -> void:
	if me == null or me.team < 0:
		return
	var mine: Dictionary = flags[me.team]
	var theirs: Dictionary = flags[1 - me.team]
	var i_carry: bool = theirs["by"] == me.peer_id
	if i_carry:
		_sign(c, vs, homes[me.team], me, me.team, "HOME", font)
	else:
		_sign(c, vs, _foot(theirs), me, 1 - me.team, "TAKE" if theirs["state"] != CARRIED else "HELP", font)
	if mine["state"] != HOME:
		_sign(c, vs, _foot(mine), me, me.team, "SAVE", font)
	var text := ""
	if i_carry:
		text = "BRING THE FLAG HOME" if mine["state"] == HOME else "GET YOUR OWN FLAG BACK FIRST"
	elif mine["state"] == CARRIED:
		text = "STOP THE FLAG THIEF"
	elif mine["state"] == DROPPED:
		text = "TOUCH YOUR FLAG TO SEND IT HOME"
	if text != "" and me.alive:
		c.draw_string_outline(font, Vector2(0, 78), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, 6, Color(Kit.NAVY, 0.85))
		c.draw_string(font, Vector2(0, 78), text, HORIZONTAL_ALIGNMENT_CENTER, vs.x, 20, Kit.AMBER)


func _sign(c: Control, vs: Vector2, to: Vector2, me, team: int, word: String, font: Font) -> void:
	var at: Vector2 = c.get_viewport().get_canvas_transform() * (to + Vector2(0, -125))
	var col: Color = PlayerScript.TEAM_COLORS[team]
	var room := Rect2(Vector2(70, 225), vs - Vector2(140, 485))
	if Rect2(Vector2.ZERO, vs).has_point(at):
		var y := at.y - 10.0 + sin(_t * 5.0) * 4.0
		c.draw_colored_polygon(PackedVector2Array([Vector2(at.x - 11, y - 14), Vector2(at.x + 11, y - 14), Vector2(at.x, y)]), col.lightened(0.2))
		return
	var dir := (at - vs / 2).normalized()
	at = at.clamp(room.position, room.end)
	var hex := Kit.hexagon(at, 25.0)
	c.draw_colored_polygon(hex, Color(Kit.NAVY, 0.8))
	Kit.outline(c, hex, col, 3.0)
	c.draw_line(at + Vector2(-7, 13), at + Vector2(-7, -13), Color.WHITE, 3.0)
	c.draw_colored_polygon(PackedVector2Array([at + Vector2(-6, -13), at + Vector2(12, -7), at + Vector2(-6, 0)]), col.lightened(0.15))
	c.draw_colored_polygon(PackedVector2Array([at + dir * 42, at + dir * 30 + dir.orthogonal() * 9, at + dir * 30 - dir.orthogonal() * 9]), col)
	var info := "%s %dm" % [word, int(to.distance_to(me.global_position) / 40.0)]
	c.draw_string_outline(font, at + Vector2(-60, 43), info, HORIZONTAL_ALIGNMENT_CENTER, 120, 14, 5, Color(Kit.NAVY, 0.85))
	c.draw_string(font, at + Vector2(-60, 43), info, HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color.WHITE)


## Both flags on the small map.
func draw_on_map(c: Control, k: Vector2) -> void:
	for team in 2:
		var at: Vector2 = (_foot(flags[team]) * k).clamp(Vector2(4, 14), c.size - Vector2(12, 4))
		var col: Color = PlayerScript.TEAM_COLORS[team].lightened(0.15)
		c.draw_line(at, at + Vector2(0, -13), Color.WHITE, 2.0)
		c.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -13), at + Vector2(10, -9), at + Vector2(0, -5)]), col)
