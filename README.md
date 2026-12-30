# Skyfire Squad – Godot 4 starter

2D jetpack shooter for up to **8 players on one Wi-Fi / phone hotspot**, no internet.
Unlimited **nitro** and **ammo** are toggles in the room settings (on by default).

## What it is now
2D side-view jetpack shooter among floating sky islands (Godot 4.8, GDScript) for up to 8 players
over one Wi-Fi/hotspot, plus offline bots.

- **8 large maps** (7680 x 3840, about 3x the area of version 2), picked from cards before the match: Jungle Outpost, Deep Caverns, Frozen Ridge,
  Dust Canyon, Steel Foundry, Lava Peak, Sky Temple, Neon Rooftops (or Random).
- **11 weapons**: Pistol, Uzi, MP5, AK-47, M4, Machine Gun, Shotgun, Magnum, Sniper, Rocket, Flamethrower.
  Carry 2, swap, pick up others on the map. Plus grenades and melee.
- Soldiers have momentum: they speed up, slide and get thrown by explosions.
- Exploding barrels, health packs (walk over them), minimap, hit markers, damage numbers, kill streaks, score table (TAB).
- Pick your name, soldier and the gun it holds on the home page (saved in `user://profile.cfg`). In a match everybody gets a random gun
  (`MATCH_GUNS` in `weapons.gd`: AK-47, M4, MP5, Uzi) each time they appear.
- Dual-stick controls with light aim help on phones, jetpack, scope zoom, health regeneration, headshots, Free-for-all + Team Deathmatch + Capture the Flag + Gun Race + Zombie Survival + King of the Sky + Last Soldier Standing, pause menu.

- **Settings** (cogwheel on the home page, also in the pause menu): music and sound volume; on phones also vibration, stick sensitivity,
  stick and button size, and a screen to move the controls. Saved in `user://settings.cfg`.
- **Levels and daily missions**: XP for kills, flags, rounds, waves, finished and won matches, in every mode, alone and with friends.
  Three missions every day, the same for everybody. Levels open four soldiers and seven jetpack flame colours: only looks, nobody gets
  stronger. In team matches all flames are orange, so blue and red only mean the teams. Saved in `user://progress.cfg`.
- **Practice** on the home page: five small tasks in about a minute. It is offered once, at the very first start.

## Where things are
- `scripts/settings.gd` - saved settings, music, vibration (`buzz()`); `scripts/settings_page.gd` - the page and the screen to move the buttons.
  Music plays on the audio bus `Music`, everything else on `Sound`.
- `scripts/progress.gd` - all numbers of levels, unlocks (`UNLOCKS`) and missions (`POOL`); `scripts/career.gd` watches a match and counts.
- `scripts/practice.gd` - the practice: its tasks, texts and targets.
- `tools/make_music.js` - makes the two music loops (`node tools/make_music.js`).
- `scripts/map2d.gd` - maps. Add an entry to `MAPS` and a `_layout_xxx()` function for a new one, plus a card
  picture `assets2d/maps/mapN.png`. `shaders/terrain.gdshader` draws the ground, `shaders/sky.gdshader` the background.
- `scripts/flags.gd` - Capture the Flag: all rules, bot goals and drawing.
- `scripts/airdrop.gd` - the airdrop: times, what is in the box, drawing.
- `scripts/weapons.gd` - every weapon's damage, speed, range and art.
- `scripts/soldier_rig.gd` + `assets2d/soldier2/*.svg` - the soldiers (tinted with each player's colour).
- `scripts/bot.gd` - bots; difficulty tables are at the top. They find routes with `map.find_path()`.
- `scripts/ui_kit.gd` - the look: colours, cut-corner boxes, title font. Used by all menus and the match screen.
- `scripts/menu.gd`, `scripts/hud.gd` - menus and in-match screen. The explanation of every mode is in `game_rules.gd: mode_help()`.

## Art & sound credits (all free)
- Soldiers, guns, maps, trees and props: original, made for this game
- Hit, kill, pickup, footstep, jetpack and wind sounds: original, made for this game
- Music: original, made for this game by `tools/make_music.js`
- Font: Barlow by The Barlow Project Authors (SIL Open Font License). Icons and effects: Kenney "Particle Pack" + "Smoke Particle Assets" (CC0)
- Gun and explosion sounds: Michel Baradari, apollo-music.de (CC-BY 3.0) - credit required if published

## Controls
- **PC:** A/D run, W or SPACE jetpack, mouse aim, left click fire, Q swap, G / right click grenade,
  F melee, E pick up, Z zoom, S crouch, R reload.
- The game turns when the phone is turned to its other long side, also with the orientation lock on (`_turn_with_phone()` in `main.gd`).
- **Phone** (every control stays in its place): left stick = run, push up at any
  angle to fly that way, down to crouch; right stick = aim, push past half-way to fire, straight down also
  crouches. ZOOM is in the top left corner, RELOAD in the top right corner, GRENADE beside the left stick, the
  KNIFE beside the right stick. Tap the gun boxes at the top to change gun. PICK UP appears when standing
  on a weapon. RELOAD is hidden when unlimited ammo is on. Normal positions: `touch_controls.gd: _buttons()`; players can move them in the settings.
- **Gas grenade:** tap the grenade box beside the guns (PC: T) to change between grenade and gas, then throw as usual.
  It breaks after one second, also in the air, and the cloud stays where it broke.
  A short throw, then a green cloud for 15 seconds that hurts enemies and yourself (half), not team mates. 3 per life, or
  endless with unlimited ammo; with more than 6 clouds from one soldier the oldest fades (keeps phones fast). All numbers: `GAS_...` in `scripts/weapons.gd`.
- **Speed and flying:** `SPEED`, `FLY_SPEED`, `JET_ACCEL`, `GRAVITY` and `FLY_TILT` at the top of `scripts/player.gd`;
  `CEILING` in `scripts/map2d.gd` is how high you can fly. Change `MAGIC` in `network.gd` when you change these:
  all phones must move soldiers in the same way.

## Stable version
`stable-version/` holds 6.6 (APK, EXE and source) as it was before the settings, music and practice were added. Leave it as it is.

## Windows version
Export the `Windows` preset (*Project > Export*): it makes one file, `SkyfireSquad.exe`, that needs no Godot.
Keep `version/name` (Android) and `file_version` / `product_version` (Windows) the same.

## Run on PC (fastest way to test)
1. Install **Godot 4.3+** (standard version) from godotengine.org.
2. Project Manager → **Import** → pick this folder's `project.godot`.
3. *Debug → Customize Run Instances* → enable multiple instances, set 2–3 → press **F5**.
4. In one window choose **Multiplayer > Create Room**; the others see the room under **Multiplayer** (or join IP `127.0.0.1`).
5. Controls on PC: **A/D** move, **W/Space** jetpack, **mouse** aim, **left click** shoot, **Q** switch weapon, **G / right click** grenade.

## Run on Android phones
1. Godot → *Editor → Manage Export Templates* → download templates.
2. Install Android Studio / SDK + JDK 17, set paths in *Editor Settings → Export → Android*.
3. *Project → Export → Add → Android*. Under **Permissions** tick:
   `INTERNET`, `ACCESS_NETWORK_STATE`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_MULTICAST_STATE`, `VIBRATE`.
4. Export the APK and install it on every phone.
5. Phone A: turn on **hotspot**, open game, **Create Room**. Other phones join that hotspot,
   open the game, choose **Multiplayer** and tap the room. Everyone waits in the lobby until the host
   presses **START GAME**. If the room doesn't appear, turn off mobile data on the joining phone, or type
   the **Host IP** shown in the lobby into *Join with host IP*.
6. Every phone needs a compatible game version (6.0 does not see the rooms of older versions).

## Bots & single player
- **SOLO BATTLE** (everyone alone) and **TEAM BATTLE** (Team Deathmatch, Capture the Flag, Zombie Survival) – no Wi-Fi needed.
  Choose the mode, map, match time, 2 to 8 players (you + computer players) and difficulty.
- **In rooms** there are no bots unless the host adds them in the lobby (**Computer players**, 0 to 7).
  A bot leaves when a real player needs its place (max 8 total).
- **Difficulty**: Easy / Normal / Hard changes aim wobble, reaction time, aim speed, grenade use
  and whether bots switch weapons. Tune the tables at the top of `scripts/bot.gd`.
- Bots send the same inputs as a player (move, aim, shoot, switch, grenade), so they follow all
  the same rules – unlimited ammo/nitro, grenade limit, no friendly fire.

## Game modes
Pick the mode in the menu before **Create Room** (the host's choice is sent to everyone).

| | Free-for-all | Team Deathmatch |
|---|---|---|
| Sides | Everyone vs everyone | Your team vs the enemy, new players join the smaller team. Everybody sees the own team in **blue** and the enemies in **red** (`Player.team_color()`) |
| Spawns | Anywhere | Team 0 on the left half, team 1 on the right half |
| Who is who | – | Clothes, helmet, name and health bar in blue (own team) or red (enemies), a green arrow above team mates (`soldier_rig.gd`) |
| Friendly fire | – | Off: bullets and grenades pass through teammates |
| Win | Most kills when the time is over | Most kills when the time is over |

**Match time:** 3, 5, 10 or 15 minutes, chosen before the match (`time_choices()` in `scripts/game_rules.gd`). Every match goes on until the
time is over, then the higher score wins. Only Gun Race can end earlier. Zombie Survival has 5, 10, 15 minutes (stay alive to win) or no limit.
The score table shows for 8 seconds, then a new match starts automatically.

**Airdrop** (`scripts/airdrop.gd`, pictures in `assets2d/drop`), only in Free-for-all and Team Deathmatch and only when "Airdrop" is ticked beside the
match time: after 30 seconds, then every minute, a ship flies along the top of the screen and drops a box with a parachute. The ship is only
a picture. The first to touch the box gets a strong gun, a shield (stops 100 damage, 20 seconds) or double damage (10 seconds).
In Deep Caverns the box comes out of the ceiling. Friends with 7.3 can join a 7.4 room, but do not see the box.

**Gun Race** is free-for-all with one gun at a time: every kill (also with a grenade, gas or knife) gives the next gun of `RACE` in
`scripts/weapons.gd`, a kill with the last gun wins. No guns lie on the map, only health.

**Zombie Survival** (`scripts/zombies.gd` waves, `zombie.gd` one zombie, `zombie_rig.gd` its look): friends and bots together against
endless waves. Runners come from wave 2, spitters from 3, brutes from 4. A dead player returns after 10 seconds, a dead bot after the wave;
when nobody is left standing the game is over. At most `AT_ONCE` zombies are on the map, for slow phones.

**King of the Sky** (`scripts/king.gd`) is free-for-all: one island glows, whoever stands there alone gets a point every second.
After 45 seconds (`STAYS`) another island glows.

**Last Soldier Standing** (`scripts/standing.gd`) is free-for-all in rounds with one life each. After `CALM` seconds a storm closes in on one
place. Who is out watches the others; who joins late starts in the next round. New rounds start until the match time
is over (the last round is played to its end); the most rounds won wins.

## How the netcode works
- Clients send only inputs (move, aim, shoot) every frame.
- The host runs all physics, bullets, damage and the rules (so unlimited ammo/nitro
  can't be faked by a modified client), and sends snapshots 30×/second.
- Clients move their own soldier at once (`player.gd: predict`) and slide towards the host's answer;
  other players keep moving between snapshots.

## Speed on phones
- `shaders/terrain_bake.gdshader` paints the rock once per match; `terrain.gdshader` only shows that picture.
- On phones the sky is drawn at half size. Start with `-- --phone` to see the phone version on a PC.
