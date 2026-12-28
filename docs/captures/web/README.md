# Browser (`QualityTier.WEB`) captures

Web export of commit `4243d940e89aa35ff7f0511f7120dd8392fbdf49`, run in headless Chrome
(`--use-angle=metal`, 1280x720) on an M4 Mac. A staging-only harness pressed the game's own menu
buttons and did not set `RootfallHollow.web_tier_override`. Act II was entered by emitting
`boss_defeated`, not by winning the fight. FPS is vsync-capped.

| Act I (`RootfallHollow`) | Act II (`BriarHollow`) |
| --- | --- |
| ![Act I](act1.jpg) | ![Act II](act2.jpg) |

```
adapter=WebKit WebGL method=gl_compatibility web_feature=true override=-1 detected=true
fps at title: 60
after New Game: state=playing level=RootfallHollow tier=2 atmosphere=true rings=3 shafts=12 depth_fog=true
fps at act1: 60
graphics row: Graphics: Web
graphics row after press: Graphics: Web
after Settings edits: state=settings level=RootfallHollow tier=2 atmosphere=true rings=3 shafts=12 depth_fog=true
atmosphere kept across settings: true
fps at settings: 60
after Enter Briar Hollow: state=playing level=BriarHollow tier=2 atmosphere=true rings=3 shafts=9 depth_fog=true
fps at act2: 60
```
