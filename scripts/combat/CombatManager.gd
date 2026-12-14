class_name CombatManager
extends RefCounted
## The round state machine (Combat Slice §4.1) and win/lose check. Owns one
## seeded RNG for the whole fight so tests and bug repros are deterministic.
## Pure/headless: no scene tree dependency, so it's fully unit-testable
## (tests/TestCombatManager.gd) and the UI layer is just a thin wrapper
## around this + its signals.
##
## Everything a card or part can do is resolved here and in CardResolver
## (rules from data/component_rules.json): card costs after Coolant / Jam /
## Overclock Shunt, parts that can't act (Disabled / Frozen / Offline),
## hit chances, multi-target hits, repeating attacks,
## primed protocols (see the Protocols section), and the passives that fire
## on turns, hits and destruction.
##
## The fight's state lives here; its rules are split into static helpers
## that take this manager: CombatAttack (the hit pipeline and attack
## modifiers), CombatProtocols (the player's protocols), CombatEnemyTurn
## (the enemies' actions and protocols) and CombatHeat (overheat and
## venting). The underscored state below is shared with them.

enum Phase { PLAYER_TURN, ENEMY_TURN, GAME_OVER }
enum Result { NONE, WIN, LOSE }

signal component_damaged(mech: MechData, component: ComponentData, amount: int)
signal component_destroyed(mech: MechData, component: ComponentData)
signal card_played(mech: MechData, card: CardData)
signal overheated(mech: MechData, backlash: int)
signal turn_changed(phase: Phase, turn_number: int)
signal enemy_action(log_entry: Dictionary)
signal game_over(result: Result)
signal enemy_turn_started()
## One hit of an attack card landed (or was fully blocked: damage 0).
signal hit_landed(mech: MechData, component: ComponentData, damage: int)
## One hit didn't fire (a hit-chance card, e.g. Rapid Fire's later hits).
signal hit_missed(mech: MechData, component: ComponentData)
## A component's passive just did something (Capacitor Bank charged,
## Redirect Spike took a hit, Insulated Core cut incoming stacks).
signal passive_triggered(mech: MechData, component: ComponentData)
## The cards in hand changed (Intercept's copy added or used up).
signal hand_changed()
## A protocol was primed or used up.
signal primed_changed()
## A boss fell to half HP and changed how it fights.
signal boss_phase_changed(mech: MechData)
## An enemy's Standby set its next attack aside for its next turn.
signal enemy_set_aside(mech: MechData, card: CardData)
## A card's chance-based effect didn't happen (its status roll failed).
signal chance_failed(mech: MechData, component: ComponentData)
## A mech used the Vent action: its heat just dispersed at the flat share.
signal mech_vented(mech: MechData, amount: int)
## An enemy left the fight: no part could give it a card again (a kill).
signal enemy_retreated(mech: MechData)
## The Operator analyzed this turn's weak points (`analyzed`).
signal analyzed_changed()

## Enemies that started the fight with cards: only they can run out and
## retreat (a part with no cards at all, like a test dummy, stays).
var _armed: Array = []
## Enemies that started the fight with a card that can hurt the player: with
## enemy_ai.retreat_when_harmless, they retreat once no such card is left.
var _threats: Array = []
## A line about what an enemy is up to (its opener, a charge fizzling, a lost part), for the combat log.
signal ai_note(mech: MechData, text: String)

const PROTOCOLS_PRIMED := ["lock_on", "split_feed", "catalyze", "reroute", "standby", "overdrive", "bleed_off",
	"discount", "fan_out", "siphon", "pierce", "chain", "knockback", "double_hits", "execute", "max_roll",
	"invert", "last_stand", "vent_on_hit", "fortify", "recall", "grant", "defer_heat"]
## Statuses Reroute can swap to (enemy-applied ones).
## Reroute's choices (Logan, 2026-10-15: not Disabled any more).
const REROUTE_OPTIONS := ["shock", "acid", "burn", "freeze", "jam", "smoke"]

var player_mech: MechData
var enemies: Array[MechData] = []
var rng: RandomNumberGenerator
var phase: Phase = Phase.PLAYER_TURN
var turn_number: int = 1
var result: Result = Result.NONE
## true: end_player_turn() resolves the whole enemy turn at once (tests).
## false: it stops after enemy_turn_started and the caller steps through it.
var auto_resolve_enemy_turn: bool = true

## Each living enemy's cards for its next turn, chosen when the player's
## turn starts (MechData -> [{component, card}]). Shown as intent.
var enemy_plans: Dictionary = {}
## Enemy AI memory: the player part each enemy last attacked (MechData -> ComponentData).
var ai_memory: Dictionary = {}
## Enemies' primed protocols (MechData -> [{type, card, component}]), their
## last attack this turn (for Replay) and an attack set aside by Standby
## ({card, component, target}), and whether a Standby waits for its next attack.
var enemy_primed: Dictionary = {}
var enemy_last: Dictionary = {}
var enemy_standby: Dictionary = {}
var _enemy_standby_pending: Dictionary = {}

## Protocols primed and waiting for the next card they apply to:
## [{"type", "card", "component", "status" (Reroute)}].
var primed: Array = []
## One-use cards added to the hand (Intercept).
var bonus_cards: Array[CardData] = []
## A card set aside by Standby: {card, target_mech, target}, played at the
## start of the next player turn for 0 heat.
var standby: Dictionary = {}
## Cards Recall plays again at the start of the next turn ({card, target_mech, target}).
var recalled: Array = []
## Attacks repeating on later turns (Spillage): [{card, attacker_mech,
## attacker_component, defender_mech, target, turns_left}].
var repeats: Array = []

## Single-use cards (Decided, Logan 2026-09-30): every card can be played
## once per turn, by the player and enemies alike, and comes back when the
## next round starts (the player's turn). Nothing more, nothing less.
## CardData -> true. Intercept's copies are one-use and leave the hand instead.
var spent: Dictionary = {}
## Mechs that took the Vent action this turn (MechData -> true): their next
## heat dispersal vents heat.vent_action_share of their heat instead of the ratio.
var venting: Dictionary = {}

var _enemy_idx: int = 0
var _enemy_step: int = 0
var _in_flight: Dictionary = {} # the step next_enemy_action returned, until it resolves
## The attack card currently resolving hit by hit (see begin_attack), or {}.
var _attack: Dictionary = {}

## Per player turn: cards and attack cards played, the last card played
## (Replay), and heat vented by cards waiting to boost an attack (Recycling Loops).
var _cards_this_turn: int = 0
var _attacks_this_turn: int = 0
var _last_played: Dictionary = {}
var _recycle_bonus: int = 0

## This fight's counters for the debrief (RunData merges them into the run's).
var stats := RunStats.new()
var _turn_damage: int = 0
var _player_parts_at_start: int = 0

## Per fight / per turn state for Claude's parts (Phase 10): who has dodged
## this round (Blink Drive), a free next card (Neural Link), how often each
## card was played (Resonance Blade), enemies' attacks this turn.
var _dodged: Dictionary = {}
var _refund_next: bool = false
var _card_plays: Dictionary = {}
var _enemy_attacks: Dictionary = {}
## Card pass (Notion: Dynamic Turn Rework, Phase 5). Guards a self card put
## up until its side's next turn: mech -> [{type, component, ...}]
## (CombatAttack.self_rules). Enemy parts turned by Yank Aim this round
## (their attacks hit their own mech). Player parts that attacked this
## turn, which enemy cards read as "attacking". Drive: no more cards.
var guards: Dictionary = {}
var turned: Dictionary = {}
var player_attackers: Dictionary = {}
var _last_card: bool = false
## Batch: Heat the player pays at the start of their next turn. Loaded
## Dice: the player's next attack rolls min.
var deferred_heat: int = 0
## Phase 6 enemy AI (EnemyAI): this turn's theme per enemy, its committed
## two-turn rhythm ({r, i, sig}), charged attacks waiting to fire as its
## next turn starts ({card, component}), lost-part notes already given,
## and the share of max Heat the player ended their last turn at.
var enemy_theme: Dictionary = {}
var enemy_rhythm: Dictionary = {}
var enemy_charged: Dictionary = {}
var enemy_lost_seen: Dictionary = {}
var player_heat_last: float = 0.0
var _min_roll_next: bool = false
## Heat banking (balance.json heat.bank): what the player's last turn saved,
## waiting to become player_mech.banked_heat as their next turn starts.
var _bank_next: int = 0
## Analyzed parts (balance.json analysis): this turn's one weak point among
## the regular / elite enemies (MechData -> ComponentData), with its own RNG so
## the rest of the fight rolls the same with it on or off. In co-op each pilot
## has their own (Logan, 2026-12-11).
var analyzed: Dictionary = {}
var analysis_rng := RandomNumberGenerator.new()

# ---------- pilots (co-op, Phase 21) ----------
## A fight has 1 to 4 pilots (Frontlines Co-op). Each one's own turn state
## lives in a PilotSeat; the active seat's is swapped into the fields above
## (player_mech, primed, stats...), so every rule reads "the player" as the
## pilot acting, or the pilot an enemy is going after. Solo has one seat that
## never swaps. Public entry points put the seat back when they return; the
## seat left active between calls is `home` (whose screen this is).

class PilotSeat:
	var mech: MechData
	var primed: Array = []
	var bonus_cards: Array[CardData] = []
	var standby: Dictionary = {}
	var recalled: Array = []
	var cards_this_turn := 0
	var attacks_this_turn := 0
	var last_played: Dictionary = {}
	var recycle_bonus := 0
	var turn_damage := 0
	var parts_at_start := 0
	var refund_next := false
	var last_card := false
	var deferred_heat := 0
	var min_roll_next := false
	var bank_next := 0
	var heat_last := 0.0
	var stats := RunStats.new()
	var analyzed: Dictionary = {}
	var analysis_rng := RandomNumberGenerator.new()

var seats: Array[PilotSeat] = []
var _active: int = 0
## The pilot whose screen this is: the seat active between calls.
var home: int = 0
## Pilots that ended this player turn (seat -> true; co-op only).
var _ended: Dictionary = {}
## Which pilot each enemy goes after this round (MechData -> seat).
var enemy_target: Dictionary = {}
## Damage each pilot did to each enemy this round (MechData -> {seat: damage}):
## an enemy leans toward whoever hurt it most.
var _aggro: Dictionary = {}
## Parts carrying the analyzed mark now (the active pilot's).
var _flagged: Array = []
## A partner's part took a support card (the playing pilot's seat, the part's mech, the part).
signal support_played(seat: int, mech: MechData, component: ComponentData)
## Co-op reinforcements (CoopScaling): enemies waiting off screen. As a round
## starts (from round 2), they walk into slots whose enemy is down, or empty
## ones (a boss calling help); if every enemy on the field falls they come at
## once. The fight is won only once the reserve is empty too.
var reserve: Array[MechData] = []
var slots: int = 3
## Enemies that fell and gave up their slot (counted at the end).
var _fallen: Array[MechData] = []
## A reinforcement walked into slot `slot` (enemies[slot]).
signal reinforcement_arrived(mech: MechData, slot: int)

func _init(p_player: MechData, p_enemies: Array[MechData], seed_value: int = -1) -> void:
	player_mech = p_player
	enemies = p_enemies
	rng = RandomNumberGenerator.new()
	if seed_value >= 0:
		rng.seed = seed_value
		analysis_rng.seed = seed_value + 7919
	else:
		rng.randomize()
		analysis_rng.randomize()
	var s := PilotSeat.new()
	s.mech = p_player
	seats.append(s)

## Adds a co-op pilot (before start_combat). Returns their seat.
func add_pilot(mech: MechData) -> int:
	var s := PilotSeat.new()
	s.mech = mech
	s.analysis_rng.seed = analysis_rng.seed + 104729 * seats.size()
	seats.append(s)
	return seats.size() - 1

## Every pilot's mech, by seat.
func players() -> Array[MechData]:
	var out: Array[MechData] = []
	for s in seats:
		out.append(s.mech)
	return out

func pilot_count() -> int:
	return seats.size()

func coop() -> bool:
	return seats.size() > 1

## The seat flying `mech`, or -1 (an enemy).
func seat_of(mech: MechData) -> int:
	for i in range(seats.size()):
		if seats[i].mech == mech:
			return i
	return -1

func is_pilot(mech: MechData) -> bool:
	return seat_of(mech) >= 0

## The seat whose mech has `part`, or -1.
func seat_of_part(part: ComponentData) -> int:
	for i in range(seats.size()):
		if seats[i].mech.components.has(part):
			return i
	return -1

## The pilot acting now (or being attacked, on the enemy turn).
func active_seat() -> int:
	return _active

## A pilot's fight stats (RunData merges each pilot's into their own run stats).
func pilot_stats(seat: int) -> RunStats:
	return stats if seat == _active else seats[seat].stats

## Whose screen this is: queries (hand_cards, can_play, effective_cost...)
## answer for this pilot between calls.
func set_home(seat: int) -> void:
	home = clampi(seat, 0, seats.size() - 1)
	_use(home)

## Runs `f` with `seat` active (a screen reading a partner's hand), then puts the seat back.
func as_pilot(seat: int, f: Callable):
	var was := _active
	_use(seat)
	var out = f.call()
	_use(was)
	return out

## Whether this pilot has ended their turn (or is downed).
func pilot_done(seat: int) -> bool:
	return _ended.has(seat) or seats[seat].mech.is_defeated()

## Swaps `seat`'s turn state in.
func _use(seat: int) -> void:
	if seat == _active or seat < 0 or seat >= seats.size():
		return
	_store(seats[_active])
	_active = seat
	_load(seats[seat])
	_mark_analyzed()

func _store(s: PilotSeat) -> void:
	s.primed = primed; s.bonus_cards = bonus_cards; s.standby = standby; s.recalled = recalled
	s.cards_this_turn = _cards_this_turn; s.attacks_this_turn = _attacks_this_turn
	s.last_played = _last_played; s.recycle_bonus = _recycle_bonus; s.turn_damage = _turn_damage
	s.parts_at_start = _player_parts_at_start; s.refund_next = _refund_next; s.last_card = _last_card
	s.deferred_heat = deferred_heat; s.min_roll_next = _min_roll_next; s.bank_next = _bank_next
	s.heat_last = player_heat_last; s.stats = stats; s.analyzed = analyzed; s.analysis_rng = analysis_rng

func _load(s: PilotSeat) -> void:
	player_mech = s.mech
	primed = s.primed; bonus_cards = s.bonus_cards; standby = s.standby; recalled = s.recalled
	_cards_this_turn = s.cards_this_turn; _attacks_this_turn = s.attacks_this_turn
	_last_played = s.last_played; _recycle_bonus = s.recycle_bonus; _turn_damage = s.turn_damage
	_player_parts_at_start = s.parts_at_start; _refund_next = s.refund_next; _last_card = s.last_card
	deferred_heat = s.deferred_heat; _min_roll_next = s.min_roll_next; _bank_next = s.bank_next
	player_heat_last = s.heat_last; stats = s.stats; analyzed = s.analyzed; analysis_rng = s.analysis_rng

## The analyzed mark (×1.5, CardResolver) sits on the active pilot's parts only.
func _mark_analyzed() -> void:
	for c in _flagged:
		(c as ComponentData).analyzed = false
	_flagged = analyzed.values()
	for c in _flagged:
		(c as ComponentData).analyzed = true

## The seat the pending attack belongs to: its pilot, or the pilot it's aimed at.
func attack_seat() -> int:
	return _attack_seat()

func _attack_seat() -> int:
	if _attack.has("attacker_mech"):
		var s := seat_of(_attack["attacker_mech"])
		if s >= 0:
			return s
		s = seat_of(_attack["defender_mech"])
		if s >= 0:
			return s
	return _active

## Turns to the pilot `w` is going after (another living one if theirs is down).
func _focus_enemy(w: MechData) -> void:
	var s: int = enemy_target.get(w, 0)
	if seats[s].mech.is_defeated():
		for i in range(seats.size()):
			if not seats[i].mech.is_defeated():
				s = i
				enemy_target[w] = i
				break
	_use(s)

## Each living enemy picks the pilot it goes after this round: one at random,
## weighted toward whoever hurt it most last round. A lone pilot draws no RNG.
func _pick_targets() -> void:
	var living: Array = []
	for i in range(seats.size()):
		if not seats[i].mech.is_defeated():
			living.append(i)
	for w in enemies:
		if living.size() <= 1:
			enemy_target[w] = living[0] if not living.is_empty() else 0
			continue
		var hurt: Dictionary = _aggro.get(w, {})
		var weights: Array = living.map(func(i): return 1.0 + float(hurt.get(i, 0)) / 10.0)
		var total := 0.0
		for x in weights:
			total += x
		var roll := rng.randf() * total
		var pick: int = living[-1]
		for k in range(living.size()):
			roll -= weights[k]
			if roll <= 0.0:
				pick = living[k]
				break
		enemy_target[w] = pick
	_aggro.clear()

## A pilot's hit on an enemy (CombatAttack._count_hit).
func _note_aggro(enemy: MechData, dealt: int) -> void:
	if not coop() or dealt <= 0:
		return
	var d: Dictionary = _aggro.get(enemy, {})
	d[_active] = int(d.get(_active, 0)) + dealt
	_aggro[enemy] = d

func start_combat() -> void:
	var was := _active
	for i in range(seats.size()):
		_use(i)
		_player_parts_at_start = player_mech.non_destroyed_components().size()
		_bank_next = 0
		player_mech.banked_heat = 0
	_use(0)
	_armed = enemies.filter(func(w): return w.has_cards_left())
	_threats = enemies.filter(func(w): return w.has_threat_left())
	spent.clear()
	venting.clear()
	for m in players() + enemies + reserve:
		for c in m.components:
			c.set_meta("save_used", 0) # Reinforced Bulkhead: saves used this fight
	turn_number = 1
	result = Result.NONE
	phase = Phase.PLAYER_TURN
	_pick_targets()
	EnemyAI.apply_openers(self)
	_start_player_turn()
	_use(was)

## Whether the active pilot can act now (in co-op: not ended, not downed).
func is_player_turn() -> bool:
	return turn_open() and _attack.is_empty()

## Co-op: the active pilot's turn is still theirs, though another pilot's
## attack may be playing out (they can aim and send a card meanwhile; the
## host runs it once that attack is done). Solo: is_player_turn().
func turn_open() -> bool:
	if not coop():
		return phase == Phase.PLAYER_TURN and result == Result.NONE and _attack.is_empty()
	return phase == Phase.PLAYER_TURN and result == Result.NONE and not pilot_done(_active)

func has_pending_attack() -> bool:
	return not _attack.is_empty()

func is_game_over() -> bool:
	return phase == Phase.GAME_OVER

## The part the pending attack is aimed at ({"mech", "comp"}), or {}.
## The targeting preview: what `card` would do to `target` now (CombatAttack.preview).
func preview_attack(card: CardData, defender: MechData, target: ComponentData) -> Dictionary:
	return CombatAttack.preview(self, card, defender, target)

## The disrupt preview: what `card` would change in `defender`'s shown turn,
## one mark per upcoming_enemy_actions entry (CombatAttack.preview_plan).
func preview_plan(card: CardData, defender: MechData, target: ComponentData) -> Array[String]:
	return CombatAttack.preview_plan(self, card, defender, target)

## The card whose hits are resolving (a Salvo moves on card by card), or null.
func pending_card() -> CardData:
	return _attack.get("card", null)

## The part whose card is resolving (for its hit sound), or null.
func pending_attacker_component() -> ComponentData:
	return _attack.get("attacker_component", null)

## The mech whose card is resolving (for its attack animation), or null.
func pending_attacker_mech() -> MechData:
	return _attack.get("attacker_mech", null)

func pending_target() -> Dictionary:
	if not _attack.has("card"):
		return {}
	return {"mech": _attack["defender_mech"], "comp": _attack["target"]}

func living_enemies() -> Array[MechData]:
	return enemies.filter(func(m): return not m.is_defeated())

# ---------- commands ----------
## Every player decision can go through apply() as a plain dictionary that
## names things by id, so the UI, the sim, tests or (later) a co-op peer can
## drive a fight, and the same seed plus `command_log` replays it exactly:
##   {"type": "play", "card": "<part id>/<card id>", "target": [mech, "<part id>"], "options": {...}}
##   {"type": "vent"}
##   {"type": "end_turn"}
## `target` is for attack cards only (mech 0 is the player, 1.. the enemies
## in order); `options` for Reroute's pick ({"status"}). A play with
## "paced": true only begins its attack, and the caller steps it with
## next_hit() / finish_attack() (the UI paces hits that way); the log
## leaves "paced" out. Only commands that went through are logged.

## The player's accepted commands, in order.
var command_log: Array = []

## Runs one command. Returns what the call it maps to returns ({"ok", ...}).
## Co-op: "pilot" names the seat playing it (the active seat when left out;
## the log always names it).
## A self card's "options" can hold {"ally": seat, "part": "<part id>"} to
## play a support card on a partner's part.
func apply(cmd: Dictionary) -> Dictionary:
	var was := _active
	var seat := int(cmd.get("pilot", _active))
	if seat < 0 or seat >= seats.size():
		return {"ok": false, "reason": "no_pilot"}
	_use(seat)
	var res := _apply(cmd)
	_use(was)
	_enemies_if_all_done()
	return res

## Co-op: every pilot is done (the last to end their turn, or one downed
## mid-turn after the rest had ended: their own backlash) -> the enemies go.
## Without this a pilot going down last left everyone waiting on nobody.
func _enemies_if_all_done() -> void:
	if not coop() or phase != Phase.PLAYER_TURN or result != Result.NONE or not _attack.is_empty() or not _all_pilots_done():
		return
	var was := _active
	phase = Phase.ENEMY_TURN
	turn_changed.emit(phase, turn_number)
	_begin_enemy_turn()
	_use(was)

func _apply(cmd: Dictionary) -> Dictionary:
	var paced: bool = cmd.get("paced", false)
	var res := {}
	match str(cmd.get("type", "")):
		"play":
			var card := find_card(str(cmd.get("card", "")))
			if card == null:
				return {"ok": false, "reason": "no_card"}
			if card.is_attack():
				var t: Array = cmd.get("target", [])
				var mech := mech_at(int(t[0])) if t.size() == 2 else null
				var comp := mech.get_component(str(t[1])) if mech != null else null
				if comp == null:
					return {"ok": false, "reason": "no_target"}
				res = begin_attack(card, mech, comp)
				if res["ok"] and not paced and has_pending_attack():
					res = finish_attack()
			else:
				res = play_self_card(card, cmd.get("options", {}))
				if res["ok"] and res.get("started_attack", false) and not paced:
					res = finish_attack()
		"vent":
			res = {"ok": vent_action()}
		"end_turn":
			res = {"ok": is_player_turn()}
			end_player_turn()
		_:
			return {"ok": false, "reason": "unknown_command"}
	if res.get("ok", false):
		var entry := cmd.duplicate(true)
		entry.erase("paced")
		if coop():
			entry["pilot"] = _active
		command_log.append(entry)
	return res

## Plays a command log from the start (on a fresh fight with the same mechs
## and seed, after start_combat).
func replay(commands: Array) -> void:
	for cmd in commands:
		apply(cmd)

## A card's id in commands: "<part id>/<card id>".
static func card_key(card: CardData) -> String:
	return "%s/%s" % [card.owner_component_id, card.id]

## The card in the player's hand (spent or not) with that key, or null.
func find_card(key: String) -> CardData:
	for c in hand_cards(true):
		if card_key(c) == key:
			return c
	return null

## Mechs by index: 0 is the player, 1.. the enemies in order.
func mech_at(i: int) -> MechData:
	if i == 0:
		return player_mech
	return enemies[i - 1] if i >= 1 and i <= enemies.size() else null

func mech_index(mech: MechData) -> int:
	return 0 if mech == player_mech else enemies.find(mech) + 1

## A play command for `card` (at `target` on `mech` for an attack), by the
## active pilot (named in co-op).
func play_command(card: CardData, mech: MechData = null, target: ComponentData = null, options: Dictionary = {}) -> Dictionary:
	var cmd := {"type": "play", "card": card_key(card)}
	if mech != null and target != null:
		cmd["target"] = [mech_index(mech), target.id]
	if not options.is_empty():
		cmd["options"] = options
	if coop():
		cmd["pilot"] = _active
	return cmd

## A support play: `card` on `part` of the pilot in `ally`'s seat.
func support_command(card: CardData, ally: int, part: ComponentData) -> Dictionary:
	return play_command(card, null, null, {"ally": ally, "part": part.id})

# ---------- cards: cost, playability, the hand ----------

## The cards in the player's hand: every living part's cards not yet
## played this fight, plus one-use extras. `include_spent`: the spent ones
## too (the hand shows them greyed).
func hand_cards(include_spent: bool = false) -> Array[CardData]:
	var out: Array[CardData] = []
	for c in player_mech.all_playable_cards():
		if include_spent or not is_spent(c):
			out.append(c)
	for c in bonus_cards:
		out.append(c)
	return out

# ---------- single-use cards ----------

func is_spent(card: CardData) -> bool:
	return spent.has(card)

func _spend(card: CardData) -> void:
	if not card.one_use:
		spent[card] = true

## Returns a spent card to the hand (tests use it to play a card twice in
## one turn; no game rule does). Returns whether it was spent.
func reload(card: CardData) -> bool:
	if not spent.erase(card):
		return false
	hand_changed.emit()
	return true

## How many of `mech`'s cards (on living parts) are still unplayed this turn.
func cards_left(mech: MechData) -> int:
	return mech.all_playable_cards().filter(func(c): return not is_spent(c)).size()

## Whether every card `mech` has left standing has been played.
func out_of_cards(mech: MechData) -> bool:
	return cards_left(mech) == 0 and (mech != player_mech or bonus_cards.is_empty())

# ---------- heat banking ----------
## Logan, 2026-11-19: Heat left unspent at the end of a turn is saved
## (heat.bank_share of it, rounded down), up to heat.bank_max_share of the
## mech's max Heat, and raises next turn's max Heat by that much.

static func banking() -> bool:
	return bool(Balance.section("heat").get("bank", false))

## The most the player can have saved: bank_max_share of their max Heat
## (without what's saved now).
func bank_cap() -> int:
	if not banking():
		return 0
	var base := player_mech.heat_capacity() - player_mech.banked_heat
	return int(floor(base * Balance.get_num("heat", "bank_max_share", 0.5)))

## What ending the turn at `heat` (-1: the player's heat now) would save.
func bank_projection(heat: int = -1) -> int:
	if not banking():
		return 0
	if heat < 0:
		heat = player_mech.current_heat
	var unspent := maxi(0, player_mech.heat_capacity() - heat)
	return mini(bank_cap(), int(floor(unspent * Balance.get_num("heat", "bank_share", 1.0))))

# ---------- analyzed parts ----------

static func analysis_on() -> bool:
	return bool(Balance.section("analysis").get("enabled", false))

## As the player's turn starts, the Operator analyzes one part across all
## the living regular / elite enemies (Logan, 2026-11-19: one in all, so the
## player has to choose which mech to go after), not last turn's part while
## there's another. Bosses never have one.
func _analyze() -> void:
	var before: Array = analyzed.values()
	analyzed.clear()
	if not analysis_on():
		_mark_analyzed()
		return
	var pool: Array = [] # [mech, part]
	for w in enemies:
		if w.is_defeated() or w.tier == "boss":
			continue
		for part in w.non_destroyed_components():
			pool.append([w, part])
	if pool.size() > 1:
		pool = pool.filter(func(e): return not before.has(e[1]))
	if not pool.is_empty():
		var pick: Array = pool[analysis_rng.randi() % pool.size()]
		analyzed[pick[0]] = pick[1]
	_mark_analyzed()
	analyzed_changed.emit()

## Clears every pilot's analyzed marks (the fight is over).
func _clear_analysis() -> void:
	analyzed.clear()
	for s in seats:
		s.analyzed.clear()
	_mark_analyzed()

# ---------- the Vent action ----------
## Proposed default (the vent itself is Decided; its details are the open
## "enemy vent details" item): Vent takes the whole turn. It's only
## allowed before any card this turn, ends the turn, and the mech's next
## dispersal vents a flat share of its heat (as if it were at max).

func can_vent() -> bool:
	return is_player_turn() and _cards_this_turn == 0 and player_mech.current_heat > 0

## The player's Vent action. Returns whether it happened.
func vent_action() -> bool:
	if not can_vent():
		return false
	venting[player_mech] = true
	stats.add("vents")
	end_player_turn()
	return true

## Whether this enemy's plan for its coming turn is to vent.
func enemy_venting(mech: MechData) -> bool:
	return venting.has(mech) and not mech.is_defeated()

## What `card` costs to play right now: Coolant −1 and Jam +1 while the part
## holds them, Overclock Shunt −1 on the first card of the turn. Discounts
## never take a positive cost below 0, and don't touch venting cards.
func effective_cost(card: CardData, mech: MechData = null) -> int:
	if mech == null:
		mech = player_mech
	var comp := mech.get_component(card.owner_component_id)
	var cost := card.heat_cost
	if comp == null or card.heat_cost <= 0:
		return cost
	if comp.status_stacks("jam") > 0:
		cost += 1
	if comp.status_stacks("coolant") > 0:
		cost -= 1
	if mech == player_mech and _cards_this_turn == 0:
		for s in mech.living_passives(ComponentData.PASSIVE_FIRST_CARD_DISCOUNT):
			cost -= int(s.passive.get("amount", 0))
	for pa in mech.living_passives("linked_cost_down"):
		if Links.linked(mech, pa).has(comp):
			cost -= int(pa.passive.get("amount", 1))
	if mech == player_mech and card.protocol() == "":
		for p in primed:
			if p["type"] == "discount":
				# Last Stand: only while the mech is at or below that share of its HP.
				var below: float = float(p["card"].rule.get("if_below", 1.0))
				if below >= 1.0 or float(mech.current_hp()) <= mech.max_hp() * below:
					cost -= int(p["card"].rule.get("amount", 2))
		if _refund_next:
			cost = 0
	elif mech != player_mech and card.protocol() == "":
		cost -= CombatEnemyTurn.primed_discount(self, mech)
	return maxi(cost, 0)

## Whether playing `card` now would overheat the player at once (a live
## heat check, and no Overheat Fuse to take it). An end-of-turn checker
## (Redline) overheats on End Turn instead: end_turn_overheats().
func would_overheat(card: CardData) -> bool:
	if player_mech.heat_check_timing == MechData.HEAT_CHECK_END_OF_TURN:
		return false
	return HeatRules.is_overheated(player_mech.current_heat + effective_cost(card), player_mech.heat_capacity()) \
		and player_mech.living_passives("overheat_fuse").is_empty()

## Whether ending the turn now overheats the player (end-of-turn checkers).
func end_turn_overheats() -> bool:
	return player_mech.heat_check_timing == MechData.HEAT_CHECK_END_OF_TURN \
		and HeatRules.is_overheated(player_mech.current_heat, player_mech.heat_capacity()) \
		and player_mech.living_passives("overheat_fuse").is_empty()

## Whether an overheat now could lose the fight: its backlash (spread one
## point at a time over random parts) is at least the HP left on the
## player's hardpoints.
func overheat_could_kill() -> bool:
	var left := 0
	for c in player_mech.non_destroyed_components():
		if c.category == ComponentData.CATEGORY_HARDPOINT:
			left += c.current_hp
	return HeatRules.backlash_for(player_mech) >= left

## Whether the player can play `card` now (its part standing and usable).
## `while_busy` (co-op): another pilot's attack still playing out doesn't count.
func can_play(card: CardData, while_busy: bool = false) -> bool:
	if not (turn_open() if while_busy else is_player_turn()):
		return false
	var comp := player_mech.get_component(card.owner_component_id)
	return comp != null and comp.is_usable() and not is_spent(card) and not _last_card

## Heat change for playing a card: its cost, unless Bleed Off is primed
## (then a linked part pays it in HP). Negative costs vent, floored at 0
## heat; venting feeds Recycling Loops. Returns the heat actually added.
func _pay_heat(mech: MechData, card: CardData, cost: int, allow_bleed: bool) -> int:
	# Bleed Off waits (isn't used up) while nothing is linked to pay.
	if allow_bleed and cost > 0 and primed.any(func(p): return p["type"] == "bleed_off" and not Links.linked(mech, p["component"]).is_empty()):
		var bleed := CombatProtocols.take_primed(self, "bleed_off", card)
		if not bleed.is_empty():
			var bus: ComponentData = bleed["component"]
			var linked := Links.linked(mech, bus)
			if not linked.is_empty():
				var payer: ComponentData = linked[0]
				var r := CardResolver.deal_damage(mech, payer, cost)
				stats.add("damage_taken", int(r["applied"]))
				hit_landed.emit(mech, payer, int(r["applied"]))
				CombatAttack.emit_destroyed_if(self, mech, payer)
				return 0
	var before := mech.current_heat
	mech.current_heat = maxi(0, mech.current_heat + cost)
	var vented := before - mech.current_heat
	if vented > 0 and mech == player_mech and not mech.living_passives(ComponentData.PASSIVE_RECYCLE_VENT).is_empty():
		_recycle_bonus += vented
		passive_triggered.emit(mech, mech.living_passives(ComponentData.PASSIVE_RECYCLE_VENT)[0])
	return mech.current_heat - before

## After a part is used: Coolant/Jam lose a stack.
func _after_use(comp: ComponentData) -> void:
	for s in ["coolant", "jam"]:
		if comp.status_stacks(s) > 0:
			comp.remove_status(s, 1)

# ---------- player attacks ----------

## Plays an attack card from the player's hand at one enemy component,
## all at once. Combat Slice §4.4: precise targeting only, all hits/damage/
## statuses go to this one component.
func play_attack_card(card: CardData, target_mech: MechData, target_component: ComponentData) -> Dictionary:
	var begun := begin_attack(card, target_mech, target_component)
	if not begun["ok"] or not has_pending_attack():
		return begun
	return finish_attack()

## Step-wise play_attack_card, so the UI can pace the hits: begin_attack()
## pays the heat, next_hit() resolves one hit at a time, finish_attack()
## applies the card's statuses and runs the after-card checks (overheat,
## win/lose). Resolves exactly like play_attack_card, same RNG order.
## Returns {"ok", "reason"?, "no_attack"?: true when nothing is left to
## step through (Standby set it aside, Intercept took a copy)}.
func begin_attack(card: CardData, target_mech: MechData, target_component: ComponentData) -> Dictionary:
	if not is_player_turn():
		return {"ok": false, "reason": "not_player_turn"}
	if target_component == null or target_component.destroyed:
		return {"ok": false, "reason": "target_destroyed"}
	var attacker_component := player_mech.get_component(card.owner_component_id)
	if attacker_component == null or attacker_component.destroyed:
		return {"ok": false, "reason": "source_destroyed"}
	if not attacker_component.is_usable():
		return {"ok": false, "reason": "source_unusable"}
	if is_spent(card):
		return {"ok": false, "reason": "spent"}
	if _last_card:
		return {"ok": false, "reason": "last_card"}
	if card.rule.get("no_hardpoints", false) and target_component.category == ComponentData.CATEGORY_HARDPOINT:
		return {"ok": false, "reason": "no_hardpoints"}

	match card.protocol():
		"intercept":
			return CombatProtocols.play_intercept(self, card, attacker_component, target_mech)
		"salvo":
			return CombatProtocols.play_salvo(self, card, attacker_component, target_mech, target_component)
	if CombatProtocols.set_aside_for_standby(self, card, target_mech, target_component):
		return {"ok": true, "no_attack": true}

	var cost := effective_cost(card)
	cost = CombatProtocols.defer_heat(self, card, cost)
	_pay_heat(player_mech, card, cost, true)
	CombatProtocols.used_cost_mods(self, card)
	_count_card(card, cost)
	_note_played(card, attacker_component, target_mech, target_component)
	CombatProtocols.any_card_protocols(self, card, cost, target_mech, target_component)
	if card.hits > 0:
		player_attackers[attacker_component] = true
	if card.rule.get("last_card", false):
		_last_card = true
	var played := CombatProtocols.player_granted(self, card)
	CombatAttack.start(self, played, player_mech, attacker_component, target_mech, target_component, CombatProtocols.player_mods(self, played))
	_after_use(attacker_component)
	card_played.emit(player_mech, card)
	return {"ok": true}

## Resolves the pending attack's next hit (CombatAttack.next_hit). Empty
## once every hit is done, or once the target is destroyed.
func next_hit() -> Dictionary:
	var was := _active
	_use(_attack_seat())
	var out := CombatAttack.next_hit(self)
	_use(was)
	return out

## Finishes the pending attack (resolving any hits not yet stepped through).
## Player attacks return like play_attack_card; enemy attacks return the
## enemy_action log entry.
func finish_attack() -> Dictionary:
	var was := _active
	_use(_attack_seat())
	var out := _finish_attack()
	_use(was)
	_enemies_if_all_done()
	return out

func _finish_attack() -> Dictionary:
	if _attack.has("card"):
		while not next_hit().is_empty():
			pass
	if not _attack.has("card"):
		_attack = {}
		# A Salvo that ran out of targets (it destroyed the last enemy with
		# hardpoints still to fire): the fight may be won, or the heat over.
		if phase == Phase.PLAYER_TURN and result == Result.NONE:
			var over := CombatHeat.check_player_overheat(self)
			_check_game_over()
			return {"ok": true, "result": {"total_damage": 0, "hits_landed": 0, "target_destroyed": true}, "overheated": over}
		return {}
	var a := _attack
	_attack = {}
	var card: CardData = a["card"]
	var target: ComponentData = a["target"]
	CombatAttack.finish_statuses(self, a)
	var res := {"total_damage": a["total"], "hits_landed": a["hits_landed"], "target_destroyed": target.destroyed}

	if not is_pilot(a["attacker_mech"]):
		_in_flight = {}
		var entry := {
			"mech": a["attacker_mech"], "component": a["attacker_component"].id, "card": card.id,
			"target": target.id, "damage": a["total"], "target_destroyed": target.destroyed,
			"protocol": card.protocol(), "defender": a["defender_mech"],
		}
		enemy_action.emit(entry)
		if target.destroyed:
			component_destroyed.emit(a["defender_mech"], target) # Yank Aim can turn it on its own mech
		return entry

	if card.one_use:
		_use_up(card)
	_repair_enemy_plans()
	component_damaged.emit(a["defender_mech"], target, res["total_damage"])
	if target.destroyed:
		component_destroyed.emit(a["defender_mech"], target)
	if CombatHeat.check_player_overheat(self):
		return {"ok": true, "result": res, "overheated": true}
	_check_game_over()
	return {"ok": true, "result": res, "overheated": false}

## Plays a self card (Extension, Spike Setup, a protocol, Self Splash...).
## `options`: {"status": ...} for Reroute's pick. Returns {"ok", "overheated",
## "started_attack": true when a Replay began an attack to step through}.
func play_self_card(card: CardData, options: Dictionary = {}) -> Dictionary:
	if not is_player_turn():
		return {"ok": false, "reason": "not_player_turn"}
	var owner_component := player_mech.get_component(card.owner_component_id)
	if owner_component == null or owner_component.destroyed:
		return {"ok": false, "reason": "source_destroyed"}
	if not owner_component.is_usable():
		return {"ok": false, "reason": "source_unusable"}
	if is_spent(card):
		return {"ok": false, "reason": "spent"}
	if _last_card:
		return {"ok": false, "reason": "last_card"}
	if options.has("ally"):
		return _play_support(card, owner_component, options)
	var proto := card.protocol()
	if proto == "replay":
		return CombatProtocols.play_replay(self, card, owner_component)
	if proto == "steal":
		return CombatProtocols.play_steal(self, card, owner_component)
	if proto == "clear_enemy":
		return CombatProtocols.play_clear_enemy(self, card, owner_component)
	if proto == "" and CombatProtocols.set_aside_for_standby(self, card, null, null):
		return {"ok": true, "overheated": false}

	var cost := effective_cost(card)
	if proto == "":
		cost = CombatProtocols.defer_heat(self, card, cost)
	_pay_heat(player_mech, card, cost, proto == "")
	CombatProtocols.used_cost_mods(self, card)
	_count_card(card, cost)
	if PROTOCOLS_PRIMED.has(proto):
		CombatProtocols.prime(self, proto, card, owner_component, options)
	else:
		CombatProtocols.any_card_protocols(self, card, cost, null, null)
		var played := CombatProtocols.player_granted(self, card)
		var mods := CombatProtocols.player_mods(self, played)
		CardResolver.resolve_self_card(played, player_mech, owner_component, mods)
		CombatAttack.self_rules(self, played, player_mech, owner_component)
		if card.rule.get("self_damage", false):
			var dmg := CardResolver.roll_damage(card, rng)
			var r := CardResolver.deal_damage(player_mech, owner_component, dmg)
			stats.add("damage_taken", int(r["applied"]))
			hit_landed.emit(player_mech, owner_component, int(r["applied"]))
			CombatAttack.emit_destroyed_if(self, player_mech, owner_component)
		_note_played(card, owner_component, null, null)
	_after_use(owner_component)
	_repair_enemy_plans()
	card_played.emit(player_mech, card)

	if _check_game_over():
		return {"ok": true, "overheated": false}
	if CombatHeat.check_player_overheat(self):
		return {"ok": true, "overheated": true}
	return {"ok": true, "overheated": false}

## Whether `card` can go on a partner's part now (co-op, a support card, a
## living partner other than the active pilot).
func can_support(card: CardData, ally: int = -1) -> bool:
	if not coop() or not card.can_support() or not can_play(card):
		return false
	if ally < 0:
		for i in range(seats.size()):
			if i != _active and not seats[i].mech.is_defeated():
				return true
		return false
	return ally != _active and ally < seats.size() and not seats[ally].mech.is_defeated()

## Plays a support card on a partner's part (Logan, 2026-12-11): its
## support statuses, heal and cleanse go to that part (Deflect / Absorb to
## the partner's mech); its costs on its own part stay home. Protocol mods
## (Catalyze) and heat are as for any self card.
func _play_support(card: CardData, owner_component: ComponentData, options: Dictionary) -> Dictionary:
	var ally := int(options.get("ally", -1))
	if not can_support(card, ally):
		return {"ok": false, "reason": "no_support"}
	var ally_mech: MechData = seats[ally].mech
	var part := ally_mech.get_component(str(options.get("part", "")))
	if part == null or part.destroyed:
		return {"ok": false, "reason": "no_target"}
	var cost := CombatProtocols.defer_heat(self, card, effective_cost(card))
	_pay_heat(player_mech, card, cost, true)
	CombatProtocols.used_cost_mods(self, card)
	_count_card(card, cost)
	CombatProtocols.any_card_protocols(self, card, cost, null, null)
	var played := CombatProtocols.player_granted(self, card)
	var mods := CombatProtocols.player_mods(self, played)
	for s in CardResolver.statuses_with_mods(played, mods):
		if CardData.is_support_status(s):
			if CardResolver.MECH_STATUSES.has(s.status):
				ally_mech.add_mech_status(s.status, s.stacks)
			else:
				CardResolver.add_status_to(ally_mech, part, s.status, s.stacks, false)
		else:
			CardResolver.apply_card_status(s, player_mech, owner_component, null, null)
	if int(played.rule.get("heal_lowest", 0)) > 0:
		stats.add("damage_healed", part.heal(int(played.rule["heal_lowest"])))
	if played.rule.has("cleanse"):
		CardResolver.cleanse(ally_mech, played.rule["cleanse"])
	var heavy: Dictionary = played.rule.get("if_heavy_incoming", {})
	if not heavy.is_empty() and CombatAttack.heavy_incoming(self):
		if CardResolver.MECH_STATUSES.has(str(heavy["status"])):
			ally_mech.add_mech_status(str(heavy["status"]), int(heavy.get("stacks", 0)))
		else:
			CardResolver.add_status_to(ally_mech, part, str(heavy["status"]), int(heavy.get("stacks", 0)), false)
	stats.add("support_played")
	_note_played(card, owner_component, null, null)
	_after_use(owner_component)
	_repair_enemy_plans()
	card_played.emit(player_mech, card)
	support_played.emit(_active, ally_mech, part)
	if _check_game_over():
		return {"ok": true, "overheated": false}
	return {"ok": true, "overheated": CombatHeat.check_player_overheat(self)}

func is_primed(type: String) -> bool:
	return CombatProtocols.is_primed(self, type)

func _use_up(card: CardData) -> void:
	bonus_cards.erase(card)
	hand_changed.emit()

func _note_played(card: CardData, _comp: ComponentData, target_mech: MechData, target: ComponentData) -> void:
	if card.protocol() == "":
		_last_played = {"card": card, "target_mech": target_mech, "target": target}

# ---------- turns ----------

## End Turn button (or the forced end from an overheat). Runs round
## structure steps 3-6 then loops back into step 1 for the next player turn.
## In co-op it ends the active pilot's turn; the enemies go once every
## living pilot has ended theirs (Logan, 2026-12-11: turns taken together).
func end_player_turn() -> void:
	if phase != Phase.PLAYER_TURN or result != Result.NONE or not _attack.is_empty():
		return
	if coop():
		if _ended.has(_active):
			return
		_ended[_active] = true
		if not _end_pilot_heat_check():
			return
		_end_pilot_vent()
		if not _all_pilots_done():
			return
		var was := _active
		phase = Phase.ENEMY_TURN
		turn_changed.emit(phase, turn_number)
		_begin_enemy_turn()
		_use(was)
		return

	if not _end_pilot_heat_check():
		return
	phase = Phase.ENEMY_TURN
	turn_changed.emit(phase, turn_number)
	_end_pilot_vent()
	_begin_enemy_turn()

func _all_pilots_done() -> bool:
	for i in range(seats.size()):
		if not pilot_done(i):
			return false
	return true

## The end of a pilot's turn, part 1: the end-of-turn heat check (Redline:
## over max now = backlash) and step 3's decay. False if the fight ended.
func _end_pilot_heat_check() -> bool:
	if player_mech.heat_check_timing == MechData.HEAT_CHECK_END_OF_TURN \
			and HeatRules.is_overheated(player_mech.current_heat, player_mech.heat_capacity()) \
			and not CombatHeat.burn_fuse(self, player_mech):
		CombatHeat.backlash(self, player_mech)
		if _check_game_over():
			return false
	CardResolver.decay_end_of_turn_statuses(player_mech)
	return true

## Part 2: what it ended on (for the AI and the bank), and step 4's dispersal.
func _end_pilot_vent() -> void:
	player_heat_last = float(player_mech.current_heat) / maxf(1.0, float(player_mech.heat_capacity()))
	_bank_next = bank_projection()
	stats.add("heat_banked", _bank_next)
	CombatHeat.vent(self, player_mech)
	_refund_next = false

## Step 4, the enemies' side, and step 5: each living Warden's turn starts
## (Absorb clears, Burn heats it, turn-start passives, repeating attacks),
## then they act in order.
func _begin_enemy_turn() -> void:
	for w in enemies:
		_dodged[w] = 0
		_enemy_attacks[w] = 0
		w.clear_mech_status("absorb")
		_drop_guards(w)
		if not w.is_defeated():
			_focus_enemy(w) # its passives aim at the pilot it's after
			CardResolver.apply_burn(w)
			_apply_turn_start_passives(w) # e.g. Capacitor Bank
	# An enemy that can never play a card again retreats as its turn starts
	# (Logan, 2026-10-13: it counts as a kill, bosses included); so does one
	# with nothing left that can hurt the player (enemy_ai.retreat_when_harmless,
	# 2026-11-25: a Picket that lost its rifle, all shields and no threat).
	var harmless_out := bool(Balance.section("enemy_ai").get("retreat_when_harmless", false))
	for w in enemies:
		var out_of_cards := _armed.has(w) and not w.has_cards_left()
		var harmless := harmless_out and _threats.has(w) and not w.has_threat_left()
		if not w.is_defeated() and (out_of_cards or harmless):
			w.retreated = true
			enemy_retreated.emit(w)
	_run_repeats(false)
	CombatEnemyTurn.run_standby(self)
	CombatEnemyTurn.run_charged(self)
	if _check_game_over():
		return

	# Step 5: Warden 1 -> 2 -> 3, each acting fully before the next.
	_enemy_idx = 0
	_enemy_step = 0
	_in_flight = {}
	enemy_turn_started.emit()
	if not auto_resolve_enemy_turn:
		return # the UI drives next_enemy_action / execute_enemy_action / finish_enemy_turn
	while true:
		var action := next_enemy_action()
		if action.is_empty():
			break
		execute_enemy_action(action)
	finish_enemy_turn()

## The next planned enemy action, with its target chosen now; empty when
## the enemy turn is over (CombatEnemyTurn.next_action).
## In co-op the action names the pilot it's aimed at ("pilot").
func next_enemy_action() -> Dictionary:
	var was := _active
	var out := CombatEnemyTurn.next_action(self)
	if coop() and not out.is_empty():
		out["pilot"] = _active
	_use(was)
	return out

## What each enemy still intends to do, in order: [{card, active, target,
## component}] (CombatEnemyTurn.upcoming_actions).
func upcoming_enemy_actions(mech: MechData) -> Array:
	return CombatEnemyTurn.upcoming_actions(self, mech)

## Whether an enemy's plan for this turn takes it over its max heat.
func enemy_will_overheat(mech: MechData) -> bool:
	return CombatEnemyTurn.will_overheat(self, mech)

## Resolves a planned enemy action all at once (auto mode, tests).
func execute_enemy_action(action: Dictionary) -> void:
	begin_enemy_attack(action)
	finish_attack()

## Step-wise execute_enemy_action: pays the heat and makes the action the
## pending attack; the caller steps it with next_hit() / finish_attack().
func begin_enemy_attack(action: Dictionary) -> void:
	var was := _active
	_use(int(action.get("pilot", _active)))
	CombatEnemyTurn.begin_attack(self, action)
	_use(was)

## Steps 5 (end) and 6: game-over check, Warden overheat and decay, next player turn.
func finish_enemy_turn() -> void:
	var was := _active
	_finish_enemy_turn()
	_use(was)

func _finish_enemy_turn() -> void:
	if phase != Phase.ENEMY_TURN:
		return
	if _check_game_over():
		return

	# Step 6: Wardens check heat at the end of their turn, then decay.
	for w in enemies:
		if not w.is_defeated() and HeatRules.is_overheated(w.current_heat, w.heat_capacity()) and not CombatHeat.burn_fuse(self, w):
			CombatHeat.backlash(self, w)
		CardResolver.decay_end_of_turn_statuses(w)
	if _check_game_over():
		return

	turn_number += 1
	_start_player_turn()

## Step 1 of the next player turn: enemy heat disperses, Bastion's Absorb
## clears, Burn heats it, turn-start passives, repeats and Standby fire.
func _start_player_turn() -> void:
	var was := _active
	if turn_number > 1:
		_reinforce(false)
	for w in enemies:
		if not w.is_defeated():
			CombatHeat.vent(self, w)
	turned.clear()
	player_attackers.clear()
	spent.clear() # once per turn: every card is back as the round starts
	_ended.clear()
	var burns: Array = []
	for i in range(seats.size()):
		_use(i)
		burns.append(_start_pilot_turn() if not player_mech.is_defeated() else 0)
	# Enemies choose next turn's cards now (after venting), so the player
	# sees what's coming for the whole of their turn.
	enemy_plans.clear()
	# Nothing it can play (spent or too hot): it vents on its turn (EnemyAI.plan_all).
	_pick_targets()
	EnemyAI.plan_all(self)
	_assign_spikes()
	phase = Phase.PLAYER_TURN
	turn_changed.emit(phase, turn_number)
	_run_repeats(true)
	for i in range(seats.size()):
		if seats[i].mech.is_defeated():
			continue
		_use(i)
		CombatProtocols.run_standby(self)
		CombatProtocols.run_recalled(self)
		if _check_game_over():
			_use(was)
			return
		if (burns[i] > 0 or player_mech.turn_heat > 0) and (not coop() or phase == Phase.PLAYER_TURN):
			CombatHeat.check_player_overheat(self)
	_use(was)

## One pilot's part of step 1: their bank, analysis, Absorb clearing, the
## turn's counters, Burn, Batch and Special Requisition heat, turn-start
## passives. Returns the Burn heat taken.
func _start_pilot_turn() -> int:
	player_mech.banked_heat = _bank_next
	_bank_next = 0
	_analyze()
	player_mech.clear_mech_status("absorb")
	_dodged[player_mech] = 0
	_cards_this_turn = 0
	_attacks_this_turn = 0
	_last_played = {}
	_recycle_bonus = 0
	_turn_damage = 0
	_drop_guards(player_mech)
	_last_card = false
	var burn := CardResolver.apply_burn(player_mech)
	player_mech.current_heat += deferred_heat # Batch
	deferred_heat = 0
	player_mech.current_heat += player_mech.turn_heat # Special Requisition
	_apply_turn_start_passives(player_mech)
	return burn

func _apply_turn_start_passives(mech: MechData) -> void:
	for c in CardResolver.apply_turn_start_passives(mech, turn_number == 1):
		passive_triggered.emit(mech, c)
	# Fortress Core: 2 Deflect per living reactor.
	for c in mech.living_passives("fortress"):
		var reactors := mech.non_destroyed_components().filter(func(x): return x.category == ComponentData.CATEGORY_REACTOR).size()
		mech.add_mech_status("deflect", reactors * int(c.passive.get("per", 2)))
		passive_triggered.emit(mech, c)
	# Coolant Loop: Coolant on a random hardpoint of its own mech.
	for c in mech.living_passives("turn_start_coolant"):
		var hardpoints := mech.non_destroyed_components().filter(func(x): return x.category == ComponentData.CATEGORY_HARDPOINT)
		if not hardpoints.is_empty():
			hardpoints[rng.randi() % hardpoints.size()].add_status("coolant", int(c.passive.get("stacks", 1)))
			passive_triggered.emit(mech, c)
	# Chaos Reactor: Burn on a random enemy part, Coolant on a random one of yours.
	for c in mech.living_passives("turn_start_chaos"):
		var foes: Array = []
		for m in ([player_mech] if mech != player_mech else living_enemies()):
			for part in m.non_destroyed_components():
				foes.append([m, part])
		if not foes.is_empty():
			var pick: Array = foes[rng.randi() % foes.size()]
			CardResolver.add_status_to(pick[0], pick[1], "burn", int(c.passive.get("burn", 2)), true)
		var own := mech.non_destroyed_components()
		if not own.is_empty():
			own[rng.randi() % own.size()].add_status("coolant", int(c.passive.get("coolant", 1)))
		passive_triggered.emit(mech, c)

## After a player command: each enemy's shown turn is repaired (EnemyAI.repair).
func _repair_enemy_plans() -> void:
	for w in living_enemies():
		EnemyAI.repair(self, w)

## A side's guards end as its turn starts (Hold the Line's cap and Final
## Order's floor are read off the mech).
func _drop_guards(mech: MechData) -> void:
	guards.erase(mech)
	mech.remove_meta("guard_cap")
	mech.remove_meta("guard_floor")

## Redirect Spike in a squad: each round, each enemy's Spike covers
## whichever living mech on its side is most hurt (by share of HP), itself
## or an ally (Logan, 2026-10-13). One Spike per covered mech; alone, a
## Spike covers its own mech as before.
func _assign_spikes() -> void:
	var side := living_enemies()
	for m in side:
		m.covered_by = null
		m.covered_by_mech = null
		m.spike_away = false
	if side.size() < 2:
		return
	for m in side:
		var spikes := m.living_passives(ComponentData.PASSIVE_REDIRECT)
		if spikes.is_empty():
			continue
		var best: MechData = m
		for other in side:
			if other.covered_by == null and _hp_share(other) < _hp_share(best):
				best = other
		if best != m:
			best.covered_by = spikes[0]
			best.covered_by_mech = m
			m.spike_away = true

static func _hp_share(m: MechData) -> float:
	return float(m.current_hp()) / maxf(1.0, float(m.max_hp()))

## Repeating attacks (Spillage) of one side fire at the start of its turn.
func _run_repeats(players: bool) -> void:
	var was := _active
	for rep in repeats.duplicate():
		var by := seat_of(rep["attacker_mech"])
		if (by >= 0) != players:
			continue
		_use(by if by >= 0 else seat_of(rep["defender_mech"]))
		var target: ComponentData = rep["target"]
		if target.destroyed or (rep["defender_mech"] as MechData).is_defeated():
			repeats.erase(rep)
			continue
		_attack = {}
		CombatAttack.start(self, rep["card"], rep["attacker_mech"], rep["attacker_component"], rep["defender_mech"], target, {})
		_attack["is_repeat"] = true
		CombatAttack.resolve_now(self, rep["defender_mech"], target)
		rep["turns_left"] -= 1
		if rep["turns_left"] <= 0:
			repeats.erase(rep)
	_use(was)

func _check_game_over() -> bool:
	if result != Result.NONE:
		return true
	if players().all(func(m): return m.is_defeated()): # co-op: only once every pilot is down
		_end_game(Result.LOSE)
		return true
	for w in enemies:
		if not w.is_defeated():
			return false
	if not reserve.is_empty():
		_reinforce(phase == Phase.PLAYER_TURN)
		return false
	_end_game(Result.WIN)
	return true

## Reinforcements walk into fallen or empty slots. `plan_now`: mid player
## turn, so they show a plan for the coming enemy turn at once.
func _reinforce(plan_now: bool) -> void:
	var arrived: Array[MechData] = []
	for i in range(enemies.size()):
		if reserve.is_empty():
			break
		if enemies[i].is_defeated():
			_fallen.append(enemies[i])
			enemies[i] = reserve.pop_front()
			arrived.append(enemies[i])
			reinforcement_arrived.emit(enemies[i], i)
	while not reserve.is_empty() and enemies.size() < slots:
		enemies.append(reserve.pop_front())
		arrived.append(enemies[-1])
		reinforcement_arrived.emit(enemies[-1], enemies.size() - 1)
	var was := _active
	for w in arrived:
		if w.has_cards_left():
			_armed.append(w)
		if w.has_threat_left():
			_threats.append(w)
		enemy_target[w] = _first_living_seat()
		if plan_now:
			EnemyAI.replan(self, w)
	if plan_now and not arrived.is_empty():
		_assign_spikes()
	_use(was)

func _first_living_seat() -> int:
	for i in range(seats.size()):
		if not seats[i].mech.is_defeated():
			return i
	return 0

func _end_game(r: Result) -> void:
	result = r
	var was := _active
	for i in range(seats.size()):
		_use(i)
		_end_pilot_stats(r)
	_use(was)
	_clear_analysis()
	phase = Phase.GAME_OVER
	game_over.emit(r)

## Each pilot's counters for the fight, from its final state.
func _end_pilot_stats(r: Result) -> void:
	# Counted from the final state, however the parts were lost.
	stats.add("turns_taken", turn_number)
	stats.add("parts_lost", _player_parts_at_start - player_mech.non_destroyed_components().size())
	for w in enemies + _fallen:
		if w.is_defeated():
			stats.add("enemies_destroyed")
		for c in w.components:
			if c.destroyed:
				stats.add("enemy_parts_destroyed")
	if r == Result.WIN:
		stats.add("fights_won")
		stats.record_min("fastest_fight", turn_number)
	for c in player_mech.components:
		c.remove_status("offline", 99) # Offline clears when the fight ends
	player_mech.banked_heat = 0

## Every player play path counts here, so this is where a card is spent.
func _count_card(card: CardData, cost: int) -> void:
	_spend(card)
	_cards_this_turn += 1
	stats.add("cards_played")
	stats.add("heat_generated", maxi(cost, 0))
