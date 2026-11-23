# Zombagas

A third-person melee horde game in Godot 4 (Forward+, desktop). You fight through huge crowds of zombies with melee weapons to reach an objective.

![Horde prototype](docs/horde-prototype.png)

## Plan

1. **Horde prototype** (this step): render and move a few hundred zombies, padded out to look like thousands.
2. **Player and melee combat**: weapon swings, hit detection, knockback and stagger, zombies that slow or grab you.
3. **One playable level**: start, objective, zombies spawning along the route, win and lose states.
4. **Feel pass** (optional): placeholder art and sound, hit-stop, camera shake, gore.

## Scene setup

`scenes/main.tscn` holds the WorldEnvironment (sky, fog, ambient light) and the Sun, so edit those in the editor. `main.gd` uses them and only adds defaults from `scripts/scene_defaults.gd` if either is missing. The test level, player and horde are still built in code.

## Running it

Open the folder in Godot 4.7 or later and press F5. Click the window to capture the mouse.

| Key | Action |
| --- | --- |
| WASD / Shift | Move / sprint |
| Mouse | Look (over-the-shoulder camera) |
| Esc | Release the mouse |
| `=` / `-` | Add or remove 100 zombies |
| `[` / `]` | Lower or raise the cap on full 3D zombies |
| F2 | Colour zombies by tier: red 3D, yellow sprites, blue far triangles, purple filler |
| V | Toggle vsync, to see uncapped FPS |
| F3 | Hide the stats readout |

The readout at the top left shows FPS, how many zombies are in each tier, and how much CPU time the horde takes each frame.

## How the horde works

Zombies are plain data in packed arrays (`scripts/horde.gd`), not nodes. Each zombie has a position, velocity, heading, speed and walk phase.

**Movement.** A flow field (`scripts/flow_field.gd`) stores, for every 1 m cell of the arena, the direction toward the player around obstacles. It is rebuilt on a background thread when the player moves into a new cell, so a zombie only reads the cell under its feet and the cost doesn't grow with crowd size. Zombies push apart from neighbours with a spatial hash, keeping about 1 m of personal space inside 12 m of the player (where they are drawn in 3D) and a little less further out. Chasing zombies stop 1.3 m from the player instead of piling in. They also stop walking into the zombie in front of them, and get shoved aside when the player pushes through, which also slows the player down. Zombies more than 35 m from the player shuffle around idly until you come close. Zombies beyond 55 m only update every fourth frame.

**Three render tiers by distance from the camera.**

![Tiers coloured with F2](docs/horde-prototype-tiers.png)

| Tier | Distance | How it's drawn |
| --- | --- | --- |
| Near | under 9 m, closest 32 only | Full 3D `ZombieModel` from a fixed pool, animated in code, casts shadows |
| Mid | 9 to 55 m | Billboards from a flipbook atlas (8 view angles × 8 walk frames), one MultiMesh, one draw call |
| Far | beyond 55 m | One triangle each, carrying a posed zombie image (facing you, arms reaching) from the atlas. The triangle's tip drifts gently so they look idle but restless, and they grow slightly with distance so they still read in the fog. One MultiMesh |
| Filler | outside the arena | 3,000 far triangles that are never simulated; they shuffle inward in the shader and loop |

All tiers share the zombie's position, heading and walk phase, so a zombie keeps its stride when it changes tier. Small hysteresis bands stop zombies flickering at the boundaries.

The flipbook atlas is baked at startup (`scripts/impostor_baker.gd`) by photographing the 3D model in a hidden viewport, so the sprites always match the model. Its last row holds four static far poses. The sprite and far tiers appear once the bake finishes, a second or two after start.

![Mid sprites and far posed triangles](docs/horde-far-tiers.png) When real art arrives, the same bake can be saved once as a texture instead.

## Performance

Measured with the headless benchmark (`godot --headless --path . -s res://tests/bench_horde.gd`), which runs 20 simulated seconds with a crowd forming around a moving player. These are CPU costs per frame for the horde script only, on a 4-core cloud machine:

| Simulated zombies | Simulation | Tier pass | Total |
| --- | --- | --- | --- |
| 600 | 1.5 ms | 0.5 ms | 1.9 ms |
| 1,200 | 3.0 ms | 0.8 ms | 3.7 ms |
| 2,400 | 5.3 ms | 1.1 ms | 6.4 ms |

The flow field rebuild takes about 110 ms on a background thread and doesn't block frames.

GPU cost hasn't been measured on real hardware yet; the screenshots come from a software renderer. The near tier is the expensive part on the GPU: each 3D zombie is 7 box meshes, so the 32 allowed at once are about 220 draw calls before shadows. If that turns out to be the bottleneck, the fixes are a single skinned mesh per zombie or vertex-animated MultiMeshes.

If the simulation becomes the bottleneck past a couple of thousand zombies, the loop in `Horde._simulate` is the part to port to C# or a GDExtension; the data layout already suits that.

## Layout

```
project.godot
scenes/main.tscn            entry scene with WorldEnvironment and Sun
scripts/scene_defaults.gd   fallback WorldEnvironment and Sun
scripts/main.gd             test arena, lighting, HUD, input map
scripts/player.gd           stand-in player and shoulder camera
scripts/horde.gd            crowd simulation and tier rendering
scripts/flow_field.gd       threaded Dijkstra flow field
scripts/zombie_model.gd     procedural box zombie with walk cycle
scripts/impostor_baker.gd   bakes the flipbook atlas at startup
shaders/zombie_billboard.gdshader
shaders/zombie_far.gdshader
tests/bench_horde.gd        headless simulation benchmark
tests/make_main_scene.gd    regenerates main.tscn if it is ever lost
```
