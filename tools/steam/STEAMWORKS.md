# Steamworks setup (partner.steamgames.com, app 5441720)

The game side of each of these is built; these are the settings on Steam's
side. Publish the changes (Publish tab) after editing.

## Steam Cloud (App Admin → Steam Cloud)

Saves live in Godot's user folder. Godot turns the colon in the project name
into a dash, so the folder is `Collimators- Frontlines`.

- Byte quota per user: 50 MB · Number of files allowed per user: 100
- Auto-Cloud root paths:

| Root | Subdirectory | Pattern | OS |
|---|---|---|---|
| WinAppDataRoaming | `Godot/app_userdata/Collimators- Frontlines` | `profile.json*` | Windows |
| WinAppDataRoaming | `Godot/app_userdata/Collimators- Frontlines` | `run_save.json*` | Windows |

- Root overrides (so Mac and Linux builds share the same saves):
  - WinAppDataRoaming → MacAppSupport (macOS), same subdirectory
    (`~/Library/Application Support/Godot/app_userdata/Collimators- Frontlines`).
  - WinAppDataRoaming → LinuxXdgDataHome (Linux + SteamOS), with "Replace Path"
    `godot/app_userdata/Collimators- Frontlines`: Godot's folder is lowercase on Linux
    (`~/.local/share/godot/app_userdata/...`), and Linux paths are case-sensitive.

The `*` takes each file's `.bak` (SafeFile's backup) too. Left out on purpose:
`settings.cfg` (per machine), `replays/`, `playtests/`, `session/`, `logs/`.

## Achievements (App Admin → Stats & Achievements → Achievements)

API name = the id in `data/achievements.json`. The game sets them when a run
earns them (`Profile._earn_achievements`) and re-sends every earned one on
launch, so testers who earned some before this get them too. Each needs a
256×256 achieved and unachieved icon (JPG): `art_src/achievements/out/achieved/<id>.jpg` and `out/locked/<id>.jpg` (`art_src/achievements/draw.py` makes them).

| API name | Name | Description |
|---|---|---|
| first_win | First Win | Win your first fight |
| elite | Elite Hunter | Beat your first elite |
| boss | Kingslayer | Defeat your first boss |
| clear | Mission Complete | Clear a location. |
| daily | Daily Operator | Complete a daily operation |
| untouched | Can't Scratch This | Win a fight without taking damage |
| close_call | Just A Scratch | Win a fight with a tenth or less of your HP remaining |
| blitz | Got Places to Be | Win a fight in 3 rounds or less |
| big_hit | Heavy Hitter | Land a single hit of 30 or more damage |
| big_turn | One Mech Army | Deal 100 damage in one turn |
| cool_head | Cool Headed | Clear a location without overheating |
| parts_100 | Scrapper | Destroy 100 enemy parts |
| damage_10k | Top Performer | Deal 10,000 total damage |
| runs_10 | Just Getting Started | Finish 10 missions |
| all_mechs | Jack of all Mechs | Clear a location with each starter mech |
| streak_3 | Just That Easy | Complete 3 missions in a row. |
| all_bosses | Hit List | Defeat every boss |

## Stats (App Admin → Stats & Achievements → Stats)

Three INT stats show progress toward the career achievements. The game sets
each one to the pilot's running total (`steam_stat` in `data/achievements.json`,
`Achievements.steam_stats`) after every run and again on launch, so totals from
before the stats existed fill in too. Then, on each achievement, set
**Progress Stat** to its stat with the range 0 to the unlock value.

| API name | Type | Set by | Default | Min | Max | Increment only | Progress for |
|---|---|---|---|---|---|---|---|
| parts_destroyed | INT | Client | 0 | 0 | (blank) | yes | parts_100 (0–100) |
| damage_dealt | INT | Client | 0 | 0 | (blank) | yes | damage_10k (0–10000) |
| missions_finished | INT | Client | 0 | 0 | (blank) | yes | runs_10 (0–10) |

Leave Max blank: a total past it would make `setStatInt` fail. Publish after
adding them, together with the achievements.

## Rich Presence (Community → Rich Presence Localization)

Upload `tools/steam/rich_presence.vdf`. The game sets `steam_display` to
`#Base` (War Room, Hangar, Debrief), `#Mission` (any run screen) or `#Fight`
(a fight), with `%location%`, `%mission%` and `%fight%` filled in
(`SteamService.update_presence`).

## Steam Input (App Admin → Application → Steam Input)

The game reads its controls through the Steam Input API with In-Game Actions
(`scripts/core/SteamPad.gd`): `steam_input/game_actions_5441720.vdf` is the
Action Manifest (the game's actions: Click, Back, End turn, Previous / Next
card, Right-click, Fast-forward, Map, Log, Settings menu, the cursor and scroll
sticks, the D-pad nudges). `tools/steam_release.sh` copies it next to each
build's executable and the game points Steam at it
(`setInputActionManifestFilePath`). Prompts show Steam's glyph for whatever
button each action is bound to; players rebind in Steam's configurator (or
Settings → Keys and controls → Gamepad → Rebind in Steam). A controller that
goes away pauses the game.

Until the game's actions are bound on a controller, it plays through Steam's
Gamepad template as an ordinary pad (Godot reads it directly), so nothing
breaks while this is set up.

1. **Steam Input settings:** Steam Input default configuration →
   **Custom configuration, bundled with the game** (it needs the Action
   Manifest, which ships in the depots). Opt in the controller types:
   Xbox, PlayStation, Nintendo Switch, generic gamepads and Steam Deck.
2. **Default bindings, one per controller type:** launch the game from Steam
   with that controller, open its controller layout (Big Picture, or the Steam
   button on a Deck → Controller settings), bind each action, then
   Export Layout → Save new template. The file lands in
   `Steam/steamapps/common/Steam Controller Configs/<account id>/config/5441720/`.
   Copy each into `steam_input/` (e.g. `xbox.vdf`, `ps5.vdf`,
   `switch_pro.vdf`, `steamdeck.vdf`) and they get listed under
   `"configurations"` in the manifest, so every player starts with them.
   Suggested layout (matches the game's text): left stick cursor, right stick
   scroll, A click, B back, Menu/Start settings, Y end turn, X right-click,
   LB/RB previous/next card, RT (held) fast-forward, View/Back log, right
   stick press map, D-pad nudges.
3. **Store:** Controller support → **Full controller support**, with the
   controller types above.

## Shipping a build

`tools/ship.sh` does both steps from the Mac: pushes `main` to GitHub, then
exports and uploads with `tools/steam_release.sh` (options pass through, e.g.
`--desc "..."`). It stops first if you're not on `main`, have uncommitted
changes, or GitHub's `main` has commits you haven't pulled. Then set the
build live on the Builds page as before.

Every push to `main` also runs `.github/workflows/build_check.yml` on GitHub:
the data check, a few simulated runs to catch script errors, and the Windows
export (the combat rule tests don't gate it). It doesn't upload: Steam Guard
ties SteamCMD's saved login to the machine that made it, so a GitHub runner
can't reuse the Mac's login (tried 2026-10-14 on Linux and macOS runners).
Optional secret: `FEEDBACK_WEBHOOK`, stamped into the checked build.
