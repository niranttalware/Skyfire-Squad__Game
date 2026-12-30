extends RefCounted
## Weapons (2D, pixels). Gun art: assets2d/guns2/*.svg (original, drawn for this game).
##   size   = picture size on screen (px); grip / fore = where the two hands hold it
##   bore   = height of the barrel inside the picture (lined up with the aim)
##   kind   = "bullet", "rocket" or "flame"; zoom = scope levels; kick = visual recoil
##   interval/spread/pellets/speed/life/damage as usual; mag/reload only if ammo is limited

const PISTOL := 0
const SMG := 1
const AK := 2
const SHOTGUN := 3
const SNIPER := 4
const ROCKET := 5
const MAGNUM := 6
const M4 := 7
const MP5 := 8
const LMG := 9
const FLAMER := 10
const ACID := 11          # what zombie spitters throw; nobody can pick it up

const LIST := [
	{"name": "Pistol", "tex": "res://assets2d/guns2/pistol.svg", "size": Vector2(34, 24), "grip": Vector2(8, 15), "fore": Vector2(11, 17), "bore": 7.0, "kick": 5.0,
		"kind": "bullet", "interval": 0.24, "damage": 14, "pellets": 1, "spread": 0.03,
		"speed": 1500.0, "life": 0.8, "mag": 12, "reload": 1.2, "zoom": [1.0], "sound": "pistol", "pitch": 1.1},
	{"name": "Uzi", "tex": "res://assets2d/guns2/smg.svg", "size": Vector2(46, 30), "grip": Vector2(13, 18), "fore": Vector2(23, 21), "bore": 9.0, "kick": 4.0,
		"kind": "bullet", "interval": 0.08, "damage": 8, "pellets": 1, "spread": 0.09,
		"speed": 1500.0, "life": 0.6, "mag": 32, "reload": 1.4, "zoom": [1.0], "sound": "cg1", "pitch": 1.15},
	{"name": "AK-47", "tex": "res://assets2d/guns2/ak47.svg", "size": Vector2(84, 32), "grip": Vector2(26, 19), "fore": Vector2(52, 16), "bore": 10.0, "kick": 6.0,
		"kind": "bullet", "interval": 0.115, "damage": 13, "pellets": 1, "spread": 0.045,
		"speed": 1700.0, "life": 0.85, "mag": 30, "reload": 1.6, "zoom": [1.0, 0.8], "sound": "rifle", "pitch": 1.0},
	{"name": "Shotgun", "tex": "res://assets2d/guns2/shotgun.svg", "size": Vector2(86, 26), "grip": Vector2(26, 15), "fore": Vector2(56, 14), "bore": 9.0, "kick": 13.0,
		"kind": "bullet", "interval": 0.8, "damage": 12, "pellets": 7, "spread": 0.18,
		"speed": 1400.0, "life": 0.32, "mag": 6, "reload": 2.0, "zoom": [1.0], "sound": "shotgun", "pitch": 1.0},
	{"name": "Sniper", "tex": "res://assets2d/guns2/sniper.svg", "size": Vector2(108, 32), "grip": Vector2(30, 20), "fore": Vector2(54, 18), "bore": 13.5, "kick": 13.0,
		"kind": "bullet", "interval": 1.3, "damage": 85, "pellets": 1, "spread": 0.0,
		"speed": 3200.0, "life": 0.9, "mag": 5, "reload": 2.4, "zoom": [1.0, 0.75, 0.55], "sound": "rifle", "pitch": 0.7},
	{"name": "Rocket", "tex": "res://assets2d/guns2/rocket_launcher.svg", "size": Vector2(100, 36), "grip": Vector2(45, 24), "fore": Vector2(60, 24), "bore": 14.0, "kick": 13.0,
		"kind": "rocket", "interval": 1.2, "damage": 100, "pellets": 1, "spread": 0.0,
		"speed": 750.0, "life": 3.0, "mag": 3, "reload": 2.5, "zoom": [1.0, 0.8], "sound": "explodemini", "pitch": 1.4},
	{"name": "Magnum", "tex": "res://assets2d/guns2/magnum.svg", "size": Vector2(40, 26), "grip": Vector2(9, 17), "fore": Vector2(12, 19), "bore": 8.0, "kick": 9.0,
		"kind": "bullet", "interval": 0.42, "damage": 32, "pellets": 1, "spread": 0.015,
		"speed": 1900.0, "life": 0.8, "mag": 7, "reload": 1.5, "zoom": [1.0], "sound": "pistol", "pitch": 0.75},
	{"name": "M4", "tex": "res://assets2d/guns2/m4.svg", "size": Vector2(82, 32), "grip": Vector2(28, 20), "fore": Vector2(54, 15), "bore": 11.0, "kick": 4.0,
		"kind": "bullet", "interval": 0.1, "damage": 11, "pellets": 1, "spread": 0.02,
		"speed": 1900.0, "life": 0.9, "mag": 30, "reload": 1.5, "zoom": [1.0, 0.75], "sound": "rifle", "pitch": 1.25},
	{"name": "MP5", "tex": "res://assets2d/guns2/mp5.svg", "size": Vector2(62, 30), "grip": Vector2(20, 18), "fore": Vector2(45, 14), "bore": 10.0, "kick": 4.0,
		"kind": "bullet", "interval": 0.085, "damage": 9, "pellets": 1, "spread": 0.05,
		"speed": 1600.0, "life": 0.7, "mag": 30, "reload": 1.4, "zoom": [1.0], "sound": "cg1", "pitch": 0.95},
	{"name": "Machine Gun", "tex": "res://assets2d/guns2/lmg.svg", "size": Vector2(100, 36), "grip": Vector2(27, 22), "fore": Vector2(60, 17), "bore": 12.0, "kick": 6.0,
		"kind": "bullet", "interval": 0.075, "damage": 11, "pellets": 1, "spread": 0.08,
		"speed": 1700.0, "life": 0.85, "mag": 80, "reload": 3.0, "zoom": [1.0, 0.8], "sound": "rifle", "pitch": 0.9},
	{"name": "Flamethrower", "tex": "res://assets2d/guns2/flamer.svg", "size": Vector2(88, 36), "grip": Vector2(22, 21), "fore": Vector2(54, 15), "bore": 12.0, "kick": 2.0,
		"kind": "flame", "interval": 0.06, "damage": 7, "pellets": 1, "spread": 0.12,
		"speed": 620.0, "life": 0.5, "mag": 70, "reload": 2.4, "zoom": [1.0], "sound": "", "pitch": 1.0},
	{"name": "Acid", "tex": "res://assets2d/guns2/gas.svg", "size": Vector2(24, 24), "grip": Vector2(8, 12), "fore": Vector2(12, 12), "bore": 12.0, "kick": 0.0,
		"kind": "acid", "interval": 2.0, "damage": 18, "pellets": 1, "spread": 0.03,
		"speed": 560.0, "life": 1.2, "mag": 1, "reload": 1.0, "zoom": [1.0], "sound": "whoosh", "pitch": 0.7},
]

const START_CHOICES := [M4, AK, MP5, SMG, SHOTGUN, MAGNUM]   # what your soldier can hold on the home page, only to look at
const MATCH_GUNS := [AK, M4, MP5, SMG]          # everybody gets one of these by chance in a match; about equally strong. The second gun is always a pistol
const PICKUP_WEAPONS := [AK, SHOTGUN, M4, SNIPER, MP5, ROCKET, MAGNUM, LMG, FLAMER]

# Gun Race: every kill gives you the next gun; a kill with the last one wins the match
const RACE := [M4, AK, MP5, SMG, LMG, SHOTGUN, ROCKET, FLAMER, SNIPER, MAGNUM, PISTOL]

const SHOULDER := Vector2(0, -47)               # aim pivot relative to the hips
const CROUCH_DROP := 22.0                        # how far hips and shoulders sink when crouching
const GUN_SCALE := 0.8                          # guns are drawn a bit smaller than their size above
const ARM_LEN := 15.0                           # shoulder to the grip of the gun
const HEADSHOT_MULT := 1.5

const ROCKET_RADIUS := 140.0
const BARREL_RADIUS := 190.0
const BARREL_DAMAGE := 105
const BARREL_HP := 20.0
const BARREL_RESPAWN := 25.0
const MELEE_RANGE := 70.0
const MELEE_DAMAGE := 34
const MELEE_COOLDOWN := 0.5

const GRENADES_PER_LIFE := 3
const GRENADE_COOLDOWN := 0.8
const GRENADE_FUSE := 2.0
const GRENADE_SPEED := 700.0
const GRENADE_GRAVITY := 600.0
const GRENADE_RADIUS := 150.0
const GRENADE_DAMAGE := 110
const SELF_DAMAGE_FACTOR := 0.5

# gas grenade: a short throw, then it breaks (also in the air) and a green cloud stays there that hurts everyone inside
const FRAG := 0
const GAS := 1
const NADE_TEX := ["res://assets2d/guns2/grenade.svg", "res://assets2d/guns2/gas.svg"]
const GAS_PER_LIFE := 3            # endless with unlimited ammo, like grenades
const GAS_MAX_CLOUDS := 6          # per soldier; one more makes the oldest cloud fade
const GAS_SPEED := 480.0
const GAS_FUSE := 1.0              # seconds until it opens
const GAS_TIME := 15.0             # how long the cloud stays
const GAS_GROW := 1.3
const GAS_FADE := 2.0
const GAS_RADIUS := 155.0
const GAS_TICK := 0.5
const GAS_DAMAGE := 12             # every tick


## Size of the cloud; `fuse` goes on counting below zero after the grenade has opened.
static func gas_radius(fuse: float) -> float:
	return GAS_RADIUS * sqrt(clampf(-fuse / GAS_GROW, 0.0, 1.0)) if fuse < 0.0 else 0.0


static func muzzle_length(w: int) -> float:
	var d: Dictionary = LIST[w]
	return ARM_LEN + (d["size"].x - d["grip"].x) * GUN_SCALE
