# Collimators: Frontlines

Turn-based, Slay-the-Spire-style mech combat game in **Godot 4.7 / GDScript**. You pack shaped
components into a chassis grid. Each component grants cards, and you spend **Heat** to play them against
individual enemy components. A mech is destroyed once all of its hardpoints are, or (enemies) once its HP falls to its threshold.

**Scene flow:** War Room (main scene) → War Table → sector map (3 locations, each with a rolled mission type) →
pop-up (optional seed) → Launch → `LocationMap` (Slay-the-Spire-style stops: fights, elites, events, repair bays,
autonomous bays, boss) → the stop's screen (`CombatScene`, `RewardScreen`, `RefitScreen`, `RepairBayScreen`,
`ShopScreen`, `EventScreen`) → back to the map; a run ends in `DebriefScreen` → War Room. The War Room's Hangar
(`HangarScreen`) picks the mech and its Surplus starting loadout from parts it has unlocked: starting parts and any seen in a run (`RunData.parts_seen` → `Profile.seen_parts`, `Profile.part_unlocked`); debug: `[debug] unlock_all_parts=true` in `user://settings.cfg` or `FRONTLINES_UNLOCK_PARTS=1` opens them all. Autoloads: `RunState` (the run, `scripts/run/RunData.gd`,
saved by `SaveGame`), `Profile` (what persists between runs), `SceneRouter` (fades), `Sfx`, `Tutorial`, `Gamepad`. `scenes/Main.tscn` is a standalone
fight with no run, used by dev tools.

**Data:** `data/components.json`, `data/chassis.json` and every enemy in `data/mechs/` are Refit Bay imported verbatim
(`tools/import_refit_bay.py <export.json>`; enemies come from Refit Bay's **Enemies** tab, with their AI profile and boss
lines). `data/component_rules.json` says how each effect plays. Player mechs (`bastion/redline/jackal.json`) name parts by id.
Parts named "(C) …" in Refit Bay are Claude's drafts (shown without the prefix in game; `claude_draft` in components.json);
their mechanics are written in `tools/claude_parts.py` (`rules` merges them into component_rules.json). The card rework
(Hermes: `Frontlines Dynamic Turn Rework Phase 5 …` notes) keeps its reworked/added cards and rewritten passives in `tools/card_pass.py`
(`refit` patches a Refit Bay doc, `components` patches components.json + rules; claude_parts.py takes those parts' cards from it). Reactors are passive-only. Weight classes are
enforced: Light/Medium/Heavy parts only fit that class, General fits all. Missions, sectors (with encounter pools), events,
directives, liveries and Operator lines are JSON in `data/`. **Every tuning number is in `data/balance.json`**; rerun
`tools/balance_sim.sh [runs] [--report] [--set=section.key=value]` after changing numbers (bots: smart, focused, casual, and
builder, which also takes parts, refits and shops; they take deployment orders and random event choices; options like
`--mech=<enemy>.swap=a:b`, `--orders=`, `--variants=`, `--sweeps=` are listed atop `tools/balance_sim.gd`). `tools/duel_sim.gd [fights] [--only=a,b+c] [--verbose]` puts a fresh pilot against each enemy (or squad) alone: win rate, turns, damage a turn, turn-by-turn with `--verbose` (stalls and harmless enemies show here; the run sim's enemy table counts stalls too). `tools/card_value.gd` measures every attack card's damage per Heat (outliers by rarity) and what each protocol adds on the hardest-hitting cards. `tools/check_all.sh` runs the tests, `tools/validate_data.gd` (every
data reference resolves) and a sim smoke run; run it before calling work done. `tools/coop_procs.sh [pilots] [seed]` plays a whole co-op run with bots across separate processes (one per pilot, over `LocalTransport`) and checks they end in step. `tools/golden.sh check [25]` is the golden
master for refactors (seeded sim traces must stay identical); rerecord (`record`) after intended rule or data changes. Art working files (Discord sign, Steam capsules) are in `art_src/` (`.gdignore`d), not the git-ignored `build/`. `tools/Screenshot.tscn` opens a run screen
(shop, refit, combat, map, event) in a set state and saves a PNG (needs a window, not `--headless`). New `class_name` scripts need
`Godot --headless --editor --quit` once to register, and tests (`--script`) can't see autoloads.

**Code shape:** `CombatManager` holds a fight's state; its rules are static helpers taking it (`CombatAttack`, `CombatProtocols`,
`CombatEnemyTurn`, `CombatHeat`). Player decisions go through `CombatManager.apply(cmd)` (id-based commands, logged in
`command_log`, replayable). `RunData` likewise delegates to `RunEvents`, `RunShop`, `RunParts`, `RunSave`. Enemy turns (Phase 6): `data/enemy_ai.json` gives each enemy two-turn rhythms of themes (assault/guard/charge/afflict/recover/combo),
openers, squad roles, on_lost and phase 2; `EnemyAI.plan_all` plays every affordable card in theme order, `EnemyAI.repair` updates
the shown plan after each player command, and a Charge fires free at `enemy_ai.charge_mult` next enemy turn unless its part is stopped. Location rules and
mission variants are `Conditions` (`data/conditions.json`); the seeded daily run is `Daily`. Threat levels 1-5 (`Threat`, `data/threat.json`, balance.json "threat")
stack per location, picked in the War Table pop-up; the run's mission carries `threat`, Profile `threat` keeps what's unlocked.
**Combat scaling:** `balance.json` "combat" (`damage_mult`, `heat_add`, `hp_mult`, `heat_mult`) is applied to every Refit Bay
part as it loads (`ComponentLibrary.make`), player and enemy alike, so the game shows the scaled numbers while Refit Bay and
components.json keep the originals (target: about 6 turns a fight). Tests run with it off (`tests/run_tests.gd`), so rule tests
use Refit Bay's numbers; rule tests that need a kit use `tests/fixtures/*_classic.json`, not the live starting kits (all
Surplus, about 50 damage a turn; the Hangar and saved loadouts are Surplus only).
**Combat rules to know:** each card plays once per turn and is back next turn (`CombatManager.spent`; Logan: nothing
more, nothing less). The Vent action (player before any card; enemies with nothing to play) vents a flat
`heat.vent_action_share` at the next dispersal. An enemy that started with cards and can never play one again (all its card parts destroyed or Offline) retreats as its turn starts; that counts as a kill, bosses included. So does one that started with a card that can hurt you and has none left (`enemy_ai.retreat_when_harmless`). One protocol waits at a time (no stacking): priming another replaces it, for the player and enemies alike. Turn variety trials (2026-11-19, switches in balance.json): unspent player Heat is saved into next turn's max (`heat.bank`, `MechData.banked_heat`); each turn one part across all regular/elite enemies is analyzed and takes ×1.5 from the player (`analysis`, `CombatManager.analyzed`, `AnalysisOverlay`); enemies play at most `enemy_ai.max_cards` a turn by tier; no-damage cards skip `heat_add` and get ×`utility_shield_mult` Deflect/Absorb (the player's only while `combat.utility_enemies` is false). Tests run with all four off (`TestTurnVariety` turns them on). Pointing parts (Coolant Flush) give their status only at the start of
combat. Event buttons are built from their outcome (`EventOutcome`: the label, then one short sentence per effect, gains first: "+70 Scraps. Hardpoints Jam 1 next fight."); every gain needs a cost. A run's frame grows at most
one ring past the chassis' original bounds (`RunData.base_bounds`). Run saves go through `SafeFile` (atomic, with a backup),
are versioned (`RunData.SAVE_VERSION`, `SaveMigration`; `SaveMigration.problems` refuses a save that names parts/enemies/events
that no longer exist, and `tests/fixtures/saves/` holds saves from released builds that must keep loading) and carry their mission, so retuning missions.json doesn't change a
run in progress.

**Meta:** Scraps = in-run money; Chips = meta currency (`scripts/run/Meta.gd`, state in `Profile`). The War Room stations
(Directives, Pilot Log, Memorial Wall, Info Bay, Livery Bay) are `scripts/hub/*Screen.gd` on `HubScreen`, each over its own dimmed room art (`assets/warroom/screens/<station>.png`, `backdrop_name()`). The training run
is the `training` mission, coached by the `Tutorial` autoload (screens call `Tutorial.reached(point, targets)` /
`Tutorial.event(name)`). Sound effects are synthesized by the `Sfx` autoload; call `Audio.play(key)`; music and ambience
loops (`SoundLoops`, rendered on a worker thread) via `Audio.music(key)` / `Audio.ambience(key)`. Settings (`GameSettings`,
per machine in `user://settings.cfg`): per-bus volume, colorblind-safe statuses (`Palette.status_color`), reduce motion,
the combat log's open state (closed by default; Log button / L), whether the description box (shown only while
something is hovered) also needs Shift held, and key bindings (`GameSettings.KEY_ACTIONS`, `key()` / `is_key()`; never
compare a letter keycode directly). `KitMath.best_turn` is the "damage a turn" yardstick (starting kits, salvage compare).
**Recordings and playtests:** every run fight is recorded (`FightRecord`: mechs at the start, seed, fight-start
statuses, commands; saved by `Replays` in `user://replays/`, named in the run's `fight_log`). The Pilot Log's Watch
buttons play one back in `CombatScene`'s replay mode (`CombatScene.replay_record`). Every finished run also writes a
playtest report (`PlaytestReport`, `user://playtests/`; Settings → "Save playtest report" mid-run);
`tools/playtest_report.gd [file|folder] [--turns]` prints each fight and checks it still replays the same.
**Media capture** (`Capture` autoload): the screenshot key (F9) saves to `user://screenshots/` and the Steam library; Steam Game
Recording gets timeline markers (`Capture.watch_fight`, a phase per fight, a marker per highlight). `tools/render_replay.sh <file|latest>
[--res=WxH] [--clean]` renders a recorded fight to mp4 under Movie Maker (it sizes the window through a temporary `override.cfg`;
`GameSettings.apply` leaves the window alone while a movie is being written).
**Crash reports** (`CrashLog`, autoload `CrashWatch`, first): a session file touched every 2 s and a trail of what the player did
(screens, hovered parts/cards/intents, cards played, turns; `CrashLog.crumb`) plus every engine/script error with its backtrace,
flushed line by line to `user://session/`. A launch that finds the last session never quit writes `<stamp>_crash.txt` (verdict,
last action, system/GPU, trail, the end of that session's Godot log) to `user://playtests/`; a run continued after it lists it in
`RunData.resumes`, and the run's playtest report carries the text.
**Feedback** (`Feedback`, `FeedbackDialog`): the Feedback button right of the location name on every screen (combat: right of the
turn plate, which names the location), Settings → Send feedback, or F8 posts the pilot's note, where they are (`Feedback.context`), and
a zip (screenshot, the fight in progress as `fight_replay.json` (a one-fight playtest report), run so far,
last week's crash report, session trail, Godot log, profile, settings) to a Discord webhook; the address is `FEEDBACK_WEBHOOK` in
`tools/steam/config.local.sh` (git-ignored, read by `config.sh`; it travels encrypted as `tools/steam/secrets.enc`: `tools/secrets.sh lock` after changing it, and `config.sh` unlocks it on a machine with the key `~/.config/frontlines/secrets.key`), stamped into the build by the release script (`BuildInfo`), or `user://feedback_webhook.txt` for a dev test.
**Steam** (App ID 5441720, project setting `steam/initialization/app_data/app_id`): the GodotSteam GDExtension in
`addons/godotsteam` (Steamworks SDK 1.65; the steam_api libraries are copied from Valve's SDK). The `SteamService` autoload
starts it and `SteamService.available` / `api()` say whether Steam is up; without the extension or a running client the game plays on.
**Releases to testers** ("build it" / "push a build"): `tools/steam_release.sh [--desc "..."]` exports Windows (macOS too if
`DEPOT_MACOS` is set) and uploads it with SteamCMD (one branch, default: Logan sets each build live on the Steamworks Builds page; settings: `tools/steam/config.sh`; logs:
`build/steam/logs/`). It runs on the Mac or on Logan's Windows PC (Git Bash; config.sh picks each one's SteamCMD and Godot). If it says SteamCMD needs a login, Logan runs `tools/steam_release.sh --login` himself on that machine (password + Steam Guard).
`tools/ship.sh` = push `main`, then `steam_release.sh` (Logan's one command). Every push to `main` runs a build check on GitHub (`.github/workflows/build_check.yml`: validate_data, a short sim for script errors, the Windows export; not the combat rule tests). It can't upload: Steam Guard binds SteamCMD's login to Logan's own machines.
**Versions** (`project.godot` config/version, `export_presets.cfg`, `current` in `data/changelog.json`; validate_data checks they match): a release bumps them and adds its notes to `releases`. The What's Next?! roadmap (`next.updates`) has no version numbers, only minor/major and when, so bug-fix releases and moving items between updates never renumber it.
**Achievements** (`data/achievements.json`, `Achievements`, earned in `Profile.record_run`, Pilot Log tab).
**Gamepad** (`Gamepad` autoload): the stick drives the mouse cursor and A clicks, so screens need nothing of their own;
buttons press the bound keys; a screen can take buttons first (`Gamepad.handler.pad_button`, combat does). Input comes
through the Steam Input API with In-Game Actions when Steam has the game's actions bound (`SteamPad`; the Action Manifest
is `steam_input/game_actions_5441720.vdf`, copied next to each build's executable; setup steps in `tools/steam/STEAMWORKS.md`),
else Godot reads the pad directly; both give the same pad ids (JoyButton values). Prompts with `{key:<action>}` tokens
(`UIKit.set_prompt` / `prompt_label`, the Tutorial) show Steam's glyph for the bound button; a lost controller pauses
(`FocusPause`). Steam Deck: `FocusPause` also pauses in the background, `GameSettings.text_size` (Large on a Deck),
`FRONTLINES_WINDOW=1280x800` / `FRONTLINES_DECK=1` / `FRONTLINES_TEXT_SIZE` / `FRONTLINES_PAD` for checking layouts. Code that
polls the left mouse button uses `Gamepad.left_held()`. Card text in part cards uses `UIKit.rich_label`
(`StatusGlossary.annotate`: statuses and keywords tinted, with their rule as a hover hint).
Mech sprites (PixelLab, 128×128, straight-on) are `assets/enemies/<id>.png` and `assets/mechs/<id>_front.png` /
`_back.png`, loaded through `MechArt`; a mech without one keeps the placeholder. An enemy with `assets/enemies/<id>_anim.png` (square frames side by side, frame 0 = the still) loops it in combat (`MechArt.enemy_sprite`; still with Reduce motion). A boss's phase-2 form is `assets/enemies/<id>_p2.png` (its idle loop `<id>_p2_anim.png` is built from it by `tools/boss_p2_anim.py`, which animates the sprite's own pixels; rerun it after replacing a `_p2.png`): at half HP (or from the start at threat level 4) `EnemyPanel.play_phase2` burns it in over the old sprite, and `PlayField.set_phase2` turns the background ominous for its location (grade shader, doubled weather, an `Omen` layer: lightning, glitches, embers).
Component art is `assets/components/<library id>.png` (32 px per cell of the unrotated shape), drawn tile by tile over
the part's cells, turned with the part, by `PartArt`. Grid squares have no fill: `PartArt.draw_part_cell` /
`draw_empty_cell` draw every grid's squares as see-through edges in the category color (a part without art keeps a faint tint).
The War Room is pixel art in `assets/warroom/` (624×390, drawn ×1152/624): `room.png`, then each station's piece as a
`Hotspot` (hover and clicks only on its opaque pixels, yellow outline of its shape) with a `HoloLabel` projected from a
fixed emitter on it; three views the camera pans between (`WarRoomScreen.VIEWS`: center, `wall_left.png` with the Research and Info
Bays, `wall_right.png` with the Livery Bay and Pilot Log; edge arrows, A/D or ←/→, the bumpers; training's tour pans with it); live holograms, dailies, sector beacons and Memorial Wall trophies (`Profile.memorial_points`) are drawn on top.
The War Table's sector map is a generated theater (`WarMap`, seeded by `Profile.sector_seed`: coast, mountain flank, river,
front line, units; each location placed by its `map_zone` in sectors.json) shown by `SectorMapView` as a 3D hologram
(`HoloTerrain`: heightmap mesh in a SubViewport, composited additively) with a 2D overlay of markers; `LocationPopup` is glass, beamed from the marker.
In a run the same look carries on: `LocationMapScreen` is a `HoloTerrain` of the location (`WarMap.location_terrain`, by its `map_zone`)
with the stops on pins; `RefitScreen`, `ShopScreen` and `RepairBayScreen` extend `WorkshopScreen` (pixel-art bay in `assets/run/`, the mech as a hologram,
glass panels, Cargo plus a 6×6 workbench `RunData.bench`; parts left on the bench are scrapped for scraps, `Economy.scrap_value`);
combat's `CardUI`, `DescriptionBox`, `CombatLog`, `HeatBox`, name plates, End Turn and `PartCardUI` are glass with the part's art (`PartArt.draw_shape`).
`RewardScreen` sits over the fight's own background (`RunScreen.backdrop()`), `DebriefScreen` over the dimmed War Room. `EventScreen` shows the event's own scene, dimmed (`assets/events/<event id>.png`, PixelLab Pixen 640×400).
The Operator speaks from glass comm panels with his portrait (`OperatorPortrait`, `assets/operator/operator.png`, a handler in shadow): the War Room's line and the training coach (`Tutorial`), both typed in.
The Hangar is the bay behind that door (`assets/warroom/hangar_bay.png`): the mech as a hologram (`MechArt.hologram_material`)
on the pad, and `GlassPanel` holo screens: chassis + a 6×6 workbench (`Profile.hangar_bench`, never launched), `PartPreview`
and `ArmoryBrowser` (search, category chips, sort).
Combat backgrounds are `assets/backgrounds/`, listed per location and tier in `data/backgrounds.json` with where
enemies' feet stand (`PlayField` draws them, with `Rain` for rainy ones; `CombatScene` stands the enemies on those spots).

## Source of truth: the Hermes vault

Design notes, decisions, change logs and tasks live in the Hermes vault at `~/hermes-hub/hermes-vault/projects/collimators-frontlines/`
(follow `~/hermes-hub/hermes-vault/CLAUDE.md` when reading or changing it). **Never use Notion**: the old Notion pages were imported
into the vault and Notion is no longer kept up.

`notes/Frontlines Game Home.md` is the index. Open only the note you need (all in `notes/`):

| Note | Contents |
|---|---|
| Frontlines Game Overview | Pitch, pillars, core concepts, glossary |
| Frontlines Chassis | Redline / Jackal / Bastion cell maps, max heat, heat-check timing, starting loadouts, frame ring |
| Frontlines Components & Cards | Categories, rarity targets, card anatomy, passives, protocols, per-part rulings |
| ↳ Frontlines Hardpoints / Reactors / Protocols Catalog | Generated from components.json |
| Frontlines Statuses & Links | Status/state rules, keywords, link and facing-arrow system |
| Frontlines Combat Rules | Round structure, venting, Vent action, overheat, once-per-turn cards, damage, win/lose |
| Frontlines Enemies | Principles (intents, enemy heat), AI profiles, bosses, roster, location pools, win rates |
| Frontlines Runs & Progression | Missions, map, encounters, salvage, Cargo/workbench, refits, repairs, shops, events, deployment orders |
| Frontlines Hub & Meta-Progression | War Room stations, Hangar, Operator, Chips, directives, liveries, co-op |
| Frontlines Balance Targets | Feel targets, HP calibration, current sim results, watch list |
| Frontlines UI & Screens | **Chosen combat layout = Logan's sketch**, card face, intents, status icons, settings, screen flow, art |
| Frontlines Tech & Tools | Project setup, data files, tools, Refit Bay, conventions |
| Frontlines Change Log (+ `Frontlines Change Log 0.X.X`) | One note per version with what changed, the version in progress, and the roadmap. **Add every change to the in-progress version's note as it's made** |
| Frontlines Dynamic Turn Rework (+ its Phase notes) | The card/turn rework: audit, design framework, rules spec, enemy AI design and build, card batches |
| Frontlines Scratchpad & Backlog | Logan's in-progress thoughts (not decided); open work is tasks in `tasks/` |
| Frontlines Decisions to Make | Open questions waiting on Logan |

## Other sources

- **Refit Bay** (authoritative component/card/chassis numbers): https://claude.ai/artifact/Hw6ggBMRNmmcSzutZ8ta3k
  Read it with the Artifact tool: `read_db` → `get`, collection `data/users/me`, doc `refit_bay`.
- **Combat Screen Layout Options** (early mockups A/B/C, exploration only, **not** the chosen UI): https://claude.ai/artifact/2eZL6ybson1eCNNNfQ8oes

## Working rules

- **Mechs use only Refit Bay parts**, player and enemy alike: components, HP, shapes, cards and effect text copied verbatim. Never make up a part or effect unless Logan explicitly asks.
- Settled decisions go into the matching Hermes note (table above), not only into chat or code. Never Notion.
- Treat Scratchpad → "Thoughts in progress" as undecided. Pages tag items **Decided / Proposed / Open / Shelved / Cut**; only Decided is settled.
- Godot CLI for headless runs/tests: `/Applications/Godot.app/Contents/MacOS/Godot` on the Mac; on Windows,
  `~/Desktop/Projects/Godot_v4.7-stable_win64_console.exe`.

## Planning

Tasks and notes for this project are in `~/hermes-hub/hermes-vault/projects/collimators-frontlines/`. Start at `Collimators Frontlines.md` there, and follow `~/hermes-hub/hermes-vault/CLAUDE.md` when reading or changing them.
