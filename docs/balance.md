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

## Known stalls on cover (fixed)

Seeds `12345`, `777777` and `3141592` used to stall: Grukk's straight-line `Approach` state walked
head-on into arena cover and stayed pinned there (a trace of `12345` showed the position frozen at
`(-3.82, -298.55)` from ~210 s to the budget; `777777` pinned at `(7.63, -303.25)`), so the fight
never progressed. No `.tres` value can unstick a body pinned on scenery.

**Fix** (`actors/bosses/boss_base/states/approach_state.gd`): a bounded unstick rule. If the boss
walks but covers under 25 % of the expected step for 0.4 s, it side-steps perpendicular to the
target for 1.2 s (lengthening on consecutive stalls, switching side after four, or at once if the
side-step is also blocked), then resumes the straight line. The stall state survives
Approach/Attack re-entry, because a pinned boss alternates between them. Regression test:
`tests/unit/test_boss_unstick.gd` (boss behind a wall must get past it; fails with the old code).

| Seed | Plan | Before | After |
| --- | --- | --- | --- |
| 12345 | on foot | 355.4 s incomplete | 186.4 s victory |
| 12345 | mounted | 382.3 s incomplete | 213.3 s victory |
| 777777 | on foot | 355.4 s incomplete | 104.6 s victory |
| 777777 | mounted | 108.6 s victory | 185.9 s victory |
| 3141592 | on foot | 355.4 s incomplete | 104.6 s victory |
| 3141592 | mounted | 95.7 s victory | 193.9 s victory |

All fall inside the targets (on foot 90-300 s, mounted 60-240 s); idle deaths are unchanged
(22.0 s, 20.5 s, 20.7 s). Default seed `20261126` after the fix: on foot 200.1 s, mounted
140.9 s. Reproduce with
`BOT_SEED=<seed> godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests/integration -gselect=test_bot_fight -gexit`
and read the `FIGHT_METRICS` lines (explicit seeds skip the default-seed range gates).

# Skarn balance (Act II)

Headless `BriarBot` fights from `tests/integration/test_skarn_fight.gd`, measured from
`boss_engaged` in game seconds. Targets: on foot 90-240 s, mounted 60-200 s, idle death under
40 s, checked on every seed. No `.tres` value was changed.

| Seed | On foot win (s) | On foot phase 2 (s) | Mounted win (s) | Mounted phase 2 (s) | Flask uses (foot / mounted) | Idle death (s) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 101 | 102.2 | 54.2 | 73.0 | 30.0 | 0 / 0 | 21.5 |
| 202 | 102.4 | 53.8 | 83.0 | 39.4 | 0 / 0 | 39.7 |
| 303 | 100.9 | 53.3 | 72.0 | 35.3 | 0 / 0 | 22.9 |
| 404 | 98.5 | 51.6 | 69.7 | 33.1 | 0 / 0 | 21.5 |
| 505 | 108.8 | 54.0 | 87.9 | 32.6 | 0 / 0 | 29.0 |

No run died while fighting, and every mounted run punished at least one volley recovery with a
pounce. In the saddle the bot rides for 1 s after each arrow. The bot never drops below 45 % HP
in these fights, so it never sips; `test_bot_sips_the_flask_below_45_percent` covers that branch
separately.

Reproduce one seed with:

```
BOT_SEED=202 godot --headless -s addons/gut/gut_cmdln.gd -gconfig= \
  -gtest=res://tests/integration/test_skarn_fight.gd -gexit
```

## Briar Hollow DEV performance

Measured on 2026-12-26 on a Windows PC with an NVIDIA GeForce RTX 3080, with Ian's approval to use
that machine: Godot 4.7.2, live Vulkan, 1280x720, DEV tier, real time, vsync off, seed 101. The
bot won after 175.7 s. The run predates the seeding of the vanguard brains. Full log: `docs/perf/briar_fight_dev.txt`.

| Fight | Machine | avg fps | p5 fps | min fps | Result |
| --- | --- | ---: | ---: | ---: | --- |
| Skarn (Act II) | RTX 3080 | 785.6 | **585.1** | 11.3 | victory |
| Grukk (Act I), for comparison | RTX 3080 | 852.4 | 612.8 | 30.8 | stopped at the 300 s limit, boss at 101 HP |
| Grukk (Act I), earlier baseline | Radeon 780M | 168.1 | 116.4 | 33.0 | full fight |

The 55 fps target was written for the Radeon 780M, which was not available for this run. Skarn's
p5 is 4.5 % below Grukk's on the same card, which puts it at about 111 fps on the 780M. That is an
estimate from the two Grukk runs, not a measurement.

The lowest value is one 88 ms frame. It was not investigated.

Reproduce with `tools/capture/fight_perf.sh --act 2 --tier dev --factor 1`. The run fails on a
software renderer, a lost or unfinished fight, or a log that cannot be written.
