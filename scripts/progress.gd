extends Node
## Levels, daily missions and what they open. Saved on this phone, works in every mode, alone and with friends.
## Levels only open looks (soldiers and jetpack flames): nobody gets stronger by playing longer.
## career.gd watches a match and reports here.

const FILE := "user://progress.cfg"
const SoldierRig := preload("res://scripts/soldier_rig.gd")
const MAX_LEVEL := 50
const RANKS := [[1, "RECRUIT"], [3, "PRIVATE"], [6, "CORPORAL"], [10, "SERGEANT"], [15, "LIEUTENANT"], [20, "MAJOR"], [30, "COLONEL"], [40, "GENERAL"], [50, "SKY LORD"]]

# XP
const KILL := 10
const HEADSHOT := 5              # on top of the kill
const ZOMBIE := 2
const WAVE := 20
const FLAG := 50
const ROUND := 30
const KING := 1                  # every second alone on the island
const FINISH := 50
const WIN := 100
const ALL_MISSIONS := 200

# level -> what it opens: ["skin" or "flame", number]
const UNLOCKS := {2: ["flame", 1], 3: ["skin", 8], 4: ["flame", 2], 6: ["flame", 3], 8: ["skin", 9], 9: ["flame", 4], 12: ["flame", 5],
		14: ["skin", 10], 16: ["flame", 6], 20: ["skin", 11], 25: ["flame", 7]}

# Every day one mission of each group: [what is counted, how many, XP, text]
const POOL := [
	[["kill", 15, 100, "Get 15 kills"], ["head", 5, 100, "Get 5 kills with a headshot"], ["double", 3, 100, "Get 3 double kills"], ["finish", 2, 100, "Play 2 matches to the end"]],
	[["flag", 2, 150, "Bring home 2 flags in Capture the Flag"], ["king", 60, 150, "Hold the island for 60 seconds in King of the Sky"], ["round", 2, 150, "Win 2 rounds in Last Soldier Standing"],
		["zombie", 40, 150, "Stop 40 zombies in Zombie Survival"], ["race", 12, 150, "Get 12 kills in Gun Race"]],
	[["win", 2, 200, "Win 2 matches"], ["kill", 50, 200, "Get 50 kills"], ["finish", 4, 200, "Play 4 matches to the end"], ["wave", 6, 200, "Clear 6 waves in Zombie Survival"]]]

signal mission_done(text: String, reward: int)

var xp := 0
var pending := 0                 # earned in this match, added when it ends
var day := ""
var missions := []               # today's three, entries of POOL
var counts := [0, 0, 0]
var bonus_paid := false
var seen_level := 1              # the home page congratulates when level() is higher


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	if cfg.load(FILE) == OK:
		xp = maxi(0, int(cfg.get_value("me", "xp", 0))) + maxi(0, int(cfg.get_value("me", "pending", 0)))
		seen_level = clampi(int(cfg.get_value("me", "seen_level", 1)), 1, MAX_LEVEL)
		day = str(cfg.get_value("today", "day", ""))
		var c = cfg.get_value("today", "counts", [])
		if c is Array and c.size() == 3:
			counts = c.map(func(v): return maxi(0, int(v)))
		bonus_paid = bool(cfg.get_value("today", "bonus", false))
	today()


## The game was closed or put away in the middle of a match: nothing gets lost.
func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_WM_GO_BACK_REQUEST]:
		save()


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("me", "xp", xp)
	cfg.set_value("me", "pending", pending)
	cfg.set_value("me", "seen_level", seen_level)
	cfg.set_value("today", "day", day)
	cfg.set_value("today", "counts", counts)
	cfg.set_value("today", "bonus", bonus_paid)
	cfg.save(FILE)


# ---------------------------------------------------------------- levels

## XP from this level to the next one.
func need(lv: int) -> int:
	return mini(200 + 100 * (lv - 1), 2000)


## [level, XP you have in it, XP the level needs]
func place(total: int) -> Array:
	var lv := 1
	while lv < MAX_LEVEL and total >= need(lv):
		total -= need(lv)
		lv += 1
	return [lv, need(lv) if lv == MAX_LEVEL else total, need(lv)]


func level() -> int:
	return place(xp)[0]


func rank(lv: int) -> String:
	var out := ""
	for r in RANKS:
		if lv >= r[0]:
			out = r[1]
	return out


## The level that opens a soldier or a flame, 1 = open from the start.
func opens_at(kind: String, number: int) -> int:
	for lv in UNLOCKS:
		if UNLOCKS[lv][0] == kind and UNLOCKS[lv][1] == number:
			return lv
	return 1


func is_open(kind: String, number: int) -> bool:
	return level() >= opens_at(kind, number)


func unlock_name(what: Array) -> String:
	return "%s SOLDIER" % SoldierRig.LOOK_NAMES[what[1]] if what[0] == "skin" else "%s FLAME" % SoldierRig.FLAME_NAMES[what[1]]


## Names of everything that opens after level a, up to level b.
func opened_between(a: int, b: int) -> Array:
	return UNLOCKS.keys().filter(func(lv): return lv > a and lv <= b).map(func(lv): return unlock_name(UNLOCKS[lv]))


# ---------------------------------------------------------------- daily missions

## Everybody gets the same missions on the same day, so friends can play them together.
func today() -> void:
	var now := Time.get_date_string_from_system()
	if now != day:
		day = now
		counts = [0, 0, 0]
		bonus_paid = false
		missions = []
	if missions.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("skyfire " + day)
		for group in POOL:
			var free: Array = group.filter(func(m): return not missions.any(func(o): return o[0] == m[0]))
			missions.append(free[rng.randi() % free.size()])


func missions_done() -> int:
	return range(3).filter(func(i): return counts[i] >= missions[i][1]).size()


## Minutes until the next missions.
func minutes_left() -> int:
	var t := Time.get_time_dict_from_system()
	return 24 * 60 - int(t["hour"]) * 60 - int(t["minute"])


## Something happened in a match that a mission may ask for.
func count(what: String, n := 1) -> void:
	for i in 3:
		var m: Array = missions[i]
		if m[0] != what or counts[i] >= m[1]:
			continue
		counts[i] = mini(counts[i] + n, m[1])
		if counts[i] >= m[1]:
			pending += m[2]
			if missions_done() == 3 and not bonus_paid:
				bonus_paid = true
				pending += ALL_MISSIONS
			save()
			mission_done.emit(m[3], m[2])


# ---------------------------------------------------------------- the end of a match

## Adds everything earned in this match. Returns the XP before and after.
func bank() -> Array:
	var before := xp
	xp += pending
	pending = 0
	if xp != before:
		save()
	return [before, xp]
