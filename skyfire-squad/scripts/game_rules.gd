extends Node
## Match rules. The HOST owns these; clients receive a copy when they join.

const MODE_FFA := 0           # everyone vs everyone
const MODE_TDM := 1           # Team Deathmatch: Red vs Blue
const MODE_CTF := 2           # Capture the Flag: Red vs Blue, see flags.gd
const MODE_RACE := 3          # Gun Race: everyone vs everyone, every kill gives the next gun (Weapons.RACE)
const MODE_ZOMBIES := 4       # Zombie Survival: everybody together against waves of zombies, see zombies.gd
const MODE_KING := 5          # King of the Sky: everyone vs everyone, stand alone on the glowing island, see king.gd
const MODE_LAST := 6          # Last Soldier Standing: rounds with one life each, see standing.gd
const MODE_NAMES := ["Free-for-all", "Team Deathmatch", "Capture the Flag", "Gun Race", "Zombie Survival", "King of the Sky", "Last Soldier Standing"]

var mode := MODE_FFA
var map_index := 0             # which map in scripts/map2d.gd
var unlimited_nitro := true   # jetpack never runs out
var unlimited_ammo := true    # no ammo count, no reload, endless grenades (bots still get 3 per life)

# Match end: whichever comes first
var score_limit_ffa := 15     # kills for one player
var score_limit_tdm := 30     # kills for one team
var score_limit_ctf := 3      # flags for one team
var score_limit_king := 60     # seconds as king
var score_limit_last := 3      # rounds won
var match_time := 300.0       # seconds (5 minutes)
var end_screen_time := 8.0    # winner banner, then a new match starts

# Bots (run by the host). Rooms start with 0; the host adds them in the lobby.
# They leave when their place is needed for a real player.
const DIFFICULTY_NAMES := ["Easy", "Normal", "Hard"]
var bot_count := 5
var bot_difficulty := 1

# Used only when the unlimited options are turned OFF
var max_nitro := 100.0
var nitro_drain := 22.0       # per second while flying
var nitro_regen := 25.0       # per second while not flying


func is_team_mode() -> bool:
	return mode == MODE_TDM or mode == MODE_CTF or mode == MODE_ZOMBIES


func score_limit() -> int:
	if mode == MODE_CTF:
		return score_limit_ctf
	if mode == MODE_KING:
		return score_limit_king
	if mode == MODE_LAST:
		return score_limit_last
	if mode == MODE_RACE:
		return preload("res://scripts/weapons.gd").RACE.size()
	return score_limit_tdm if is_team_mode() else score_limit_ffa


func to_dict() -> Dictionary:
	return {"mode": mode, "map": map_index, "unlimited_nitro": unlimited_nitro, "unlimited_ammo": unlimited_ammo,
			"score_limit_ffa": score_limit_ffa, "score_limit_tdm": score_limit_tdm,
			"bots": bot_count, "difficulty": bot_difficulty}


func from_dict(d: Dictionary) -> void:
	mode = int(d.get("mode", MODE_FFA))
	map_index = int(d.get("map", 0))
	unlimited_nitro = bool(d.get("unlimited_nitro", true))
	unlimited_ammo = bool(d.get("unlimited_ammo", true))
	score_limit_ffa = int(d.get("score_limit_ffa", score_limit_ffa))
	score_limit_tdm = int(d.get("score_limit_tdm", score_limit_tdm))
	bot_count = int(d.get("bots", 0))
	bot_difficulty = clampi(int(d.get("difficulty", 1)), 0, 2)
