# Steam upload settings for tools/steam_release.sh. No passwords here: SteamCMD
# keeps its own login after the one-time `tools/steam_release.sh --login`.

# The Steam account that uploads builds (a Steamworks account with build rights for the app).
STEAM_USER="lyle20222"

APP_ID=5832670 # the demo app (demo branch; main: 5441720)
# Depot IDs from Steamworks (App Admin -> SteamPipe -> Depots). A new app's first
# depot is usually the App ID + 1; check it there. Leave the macOS one empty to skip it.
DEPOT_WINDOWS=5832671
DEPOT_MACOS=""
# Linux (and Steam Deck, native, Vulkan): a depot set to OS "Linux + SteamOS". Empty = skip.
DEPOT_LINUX=5832672

# Steam Playtest (a separate app with its own App ID and depot: Steamworks -> the game's
# "Associated Packages & DLC" -> its Playtest -> SteamPipe -> Depots). When both are set,
# every release uploads the same Windows build to the Playtest too.
PLAYTEST_APP_ID=""
PLAYTEST_DEPOT=""

# The branch a new build goes live on. "" = upload only: one branch (default), and you set
# each build live in Steamworks (SteamPipe -> Builds), since SteamCMD can't set the default
# branch live; Valve only allows that on the website. A beta branch name here (e.g.
# "testers") makes uploads go live by themselves, but testers must opt into it once.
BRANCH=""

# Tools: SteamCMD from the Steamworks SDK, and the Godot editor (Mac, or Windows in Git Bash).
if [[ "$(uname -s)" == MINGW* || "$(uname -s)" == MSYS* ]]; then
	STEAMCMD="$HOME/Downloads/steamworks/sdk/tools/ContentBuilder/builder/steamcmd.exe"
	GODOT="$HOME/Desktop/Projects/Godot_v4.7-stable_win64_console.exe"
else
	STEAMCMD="$HOME/Downloads/sdk/tools/ContentBuilder/builder_osx/steamcmd.sh"
	GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
fi

# In-game "Send feedback" (Feedback.gd): a Discord webhook for a private channel
# (Discord: Edit Channel -> Integrations -> Webhooks -> New Webhook -> Copy URL).
# Stamped into each build; "" = the button says feedback isn't set up.
# Don't paste the address here (this file is in git, and anyone with it can post
# to the channel): put FEEDBACK_WEBHOOK="https://..." in tools/steam/config.local.sh,
# which git ignores and which is read last, so it overrides anything above.
# It travels between machines encrypted (tools/steam/secrets.enc, tools/secrets.sh):
# after changing it, run `tools/secrets.sh lock` and commit secrets.enc.
FEEDBACK_WEBHOOK=""

STEAM_DIR="$(dirname "${BASH_SOURCE[0]}")"
LOCAL_CONFIG="$STEAM_DIR/config.local.sh"
# A fresh pull has only the encrypted copy: unlock it if this machine has the key.
if [[ ! -f "$LOCAL_CONFIG" && -f "$STEAM_DIR/secrets.enc" ]]; then
	bash "$STEAM_DIR/../secrets.sh" unlock >&2 || echo "config: no secrets key here, so builds won't have the feedback webhook (tools/secrets.sh key <key>)" >&2
fi
if [[ -f "$LOCAL_CONFIG" ]]; then source "$LOCAL_CONFIG"; fi
