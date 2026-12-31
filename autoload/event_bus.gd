extends Node
## Cross-system event hub, autoloaded as `EventBus`.
##
## "Call down, signal up": a parent drives its children with direct calls, while
## anything that needs to tell the rest of the game about a fact emits a signal
## here. Subscribe with `EventBus.player_died.connect(_on_player_died)`.
##
## Every signal is typed. When a new cross-system event is needed, add the signal
## here rather than inventing a second bus.

# --- Player -----------------------------------------------------------------

## Emitted when the player runs out of health and the death flow should start.
signal player_died

## Emitted once the player has been restored at a checkpoint and gameplay resumes.
signal player_respawned

## Emitted when the player's health or stamina changes, for HUD consumers.
## `current` and `maximum` are in the component's own units.
signal player_health_changed(current: float, maximum: float)
signal player_stamina_changed(current: float, maximum: float)

## Emitted when the player mounts or dismounts the cat.
signal mount_mounted
signal mount_dismounted

## Emitted when the cat is called to the player's side.
signal cat_whistled

## Emitted when the cat pounces or lunges at a target.
signal cat_pounced

## Emitted when a UI button is pressed; the action name selects confirm/back.
signal ui_sound(action: StringName)

## Emitted when the mount's own health changes, for the small HUD bar.
signal mount_health_changed(current: float, maximum: float)

## Emitted when the Acorn Flask's charge count changes (and once when the player spawns).
signal player_flask_changed(charges: int, max_charges: int)

## Emitted when `actor` starts a flask sip.
signal flask_used(actor: Node)

# --- Combat -----------------------------------------------------------------

## Emitted by a hurtbox when it takes damage. `amount` is post-mitigation.
signal damage_dealt(target: Node, amount: float, is_weak_point: bool)

## Emitted when an actor's poise breaks and the riposte window opens.
signal poise_broken(actor: Node)

## Emitted when an actor's health reaches zero.
signal actor_died(actor: Node)

## Emitted when an actor starts a stagger after a poise break.
signal actor_staggered(actor: Node)

## Emitted for every landed hit so VFX and SFX can react. `info` carries the contact
## point, direction, weak-point flag and final damage.
signal hit_feedback(info: DamageInfo)

## Emitted when an attack starts, so one-shot swing SFX can react without polling actors.
signal attack_swung(actor: Node)

## Emitted when an arrow leaves the bow, for the loose/twang SFX.
signal arrow_loose(shooter: Node)

## Emitted when the player starts or stops aiming the bow (camera and reticle hook).
signal aim_changed(active: bool)

## Emitted while the bow is drawn; `ratio` runs 0..1 (reticle tightening hook).
signal bow_draw_changed(ratio: float)

## Emitted when lock-on acquires, switches or releases its target.
## `target` is null when lock-on releases.
signal lock_on_changed(target: Node)

## Only announced on a failed deliberate lock attempt, never while scanning.
signal lock_unavailable(hint: String)

# --- Boss and level flow ----------------------------------------------------

## Emitted when the player enters the boss arena gate.
signal boss_engaged(boss: Node)

## Emitted when the boss's phase changes (1-based).
signal boss_phase_changed(boss: Node, phase: int)

## Emitted when an engaged arena boss's health changes (damage, heal or reset).
signal boss_health_changed(boss: Node, current: float, maximum: float)

## Emitted when an engaged arena boss's accumulated poise damage changes.
signal boss_poise_changed(actor: Node, current: float, maximum: float)

## Emitted when a boss starts a ground slam, for the heavy impact SFX.
signal boss_slam(boss: Node)

## Emitted when a boss roars (phase transition or telegraph).
signal boss_roar(boss: Node)

## Emitted when the boss dies and the arena should open again.
signal boss_defeated(boss: Node)

## Emitted when an encounter spot's last mob dies; the spot stays cleared until run_reset.
signal encounter_cleared(spot: Node)

## Emitted when the player rests at a Mushroom Ring checkpoint.
signal checkpoint_rested(checkpoint: Node)

# --- Game flow --------------------------------------------------------------

## Emitted when an interactable enters or leaves the player's interaction range.
## `interactable` is null when nothing is in range.
signal interaction_target_changed(interactable: Node)

## Emitted by the mount when its prompt state changes. `available` means the cat can
## be whistled from anywhere; `in_range` means it can be mounted right now.
signal mount_prompt_changed(available: bool, in_range: bool)

## Emitted by lock-on when a valid target enters or leaves range while unlocked.
signal lock_candidate_changed(available: bool)

## Emitted when the run is won, for the victory screen.
signal game_won
