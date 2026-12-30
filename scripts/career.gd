extends Node
## Watches your soldier during a match and gives XP and mission points (progress.gd). It only looks at what every
## screen knows, so it works the same alone, for the host and for friends. Not used in the practice.

const REAL_MATCH := 45.0         # who played shorter than this gets nothing for the end of the match

var game
var result := {}                 # after the match: {before, after, won, t}
var _played := 0.0
var _seen := {}                  # what is counted -> last value


func _ready() -> void:
	Progress.today()
	Progress.mission_done.connect(_on_mission)


func _on_mission(text: String, reward: int) -> void:
	game.hud.announce("MISSION DONE!   +%d XP" % reward, text, 3.0)
	game.fx.play("streak", game.camera.get_screen_center_position(), 1.2, -2.0)


## Called by fx.gd for every enemy you kill.
func killed(p, streak: int) -> void:
	if p.is_zombie():
		Progress.pending += Progress.ZOMBIE
		Progress.count("zombie")
		return
	Progress.pending += Progress.KILL + (Progress.HEADSHOT if p.last_head else 0)
	Progress.count("kill")
	if p.last_head:
		Progress.count("head")
	if streak == 2:
		Progress.count("double")
	if GameRules.mode == GameRules.MODE_RACE:
		Progress.count("race")


## How much a number went up since the last look. A new match starts at zero again.
func _more(what: String, now: int) -> int:
	var before: int = _seen.get(what, now)
	_seen[what] = now
	return maxi(0, now - before)


func _earn(what: String, now: int, each: int) -> void:
	var n := _more(what, now)
	if n > 0:
		Progress.pending += n * each
		Progress.count(what, n)


func _process(delta: float) -> void:
	var id := multiplayer.get_unique_id()
	var me = game.players.get(id)
	if me == null:
		return
	if game.flags:
		_earn("flag", int(game.flags.caps.get(id, 0)), Progress.FLAG)
	if game.king:
		_earn("king", game.king.score(id), Progress.KING)
	if game.last:
		_earn("round", game.last.score(id), Progress.ROUND)
	if game.zombies:
		_earn("wave", game.zombies.wave if game.zombies.resting else maxi(0, game.zombies.wave - 1), Progress.WAVE)
	if game.winner_text == "":
		_played += delta
		result = {}
	elif result.is_empty():
		_finish(me)
	else:
		result["t"] += delta


func _finish(me) -> void:
	var win := false
	if _played >= REAL_MATCH:
		win = _won(me)
		Progress.pending += Progress.FINISH + (Progress.WIN if win else 0)
		Progress.count("finish")
		if win:
			Progress.count("win")
	_played = 0.0
	var both := Progress.bank()
	result = {"before": both[0], "after": both[1], "won": win, "t": 0.0}


func _won(me) -> bool:
	if game.zombies:
		return game.winner_text.begins_with("YOU SURVIVED")
	var others: Array = game.players.values().filter(func(p): return p != me)
	if others.is_empty():
		return false
	if GameRules.is_team_mode():
		return me.team >= 0 and game.team_scores[me.team] > game.team_scores[1 - me.team]
	var scored = game.king if game.king else game.last
	if scored:
		return scored.best() == me and scored.score(me.peer_id) > 0
	return me.kills > 0 and others.all(func(p): return [me.kills, -me.deaths] > [p.kills, -p.deaths])
