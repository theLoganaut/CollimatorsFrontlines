extends Node
## Autoload. Steamworks through the GodotSteam GDExtension (addons/godotsteam,
## Steamworks SDK 1.65). Starts Steam with the game's App ID (project setting
## steam/initialization/app_data/app_id, 5441720) and keeps its callbacks
## running. Steam is optional: without the extension (tests, --script tools)
## or without a running Steam client, `available` stays false and the game
## plays on as normal.

const APP_ID_SETTING := "steam/initialization/app_data/app_id"
const DEFAULT_APP_ID := 5441720

## Steam initialised and the user logged on.
var available: bool = false
var app_id: int = DEFAULT_APP_ID
var user_id: int = 0
var user_name: String = ""
## Why Steam isn't available ("" when it is), for logs and crash reports.
var status: String = ""
## Steam Cloud syncs the saves (Auto-Cloud, tools/steam/STEAMWORKS.md): on
## for this account and this app. Set at launch; logged in the crash trail.
var cloud_on: bool = false
## Running on a Steam Deck (Steam sets SteamDeck=1 there; or FRONTLINES_DECK=1
## to try the Deck's behaviour on a PC).
var on_deck: bool = false

var _steam: Object = null
## The Daily Operation's leaderboards (DailyBoard); there with or without Steam.
var daily_board: DailyBoard

func _ready() -> void:
	app_id = int(ProjectSettings.get_setting(APP_ID_SETTING, DEFAULT_APP_ID))
	on_deck = OS.get_environment("FRONTLINES_DECK") == "1" or OS.get_environment("SteamDeck") == "1"
	daily_board = DailyBoard.new()
	add_child(daily_board)
	if not Engine.has_singleton("Steam"):
		status = "GodotSteam extension not loaded"
		return
	_steam = Engine.get_singleton("Steam")
	# embed_callbacks = true: GodotSteam runs Steam's callbacks every frame itself.
	var result: Dictionary = _steam.steamInitEx(app_id, true)
	if int(result.get("status", -1)) != 0:
		status = "Steam init failed: %s" % result.get("verbal", "unknown")
		push_warning(status)
		CrashLog.crumb(status)
		return
	available = _steam.loggedOn()
	user_id = _steam.getSteamID()
	user_name = _steam.getPersonaName()
	status = "" if available else "Steam user not logged on"
	CrashLog.crumb("Steam: app %d, %s" % [app_id, user_name if available else status])
	# (this GodotSteam has no isSteamRunningOnSteamDeck; Steam sets SteamDeck=1 on a Deck, read above)
	if on_deck:
		CrashLog.crumb("Running on a Steam Deck")
	if available:
		cloud_on = _steam.isCloudEnabledForAccount() and _steam.isCloudEnabledForApp()
		CrashLog.crumb("Steam Cloud: %s (account %s, app %s)" % ["on" if cloud_on else "off",
			_steam.isCloudEnabledForAccount(), _steam.isCloudEnabledForApp()])
	if GameSettings.reset_achievements and available: # debug: earn them again
		reset_achievements()
	# achievements and stats from before Steam knew about them (or offline) catch up
	unlock_achievements(Profile.achievements.keys(), Achievements.steam_stats(Profile.career()))
	if available:
		get_tree().scene_changed.connect(update_presence)
		update_presence()
		daily_board.submit_pending() # a daily finished offline or before Steam answered

## The GodotSteam singleton, or null when Steam isn't available.
func api() -> Object:
	return _steam if available else null

## Rich Presence: what friends see in their Steam list. The tokens
## (#Base, #CoopLobby, #Mission, #Fight) are in tools/steam/rich_presence.vdf, uploaded
## in Steamworks (Community → Rich Presence); %fight%, %mission% and
## %location% fill them in. Called on every screen change.
func update_presence() -> void:
	var steam := api()
	if steam == null:
		return
	var run: RunData = RunState.run if RunState.is_active() else null
	if run == null and CoopSession.active(): # "In a co-op lobby (2/4)"
		steam.setRichPresence("pilots", "%d/%d" % [CoopSession.lobby.size(), CoopSession.MAX_PILOTS])
		steam.setRichPresence("steam_display", "#CoopLobby")
		return
	if run == null:
		steam.setRichPresence("steam_display", "#Base")
		return
	steam.setRichPresence("location", str(run.location.get("name", "")))
	steam.setRichPresence("mission", run.mission_name())
	var coop := run.coop()
	if coop: # "Co-op (2 pilots): Assault at Shipyard"
		steam.setRichPresence("pilots", "%d pilots" % run.pilot_count())
	var scene := get_tree().current_scene
	if scene != null and scene.scene_file_path == RunState.PHASE_SCENES[RunData.PHASE_FIGHT]:
		var kind: String = run.current_node().get("kind", RunMap.KIND_FIGHT)
		steam.setRichPresence("fight", {RunMap.KIND_ELITE: "Elite fight", RunMap.KIND_BOSS: "Boss fight"}.get(kind, "Fight"))
		steam.setRichPresence("steam_display", "#CoopFight" if coop else "#Fight")
	else:
		steam.setRichPresence("steam_display", "#CoopMission" if coop else "#Mission")

## Debug (GameSettings.reset_achievements): clears this account's achievements
## on Steam (and its stats) and the game's own list, which would otherwise set
## them on Steam again at the next launch. Chips they paid are kept.
func reset_achievements() -> void:
	var steam := api()
	if steam == null:
		return
	steam.resetAllStats(true)
	steam.storeStats()
	CrashLog.crumb("Debug: reset %d achievements" % Profile.achievements.size())
	Profile.achievements.clear()
	Profile.save()
	GameSettings.reset_achievements_done()

## Marks achievements earned on Steam (ids = data/achievements.json ids,
## the API names in Steamworks) and sets the stats that show progress toward
## the career ones (Achievements.steam_stats: {api name: total}). Already-earned
## achievements are a no-op; nothing happens without Steam.
func unlock_achievements(ids: Array, stats: Dictionary = {}) -> void:
	var steam := api()
	if steam == null or (ids.is_empty() and stats.is_empty()):
		return
	for id in ids:
		if not steam.setAchievement(str(id)):
			push_warning("Steam: no achievement '%s' in Steamworks" % id)
	for stat in stats:
		if not steam.setStatInt(str(stat), int(stats[stat])):
			push_warning("Steam: can't set stat '%s' (not in Steamworks, or below its last value)" % stat)
	steam.storeStats()

## Steam's on-screen keyboard over `field` (a LineEdit or TextEdit that has
## focus): it types into the field like a real keyboard. Only Steam in Big
## Picture / on a Deck shows one; returns whether it did.
func show_keyboard(field: Control) -> bool:
	var steam := api()
	if steam == null or not steam.has_method("showFloatingGamepadTextInput"):
		return false
	var xf := field.get_viewport().get_final_transform() * field.get_global_transform_with_canvas()
	var r := xf * Rect2(Vector2.ZERO, field.size)
	var multiline := 1 if field is TextEdit else 0 # FLOATING_GAMEPAD_TEXT_INPUT_MODE_*
	return steam.showFloatingGamepadTextInput(multiline, int(r.position.x), int(r.position.y), int(r.size.x), int(r.size.y))
