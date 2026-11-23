# Zombagas

A third-person melee horde game in Godot 4 (Forward+, desktop). You fight through huge crowds of zombies with melee weapons to reach an objective.

![Biker zombies up close](docs/zombie-variants-close.png)

## Plan

1. **Horde prototype** (this step): render and move a few hundred zombies, padded out to look like thousands.
2. **Player and melee combat**: weapon swings, hit detection, knockback and stagger, zombies that slow or grab you.
3. **One playable level**: start, objective, zombies spawning along the route, win and lose states.
4. **Feel pass** (optional): placeholder art and sound, hit-stop, camera shake, gore.

## Scene setup

`scenes/main.tscn` holds the WorldEnvironment (sky, fog, ambient light) and the Sun, so edit those in the editor. `main.gd` uses them and only adds defaults from `scripts/scene_defaults.gd` if either is missing. The test level, player and horde are still built in code.

## Zombie models and textures

Every zombie shares one rig, so any model skinned to that rig can join the horde. Looks are mixed at random: each zombie picks a model (by weight) and one of the textures, so 1 model with 3 textures gives 3 looks, and 20 models with 3 textures would give 60.

To add or change zombies:

1. Drop models (`.fbx`, `.glb`, `.gltf` or `.blend`) in `zombies/models/` and textures (`.png`) in `zombies/textures/`.
2. In the editor, open `tools/import_zombies.gd` and use File > Run. It writes one `ZombieVariant` per model in `zombies/variants/`, one material per texture in `zombies/materials/`, and the roster `zombies/zombie_roster.tres`. From the command line: `godot --headless --path . -s res://tools/import_zombies_cli.gd` (add `-- --rebuild` to also regenerate the animations, `zombie.tscn` and `sprite_baker.tscn`).
3. Open `zombies/sprite_baker.tscn` and press F6. It photographs every look and saves `zombies/baked/zombie_sprites.res`, which the mid and far tiers use. If the saved bake doesn't match the roster, the game bakes in memory at startup instead, which is slow with many looks.

The pieces:

| File | What it is |
| --- | --- |
| `zombies/zombie.tscn` | Base zombie: CharacterBody3D (collision layer 2), capsule, `Model` > `GeneralSkeleton` > `Body`, and an AnimationPlayer with the shared library |
| `zombies/animations/zombie_animations.tres` | Walk, idle and reach, generated in code by `tools/zombie_animations.gd` because the model came without animations. Tracks target `%GeneralSkeleton`, so animations from a Godot humanoid-retargeted import play here unchanged |
| `zombies/sprite_baker.tscn` | SubViewport with a transparent background, its own WorldEnvironment and Sun (edit these to change sprite lighting), an orthographic camera and one zombie |
| `zombies/zombie_roster.tres` | The list of models and materials the horde picks from |

Each look's sprite sheet has 8 view angles × 8 walk frames, plus a row of 4 reaching poses for the far triangles, and is stored S3TC-compressed (about 1.6 MB per look).

## Terrain

The simulation stays 2D, but the flow field bakes a ground height for every 1 m cell by raycasting the level's collision at startup. Neighbouring cells only connect when the height step is 0.5 m or less, so ramps and stairs are walkable while ledges and walls block. Slopes steeper than 50° are blocked too. Zombies take their height from the cell under them, eased so steps look smooth. The test arena has a 3 m terrace with a staircase and a ramp.

![Zombies on the terrace and stairs](docs/terrain-terrace.png)

Stairs need a ramp collision shape under the visible steps (see `_add_slope` in `main.gd`); the bake then sees a smooth slope.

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

**Movement.** A flow field (`scripts/flow_field.gd`) stores, for every 1 m cell of the arena, the direction toward the player around obstacles. It is rebuilt on a background thread when the player moves into a new cell, so a zombie only reads the cell under its feet and the cost doesn't grow with crowd size. Zombies push apart from neighbours with a spatial hash. The work is tiered by distance from the player: within 12 m zombies update every frame, check up to 8 neighbours and queue behind the zombie in front; mid-range zombies update every other frame with a lighter check; far zombies just follow the field, a quarter of them each frame. That keeps about 1 m of personal space near the player without the whole horde paying for it. Chasing zombies stop 1.3 m from the player instead of piling in. They also stop walking into the zombie in front of them, and get shoved aside when the player pushes through, which also slows the player down. Zombies more than 35 m from the player mill around slowly, and some just stand, until you come close. Zombies beyond 55 m only update every fourth frame.

**Three render tiers by distance from the camera.**

![Tiers coloured with F2](docs/horde-prototype-tiers.png)

| Tier | Distance | How it's drawn |
| --- | --- | --- |
| Near | under 9 m, closest 32 only | Full 3D `zombie.tscn` from a fixed pool, animation seeked to the zombie's walk phase, casts shadows |
| Mid | 9 to 55 m | Billboards from a flipbook atlas (8 view angles × 8 walk frames), one MultiMesh, one draw call |
| Far | beyond 55 m | One triangle each, carrying a posed zombie image (facing you, arms reaching) from the atlas. The triangle's tip drifts gently so they look idle but restless, and they grow slightly with distance so they still read in the fog. One MultiMesh |
| Filler | outside the arena | 3,000 far triangles that are never simulated; they shuffle inward in the shader and loop |

All tiers share the zombie's position, heading and walk phase, so a zombie keeps its stride when it changes tier. Small hysteresis bands stop zombies flickering at the boundaries.

The sprites come from the saved bake described under [Zombie models and textures](#zombie-models-and-textures), one texture-array layer per look, so each sprite matches the 3D zombie it replaces.

![Mid sprites and far posed triangles](docs/horde-far-tiers.png)

## Performance

Measured with the headless benchmark (`godot --headless --path . -s res://tests/bench_horde.gd`), which runs 20 simulated seconds with a crowd forming around a player walking in a circle, plus a worst case where every zombie chases a player standing still. These are CPU costs per frame for the horde script only, on a 4-core cloud machine:

| Scenario | Simulation | Tier pass | Total |
| --- | --- | --- | --- |
| 600, circling | 1.5 ms | 0.7 ms | 2.1 ms |
| 1,200, circling | 2.7 ms | 1.1 ms | 3.8 ms |
| 2,400, circling | 5.0 ms | 1.7 ms | 6.7 ms |
| 2,000, all chasing a standing player | 7.7 ms | 1.3 ms | 9.0 ms |

Before the behaviour tiers, the all-chasing case cost about 19 ms of simulation. The machine is shared, so numbers move by about 20% between runs.

The flow field rebuild takes about 130 ms on a background thread and doesn't block frames.

GPU cost hasn't been measured on real hardware yet; the screenshots come from a software renderer. The near tier is the expensive part on the GPU: 32 skinned zombies plus their shadows. Use `[` and `]` in game to try a different cap.

If the simulation becomes the bottleneck past a couple of thousand zombies, the loop in `Horde._simulate` is the part to port to C# or a GDExtension; the data layout already suits that.

## Layout

```
project.godot
scenes/main.tscn            entry scene with WorldEnvironment and Sun
scripts/scene_defaults.gd   fallback WorldEnvironment and Sun
scripts/main.gd             test arena, lighting, HUD, input map
scripts/player.gd           stand-in player and shoulder camera
scripts/horde.gd            crowd simulation and tier rendering
scripts/flow_field.gd       threaded Dijkstra flow field with height bake
zombies/zombie.tscn         base zombie scene (zombie.gd)
zombies/sprite_baker.tscn   bakes the sprite sheets (sprite_baker.gd)
zombies/zombie_roster.tres  models and materials to pick from
zombies/models/, textures/  source art
zombies/baked/              saved sprite bake
tools/import_zombies.gd     editor script: import models and textures
tools/zombie_importer.gd    the importer itself
tools/zombie_animations.gd  generates walk, idle and reach
shaders/zombie_billboard.gdshader
shaders/zombie_far.gdshader
tests/bench_horde.gd        headless simulation benchmark
tests/make_main_scene.gd    regenerates main.tscn if it is ever lost
```
