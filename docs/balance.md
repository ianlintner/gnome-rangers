# Grukk balance

Balance targets for the playable slice, measured with the deterministic headless bot fights in
`tests/integration/test_bot_fight.gd`. All durations are **game seconds**, from `boss_engaged` to
`boss_defeated` or `player_died`; travel to the arena is excluded. `tests/helpers/fight_metrics.gd`
subscribes to those events and prints one `FIGHT_METRICS` line per run. The bot ticks its metrics
once per physics frame, so the numbers are independent of wall-clock speed and of `BotClock`'s
16× fast-forward.

## Targets

| Plan | Target fight duration | Meaning |
| --- | --- | --- |
| `ON_FOOT` | 90–300 s | wins on foot |
| `MOUNTED` | 60–240 s | wins with at least one pounce and one saddle arrow |
| `IDLE` | 15–60 s | dies, then the real death/respawn path is exercised |

The default seed `20261126` is asserted with `assert_between` in `test_bot_fight.gd`. Set
`BOT_SEED=<int>` to measure another seed; explicit-seed runs skip the default-seed range gates so
they can be used for coverage sweeps without turning a slow seed into a red CI.

## Measured values

"Before" means measured with the `.tres` values at the start of this card (with the new metrics
instrumentation, which does not touch gameplay); "after" means the final values in this PR. No
`.tres` value was changed, so the columns are identical. Seeds `42`, `1337` and `2026` are the
three extra seeds checked for overfitting.

| Seed | Plan | Before (s) | After (s) | Outcome | Deaths | Phase 2 before / after (s) |
| --- | --- | ---: | ---: | --- | ---: | ---: |
| 20261126 | ON_FOOT | 107.3 | 107.3 | victory | 0 | 17.6 / 17.6 |
| 20261126 | MOUNTED | 95.7 | 95.7 | victory | 0 | 18.9 / 18.9 |
| 20261126 | IDLE | 20.5 | 20.5 | death | 1 | 0.0 / 0.0 |
| 42 | ON_FOOT | 107.3 | 107.3 | victory | 0 | 17.6 / 17.6 |
| 42 | MOUNTED | 95.7 | 95.7 | victory | 0 | 18.9 / 18.9 |
| 42 | IDLE | 22.0 | 22.0 | death | 1 | 0.0 / 0.0 |
| 1337 | ON_FOOT | 107.3 | 107.3 | victory | 0 | 17.6 / 17.6 |
| 1337 | MOUNTED | 131.2 | 131.2 | victory | 0 | 54.5 / 54.5 |
| 1337 | IDLE | 20.5 | 20.5 | death | 1 | 0.0 / 0.0 |
| 2026 | ON_FOOT | 107.3 | 107.3 | victory | 0 | 17.6 / 17.6 |
| 2026 | MOUNTED | 95.7 | 95.7 | victory | 0 | 18.9 / 18.9 |
| 2026 | IDLE | 20.5 | 20.5 | death | 1 | 0.0 / 0.0 |

Every checked seed is inside its plan's range. The mounted run varies with the boss's move RNG
(seed `1337` takes a longer route through phase 2); the on-foot run is stable because its clear
shots do not depend on which melee move Grukk picks.

Reproduce one seed with:

```
BOT_SEED=42 godot --headless -s addons/gut/gut_cmdln.gd \
  -gdir=res://tests/integration -gselect=test_bot_fight -gexit
```

## `.tres` values changed

None. All three targets were already met by the shipped data, and moving health, damage, speed or
recovery values without a measured miss would only add risk. For reference, the values checked
against the targets were `grukk_stats.tres` (`max_health = 600.0`), `grukk_phase_2.tres`
(`speed_multiplier = 1.25`, `recovery_multiplier = 0.7`), the player's bow and melee attacks, and
`pounce.tres`. Old → new: unchanged → unchanged for all of them.

## Known stalls on cover (out of scope)

Three more seeds were measured during the sweep and do **not** finish: `12345` (on foot 355.4 s
incomplete, mounted 382.3 s incomplete), `777777` and `3141592` (on foot 355.4 s incomplete;
their mounted runs finish in 108.6 s and 95.7 s). Idle deaths on those seeds are normal (22.0 s,
20.5 s, 20.7 s).

This is not a balance miss. A trace of seed `12345` shows Grukk's position frozen at
`(-3.82, -298.55)` from ~210 s to the end of the budget while the bot keeps circling at 5.5 m and
landing no further hits: the boss's straight-line `Approach` state snags on arena cover, so the
fight can no longer progress. Grukk's move-selection RNG decides whether that geometry occurs.
Fixing it needs navigation or AI work, which this card's scope forbids (no AI changes or code-level
mechanics changes), and no `.tres` value (health, damage, speed or cooldown) unsticks a body pinned
on scenery. Left as a follow-up: give the boss a cover-aware approach or an unstick rule, then
re-run the seed sweep.
