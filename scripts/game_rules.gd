extends Node
## Match rules. The HOST owns these; clients receive a copy when they join.

const MODE_FFA := 0           # everyone vs everyone
const MODE_TDM := 1           # Team Deathmatch
const MODE_CTF := 2           # Capture the Flag, see flags.gd
const MODE_RACE := 3          # Gun Race: everyone vs everyone, every kill gives the next gun (Weapons.RACE)
const MODE_ZOMBIES := 4       # Zombie Survival: everybody together against waves of zombies, see zombies.gd
const MODE_KING := 5          # King of the Sky: everyone vs everyone, stand alone on the glowing island, see king.gd
const MODE_LAST := 6          # Last Soldier Standing: rounds with one life each, see standing.gd
const MODE_NAMES := ["Free-for-all", "Team Deathmatch", "Capture the Flag", "Gun Race", "Zombie Survival", "King of the Sky", "Last Soldier Standing"]

var mode := MODE_FFA
var map_index := 0             # which map in scripts/map2d.gd
var unlimited_nitro := true   # jetpack never runs out
var unlimited_ammo := true    # no ammo count, no reload, endless grenades (bots still get 3 per life)

# The match ends when the time is over and the best score wins. Only Gun Race ends earlier, with the last gun.
var match_time := 300.0       # seconds
var zombie_time := 0.0        # the same for Zombie Survival, 0 = no limit
var end_screen_time := 8.0    # winner banner, then a new match starts

# A box with a strong gun, a shield or double damage falls from the sky once a minute, see airdrop.gd
const AIRDROP_MODES := [MODE_FFA, MODE_TDM]
var airdrop := true

# Bots (run by the host). Rooms start with 0; the host adds them in the lobby.
# They leave when their place is needed for a real player.
const DIFFICULTY_NAMES := ["Easy", "Normal", "Hard"]
const DIFFICULTY_INFO := ["They aim badly and hit softly", "A fair fight", "They aim fast and hit with full power"]
var bot_count := 5
var bot_difficulty := 1

var practice := false         # the first lesson, see practice.gd; it has its own rules and gives yours back
var _kept := {}

# Used only when the unlimited options are turned OFF
var max_nitro := 100.0
var nitro_drain := 22.0       # per second while flying
var nitro_regen := 25.0       # per second while not flying


## One line for the list of modes.
const MODE_SHORT := ["Everyone for themselves", "Your team against the enemy", "Steal the enemy flag", "Every kill gives a new gun",
		"Fight zombies together", "Hold the glowing island", "One life in every round"]


## What you can choose as match time, in minutes (0 = no limit).
func time_choices() -> Array:
	return [5, 10, 15, 0] if mode == MODE_ZOMBIES else [3, 5, 10, 15]


## Seconds, 0 = no limit.
func chosen_time() -> float:
	return zombie_time if mode == MODE_ZOMBIES else match_time


func choose_minutes(m: int) -> void:
	if mode == MODE_ZOMBIES:
		zombie_time = m * 60.0
	else:
		match_time = m * 60.0


func time_text(minutes: int) -> String:
	return "NO LIMIT" if minutes == 0 else "%d MIN" % minutes


func has_airdrop() -> bool:
	return airdrop and mode in AIRDROP_MODES and not practice


func race_guns() -> int:
	return preload("res://scripts/weapons.gd").RACE.size()


## How a mode is played, in a few simple steps.
func mode_help(m: int) -> Array:
	match m:
		MODE_TDM:
			return ["Your team is blue. The enemies are red.", "Kill the red soldiers. You cannot hurt your own team.",
					"The team with the most kills wins when the time is over."]
		MODE_CTF:
			return ["Fly to the enemy base and touch the red flag to take it.", "Bring it to your blue flag to score. The blue flag must be at home.",
					"The team with the most flags wins when the time is over."]
		MODE_RACE:
			return ["Everyone starts with the same gun.", "Every kill gives you the next gun.", "The first to get a kill with all %d guns wins, also before the time is over." % race_guns()]
		MODE_ZOMBIES:
			if zombie_time > 0.0:
				return ["Everyone fights together against zombies.", "If you die, you come back after 10 seconds.",
						"Stay alive for %d minutes to win. If nobody is left standing, you lose." % int(zombie_time / 60.0)]
			return ["Everyone fights together against zombies.", "Every wave has more and stronger zombies.",
					"If you die, you come back after 10 seconds. The game is over when nobody is left standing."]
		MODE_KING:
			return ["One island glows. Follow the crown to find it.", "Stand there alone to get 1 point every second. Push the others off!",
					"The most points win when the time is over."]
		MODE_LAST:
			return ["You have one life in each round. The last one alive wins the round.", "A purple storm closes in. Stay inside the circle.",
					"New rounds start until the time is over. The most rounds won wins the match."]
	return ["Everyone is your enemy.", "Get kills. If you die, you come back after 3 seconds.", "The most kills win when the time is over."]


const ALONE_MODES := [MODE_FFA, MODE_RACE, MODE_KING, MODE_LAST]
const TEAM_MODES := [MODE_TDM, MODE_CTF, MODE_ZOMBIES]


func is_team_mode() -> bool:
	return mode in TEAM_MODES


func start_practice() -> void:
	if not practice:
		_kept = to_dict()
	practice = true
	from_dict({"time": 0.0, "bots": 0})      # map 0, everybody alone, nothing runs out, no end


func end_practice() -> void:
	if practice:
		practice = false
		from_dict(_kept)


func to_dict() -> Dictionary:
	return {"mode": mode, "map": map_index, "unlimited_nitro": unlimited_nitro, "unlimited_ammo": unlimited_ammo,
			"time": match_time, "zombie_time": zombie_time, "airdrop": airdrop,
			"bots": bot_count, "difficulty": bot_difficulty}


func from_dict(d: Dictionary) -> void:
	mode = int(d.get("mode", MODE_FFA))
	map_index = int(d.get("map", 0))
	unlimited_nitro = bool(d.get("unlimited_nitro", true))
	unlimited_ammo = bool(d.get("unlimited_ammo", true))
	match_time = float(d.get("time", match_time))
	zombie_time = float(d.get("zombie_time", zombie_time))
	airdrop = bool(d.get("airdrop", false))      # hosts before 7.4 have none
	bot_count = int(d.get("bots", 0))
	bot_difficulty = clampi(int(d.get("difficulty", 1)), 0, 2)
