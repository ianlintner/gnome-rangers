# Art direction

Target: **grounded, gritty PBR realism with fairy-tale scale**. The whimsical premise is treated
with total visual seriousness: weathered leather, oxidized iron, real fur, moss and bark.
Lighting does the storytelling; the palette stays earthy and desaturated. Mood reference:
[`concept/gnome-rangers-concept.png`](concept/gnome-rangers-concept.png) (a reference for mood
and composition, not something to copy pixel for pixel).

The visual reference scene is `levels/sandbox/sandbox.tscn`; render it with
`tools/capture/capture.sh levels/sandbox/sandbox.tscn out.png`.

## Palette tokens

Source of truth in code: `ui/theme/palette.gd` (`class_name Palette`). `tests/unit/test_palette.gd`
fails if the code and this table drift apart.

| Token | Hex | Use |
|---|---|---|
| `forest_shadow` | `#141911` | deep shadow, UI panel base |
| `moss_bright` | `#4A6423` | moss, foreground foliage, positive UI accent |
| `fern_mid` | `#384D26` | mid foliage |
| `bark` | `#3A2E21` | trunks, roots, UI frame |
| `leaf_litter` | `#5C4328` | ground, dirt |
| `canopy_haze` | `#C8CEB8` | fog/sunbeam tint, UI body text |
| `rim_light` | `#E2E6D5` | rim/specular, UI highlight text |
| `cloak_olive` | `#43532A` | ranger cloaks |
| `leather` | `#5A3D28` | tack, barding, armour, UI borders |
| `leather_dark` | `#332115` | leather shadow side, pressed UI |
| `cat_fur` | `#181A1B` | cat mounts |
| `cat_sheen` | `#3B4044` | cat fur highlight, mount health bar |
| `orc_skin` | `#5B6643` | orc |
| `iron` | `#4A4742` | chainmail, weapons |
| `iron_edge` | `#78736A` | worn metal edges |
| `blanket_red` | `#8C2F1E` | saddle-blanket accent, **health bar** |
| `blanket_ochre` | `#C08A2E` | saddle-blanket accent, **stamina bar**, boss name |

## Lighting and post

Shared by every level through `fx/environment/forest_day.tres`:

- One warm directional sun at a steep angle through the canopy, shadows on.
- **Volumetric fog** tinted `canopy_haze`; with an occluding canopy it produces visible god rays.
  The sun's `light_volumetric_fog_energy` controls beam strength.
- SDFGI (fallback: VoxelGI baked per level), SSAO and SSIL on, glow subtle, **AgX** tonemap.
- Depth of field off in gameplay; subtle DOF only for the title/victory camera.
- **Rim-light readability rule:** dark actors (black cats, orc) get
  `fx/shaders/rim_light.gdshader` as a `next_pass` material (colour `rim_light`, strength 0.18,
  power 4.0, shadow floor 0.4) so they read against dark forest. The pass is scene-lit, not a
  shadow-independent additive glow: lighting modulates the grazing sheen and a small emission floor
  keeps the edge readable in canopy shadow. A broad unshaded additive rim washes a near-black
  albedo pale and must not be used. Every actor material must stay readable at 20 m in the target
  lighting.
- **Actor figure-ground (`fx/figure_ground/actor_figure_ground.gd`).** The gnome, both goblin
  variants and Grukk each carry a `FigureGround` node with a hand-authored role (ranger,
  skirmisher, spear, Grukk): a narrow, scene-lit edge light (the same `rim_light.gdshader`, one
  additive next pass per surface, cooler for the ranger/skirmisher/Grukk and ochre for the spear)
  plus an albedo tint of a few percent. Materials are instance-private surface overrides
  duplicated from the imported GLB materials, so the shared GLBs, `rim_light_pass.tres` and the
  cat fur are never mutated and `clear()` restores them exactly. Strength stays at or below 0.6
  with power at or above 2.0: an edge, not an outline.

## UI chrome (Souls-style minimal)

`ui/theme/game_theme.tres` is the project theme (set in `project.godot`). Style Controls through
it; never hard-code colours in a scene.

- Panels: `forest_shadow` base, `bark` 2 px frame.
- Bars (`ProgressBar` and the `StaminaBar`, `MountBar`, `GhostBar` variations): `forest_shadow`
  at 70 % backing with a `leather` 2 px border. Fills: health `blanket_red`, stamina
  `blanket_ochre`, mount `cat_sheen`, boss delayed-damage ghost `canopy_haze`.
- Buttons: dark panel, `bark` frame, `leather` on hover/pressed, **focus ring `rim_light`**
  (full gamepad focus navigation).
- Text: `canopy_haze` body, `rim_light` highlights. Boss name uses `BossNameLabel` (`blanket_ochre`).
- Centre: lock-on marker (diamond, `rim_light`) and a bow reticle that tightens with draw.
- Typography (OFL, vendored in `ui/fonts/` with licences): **Cinzel** for titles/boss names
  (`HeaderLabel`, `BossNameLabel`), **Alegreya Sans** for body and HUD numbers (theme default).

## Model specs

- Meshy text/image-to-3D with realistic PBR textures. Triangle budgets: hero ≤ 30k, boss ≤ 40k,
  props ≤ 8k, foliage ≤ 3k (with LOD). Textures ≤ 2048² heroes, ≤ 1024² props.
- GLB, +Z forward, pivot at the feet, 1 unit = 1 m at gnome scale (gnome about 1.0 m, cat about
  0.9 m at the shoulder, orc brute about 4.0 m).

## Rootfall Hollow (levels/rootfall_hollow)

The MVP level: Mushroom Ring checkpoint, a ~330 m approach (about 60 s at a run, 95 s at a walk)
with three open glades for the mount, the fog gate, and a ~40 m boss arena ringed by trunks and
root walls. The layout is defined once in `levels/rootfall_hollow/rootfall_layout.gd`; the scene is
generated from it by `tools/level/build_rootfall.gd` (seeded, reproducible) and committed.

- **God rays.** `CanopyOccluders` is a shadow-only MultiMesh of slabs at 34 m with holes computed
  from the sun direction (`SUN_DIRECTION` in the builder) so beams land on the checkpoint, the
  glades and the arena. They only cast shadows, so they never show. The sun travels toward +Z, so
  the player looks *into* the beams (backlit haze, as in the concept art).
- **Overrides of `forest_day.tres`** (a private copy is made at load; the shared resource is never
  edited): `volumetric_fog_length` 80 m (HIGH). Fight-distance readability applies to both tiers:
  `fog_light_energy` 0.6, `volumetric_fog_density` 0.009, volumetric albedo `(0.58, 0.65, 0.58)`
  and anisotropy 0.82, so the arena haze keeps its beams without bleaching Grukk's olive skin.
  Figure-ground (both tiers, same luminance, no brightening): a cooler ambient fill
  `(0.18, 0.25, 0.22)` and fog light `(0.74, 0.80, 0.76)` so the yellow-olive haze and fill stop
  matching the warm path and the actors' browns.
  The DEV tier (`RootfallHollow.QualityTier.DEV`,
  the iGPU tier used by the perf log) also turns SDFGI, SSIL and SSAO off, shortens the fog to 48 m with a
  48x48 froxel grid, drops the sun shadow distance to 70 m (2048 atlas),
  `volumetric_fog_detail_spread` 1.5 and disables MSAA. Sun: energy 3.0, volumetric fog energy 4.0,
  PCSS-capable 2-split shadows to 110 m.
- **Foliage.** `FoliageScatter` builds chunked MultiMeshes (40 m chunks) so each chunk is frustum
  culled and has `visibility_range_end` with a fade; mesh LODs come from the glTF import. Ferns use
  the shared wind shader `fx/shaders/foliage_wind.gdshader` (`wind_strength`, `wind_speed`,
  `wind_direction`, `sway_height`).
- **Props** (Meshy, `assets/manifest.yaml`, `kind: prop`): two giant trunks, root arch, fallen log,
  fern cluster, mushroom ring, mossy rock, scaled to gnome-scale sizes by `tools/level/prop_factory.gd`.
  Giant trunks get a matte, contrast-lifted bark material with world-space triplanar UVs at
  0.35/m: their source UVs smear once the 36 m prop is scaled up, leaving distant trunks
  featureless.
  Terrain and path litter decals use CC0 Poly Haven textures (`assets/CREDITS.md`).
- **Navigation.** `navmesh.res` is baked by the builder (agent radius 0.5 m for the cat) and referenced
  by the level's `NavigationRegion3D`.
- **Captures and perf.** `tools/capture/rootfall.sh` renders the three fixed cameras (approach, arena
  wide, ground-level hero); `tools/capture/perf.sh` flies the path and logs average fps. Polish
  baselines use `tools/capture/game.sh --shots approach_wide,arena_wide,cat_mounted_20m,slam_telegraph
  --tier high` through the single `SHOTS` registry in `game_capture.gd`; `--tier dev` is available
  for DEV-tier comparison shots.

### Full-fight perf evidence (GR-POLISH 6/6)

`tools/capture/fight_perf.sh --tier dev|high [--factor N]` runs the scripted on-foot Grukk fight at
1280x720 on the live Vulkan device (never lavapipe), disables vsync and clears `Engine.max_fps`, and
records one fps sample per rendered frame after a 3 s shader warm-up. The log ends with one
`tier=… frames=… avg_fps=… p5_fps=… min_fps=…` line; `p5_fps` is the inverse of the 95th-percentile
frame time (the floor the slowest 5 % of frames stay above). factor 1 is real time; a higher factor
only shortens the wall-clock run.

- **Before:** the old `final_fight_fps.txt` (factor 8, vsync on) was a flat ~60 fps trace —
  vsync-capped and fast-forward distorted, with no tier tag and no percentile.
- **After, DEV** (Radeon 780M / RADV PHOENIX, factor 1, vsync off): avg **168.14**, p5 **116.41**,
  min **32.95** fps over 43,990 frames (`docs/perf/final_fight_dev.txt`).
- **After, HIGH** (same device): avg **33.61**, p5 **19.96**, min **6.48** fps over 8,794 frames
  (`docs/perf/final_fight_high.txt`).

DEV clears the p5 ≥ 55 target with 2.1× headroom, so no further visual downgrade was needed: the
gain is the settings→level tier mapping fix plus an uncapped measurement. `Performance` monitors in
the log (draw calls, primitives, process/physics time) show the slowest DEV seconds are isolated
spikes — 92.9 fps at t≈75 s with 7.5–24 ms physics, and 1.9 M arena primitives at t≈176 s against a
1.2 M median — not a sustained GPU bottleneck. HIGH's ~34 fps is SDFGI/SSAO/SSIL plus volumetric
fog, kept as the art-direction look by design.
