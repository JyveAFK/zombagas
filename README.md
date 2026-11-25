# Zombagas

A third-person melee horde game in Godot 4 (Forward+, desktop). You fight through huge crowds of zombies with melee weapons to reach an objective.

![Biker zombies up close](docs/zombie-variants-close.png)

## Plan

1. **Horde prototype** (done): render and move a few hundred zombies, padded out to look like thousands.
2. **Player and melee combat** (done): weapon swings, hit detection, knockback and stagger, zombies that slow or grab you.
3. **One playable level** (this step): start, objective, zombies spawning along the route, win and lose states.
4. **Feel pass** (optional): placeholder art and sound, hit-stop, camera shake, gore.

## Scene setup

`scenes/main.tscn` holds everything to tweak, so edit it in the editor: the WorldEnvironment (sky, fog, ambient light), the Sun, the **Level** (Ground, Terrace, Obstacles, Objective), the Player (an instance of `player/player.tscn`) and the **Horde** node. Select Horde to change its settings in the Inspector, grouped as Links, Crowd (starting count, arena size), Level of detail (3D range and cap, the billboard-to-triangle distance, cross-fade time and width) and Behaviour. Every box collision shape under `Level/Obstacles` blocks the zombies' paths, so add, move or resize boxes there. The terrace stays walkable because it lives outside Obstacles. `main.gd` links these up, and only adds a default (from `scripts/scene_defaults.gd` or `scripts/test_level.gd`) if a node is missing.

## The level: health, healing and the goal

Start at the Player's spot in `main.tscn` and fight your way to the orange beacon (`Level/Objective`). Reach it to win. Zombies that get hold of you hurt you, and at 0 health you're overrun. Either way a screen shows your time and kills, and **R** (or a click) plays again.

- **Health** is on the Player node in the Inspector, under *Health*: max health, damage a second from each zombie grabbing you (*Grab Damage*), how many of them can hurt you at once, and regen. Health regrows after *Regen Delay* seconds with nobody grabbing you, but only up to *Regen Cap* of the max (0.6 by default) so the pickups still matter. *Invulnerable* switches damage off for trying out the level. A zombie grabs you after reaching you for 0.6 s (the horde's `GRAB_DELAY`), so keeping them back with the bat keeps you alive.
- **Health pickups** are instances of `pickups/health_pickup.tscn` under `Level/Pickups`. Move, copy or delete them in the viewport. Each has its heal amount, pickup radius, whether it waits until you're hurt, and an optional respawn time. Its look is the `Visual` child, so restyle it freely.
- **Dead zombies**: a killed zombie's body lies for *Corpse Time* (6 s by default, on the Horde node under *Behaviour*), then sinks into the ground. With *Stay Dead* off it then comes back as a fresh zombie somewhere out of sight, so the horde never shrinks. With *Stay Dead* on it's gone for good and the horde thins out as you fight. A longer *Corpse Time* leaves more bodies lying about, at a small cost each. `tests/stay_dead.gd` checks both modes.
- **The goal** is `Level/Objective` (`scripts/objective.gd`). Move it to move the goal. *Reach Radius* is how close you need to get; the `Zone` ring on the ground shows it.
- **The HUD** is `ui/game_hud.tscn`, instanced as `GameHud`: the health bar (bottom left, red when low), the objective with distance and time (top right), the red screen edges when hurt, and the win and death screens. Lay it out in the editor; its Inspector has the texts, the low-health share and the bar colours. The old stats overlay is still on F3.

Tests: `tests/level_flow.gd` checks a pickup heals, regen stops at its cap, the horde kills a player who stands still, and (with `-- win`) that reaching the beacon wins. `tests/level_shots.gd` saves screenshots of the HUD.

## Player and combat

The player is `player/player.tscn`: collision, a `Visual` node that turns to face where you move (or where you aim while fighting), the character model with the bat in its right hand, and the over-the-shoulder camera rig (`CameraYaw` > `CameraPitch` > `SpringArm3D` > `Camera3D`). Tune the camera there. All combat numbers are constants at the top of `scripts/player.gd`.

**The weapon** rides the right hand: `Visual/Model/Skeleton/RightHand` is a BoneAttachment3D on the hand bone, and under it `WeaponSocket` holds the weapon scene (`player/weapons/bat.tscn`). Wherever an animation puts the hand, the bat goes with it. To change the grip, select `WeaponSocket` and move or rotate it in the viewport (preview an animation on the `Animations` player first to see it in a real pose). To swap weapons, replace the `Bat` child with any scene whose grip is at its origin and whose length runs along +Y. When a code pose holds the arm (no clips, the barge, between clip swings), the wrist is turned so the weapon points where that pose wants it.

![A charged swing knocks a zombie flat](docs/player-combat.png)

**The bat (left mouse button).**

| Input | Move |
| --- | --- |
| Tap | Quick swing. Keep tapping to swing back and forth (forehand, backhand). Staggers up to 3 zombies; about 3 hits kill |
| Hold | Wind up a charged swing (full after 0.9 s), release to swing. The longer the hold, the more damage, the more zombies (3 to 8) and the further they fly. Past about a third of a charge it knocks them down |
| Tap during the follow-through of a strong charged swing | Shoulder barge: a short dash forward that bowls over everything in front |

Quick swings slow you a little, charging slows you more, and a charged swing lunges you forward. Hits freeze the swing for a few hundredths of a second and shake the camera, more for heavy hits.

**How hits reach the horde.** Zombies are simulation data, not physics bodies, so a swing calls `Horde.hit_arc()`: every standing zombie inside the swing's arc and reach is hit, nearest first, whatever tier it is drawn in. A hit sets the zombie's velocity, takes health, and puts it into one of the knocked states: *staggered* (reels back for about half a second), *down* (falls on its back, lies 2 to 3.4 s, gets up) or *dead* (lies 6 s, sinks into the ground, and comes back as a fresh zombie out of sight, so the horde size stays the same). Knocked zombies slide with the hit and pass part of their speed on to anyone they run into, who stumble too, so a big hit ploughs a lane into the crowd. Standing zombies walk over lying ones. In 3D the reactions are animations (`stagger`, `fallen`) with the whole model tipping over for falls; as a billboard a lying zombie is drawn flat on the ground. Lying zombies get a 3D body before standing ones at the same distance.

**Grabs** are a hook for now: chasing zombies in arm's reach play their reaching animation, and after 0.6 s there they count as grabbing (`Horde.intGrabbing`, `Player.intGrabbers`, shown in the readout). Each one only slows you a little at the moment.

**Animation.** The player has no animations yet, so `scripts/player_pose.gd` poses the skeleton procedurally each tick: a handful of key poses (ready stance, swing wind-ups, contacts and follow-throughs, the barge) blended along timelines in `player.gd`, plus a run cycle for the legs. `tests/pose_sheet.gd` renders them side by side for checking. Real animations can replace this later without touching the combat timings.

![The player's key poses](docs/player-poses.png)

**The model.** `tools/player_importer.gd` turns the model in `player/models/` into `player/player_model.tscn`, which `player.tscn` instances (so re-importing never touches the camera or tuning). Run it with `godot --headless --path . -s res://tools/import_player_cli.gd`, or open `tools/import_player.gd` in the editor and use File > Run. The player is `ThunderRock.fbx` (about 2.1 m tall, so the capsule and camera are set a little higher and further back than for a normal-sized character). It's rigged with a Mixamo skeleton in an A-pose: the importer bakes Blender's x100 export scale into the skeleton and meshes, and `PlayerPose` maps the Mixamo bone names and straightens the arms into its T-pose maths, so the same poses work on either rig. Unrigged modular Synty parts also still work: the importer skins them to the zombie rig automatically. **Materials** are set up in the editor on the meshes in `player_model.tscn`. Re-running the importer keeps any material already on a mesh of the same name, so a model update doesn't undo them; new meshes start with the FBX's own material or a plain stand-in. The FBX also carries four Mixamo animations, but they're nearly empty (two bone tracks each), so they aren't used.

Tests: `tests/combat_horde.gd` swarms a standing player and runs a scripted fight (taps, a charged swing, barges) and fails if a move lands nothing; `tests/combat_shots.gd` plays the real scene and saves screenshots of the fight.

## Animations (Animation Manager)

The editor has an **Animation Manager** panel at the bottom, next to Output. It's a self-contained addon in `addons/animation_manager/`, so it can be copied into other projects (copy the folder, then tick it in Project Settings > Plugins). It works in three steps:

1. **Extract.** Pick a model (FBX, GLB, Blend or a scene; Mixamo "without skin" downloads are fine, e.g. dropped in `animations/source/`). The panel lists the animations inside it. Tick the ones to keep, give each a name and a type (idle, walk, run, turn, attack, die, other), then press *Extract ticked*. Each one becomes a clip in `animations/clips/`. Clips are stored rig-free: every humanoid bone's rotation in a standard frame (left, up, forward) plus the hips' path in metres. Any x100 armature scale from Blender is measured out, so it needs no fixing by hand.
2. **Tag.** The clip list shows every clip. You can rename a clip by double-clicking its name, which renames its file too. You can also change the type and loop flag right in the list. *Delete...* moves the selected clips' files to the system trash, after asking first, and clicking a clip opens all its tags in the Inspector: a hit time for attacks, root motion (on keeps the clip's travel, off plays it on the spot), and the ground speed it was made for.
3. **Assign.** Pick a scene with a rig (the player, a zombie), tick clips and press *Assign ticked*. Each clip is retargeted to that skeleton and stored in the scene's `tagged` animation library (`<scene folder>/animations/<scene>_tagged.tres`), on its AnimationPlayer. If the scene has none, one called `Animations` is added. *Remove selected...* takes the animations selected under *On this rig* back off it, after asking first. The clips stay in the library. Tags travel along as metadata on each Animation (`clip_type`, `hit_time`, `move_speed`), plus a `hit` marker for attacks, so game code can ask for "a walk" instead of a file name.

The **Preview** column plays whatever is selected: a row in the model's list before you extract it, a clip in the library (played from its source model), or an animation already on the rig. A rig with no meshes, like a Mixamo "without skin" download, is drawn as a stick figure. Drag its scrub bar to step through. When a library clip is shown, pause on the frame where the attack connects and press *Set hit here* to save its hit time (then assign it again to update rigs).

Bones are matched to Godot's humanoid profile by name. Mixamo, Synty/Unreal and Godot-retargeted names all work, so Mixamo clips play on the Synty zombies and the other way round. No shared or default bone map is needed: clips are stored against Godot's standard humanoid bones. A bone map is only for a rig whose names aren't recognised; the panel says when that happens. *Make map* writes its best guess as a `BoneMap` you can correct in the Inspector, then pick it in the panel. Retargeting lines each bone up with the direction the source bone had at rest, so a T-pose clip drives an A-pose rig (like ThunderRock) without the arms ending up wrong. It scales the hips' movement by leg length. The clips folder, bone-map folder and the list of types are in Project Settings > Animation Manager.

**The player** has an `Animations` AnimationPlayer with an empty `tagged` library (`player/animations/player_tagged.tres`). Assign clips to `player/player.tscn` and they take over:
- idle, walk and run blend by speed. Walk and run stay in step and are sped up or slowed down to match the ground speed (up to *Clip Rate Max*), so the feet don't slide.
- the clips drive the legs always. They drive the spine, the right arm and the free left arm when you're not fighting.
- Mixamo walks and runs are unarmed, so their right arm would swing the bat into the body. With the *Hold Right Arm* switch on (Player > *Weapon*), the right arm keeps the idle clip's pose while moving (or *Hold Clip*'s, e.g. a sword idle), so the bat stays out in front. The *Hold Right Arm* slider below 1 lets some of the swing back in.
- tagged attacks with a hit time replace the quick swings and the charged swing, and the hit lands on its hit time. The barge stays a code pose.

Any type the player doesn't have falls back to the code poses, so with no clips nothing changes. The choices are on the Player node in the Inspector, under *Animation Clips*: which clip to use for each type (empty = the first one tagged) and attack speed. The bat's grip is the `WeaponSocket` node.

Tests: `tests/anim_retarget.gd` extracts the zombie walk, puts it on the raw ThunderRock FBX (through its x100 armature), extracts it back out and puts it on the player. It checks that every bone points the same way as the source at every frame (it does, to 0.00°). `tests/player_clips_shots.gd` gives the player the zombie's walk, idle and reach as clips and saves screenshots.

![Animation Manager panel](docs/animation-manager.png)

## Zombie models and textures

Every zombie shares one rig, so any model skinned to that rig can join the horde. Each zombie picks a model at random (by weight). All zombies use one texture, and each gets its own clothing colours from a shader tint, so variety costs nothing in the sprite bakes.

**Colour tints.** The first texture in `zombies/textures/` is the one every zombie wears. Any other textures there are treated as recolours of it: the importer compares them and finds the flat colour areas the models use that change colour (for the biker: trousers, shirt and vest). Those become up to 3 tint groups, stored in `zombies/materials/zombie_body.tres` with a small id map (`tint_ids.res`, 64 KB). Each zombie picks a colour per group from the colours the textures use, blended a little and made slightly lighter or darker. Areas that only get lighter or darker between textures, like the skin, are left alone, and so are picture decals (numbers, patterns), which a tint can't swap. To tune the result, edit `tint_variation` or the colours on the body material. The shader code is `shaders/zombie_tint.gdshaderinc`, shared by the 3D zombies and the sprites, so a zombie keeps its colours when it changes tier.

To add or change zombies:

1. Drop models (`.fbx`, `.glb`, `.gltf` or `.blend`) in `zombies/models/` and textures (`.png`) in `zombies/textures/`.
2. Open `zombies/sprite_baker.tscn`, press F6 and click **Import zombies** (or open `tools/import_zombies.gd` and use File > Run). It writes one `ZombieVariant` per model in `zombies/variants/`, the body material and tint groups in `zombies/materials/`, and the roster `zombies/zombie_roster.tres`. From the command line: `godot --headless --path . -s res://tools/import_zombies_cli.gd` (add `-- --rebuild` to also regenerate the animations, `zombie.tscn` and `sprite_baker.tscn`).
3. On the same screen, set the sprite size if you like and click **Bake and save**. It photographs every model and saves `zombies/baked/zombie_sprites.res`, which the mid and far tiers use. The game never bakes by itself: it always uses the saved bake, and warns in the Output panel if the bake is missing or has a different number of models from the roster. Running the baker scene doesn't bake until you click the button (for a command-line bake, run it with `-- --bake`).

The pieces:

| File | What it is |
| --- | --- |
| `zombies/zombie.tscn` | Base zombie: CharacterBody3D (collision layer 2), capsule, `Model` > `GeneralSkeleton` > `Body`, and an AnimationPlayer with the shared library |
| `zombies/animations/zombie_animations.tres` | Walk, idle and reach, generated in code by `tools/zombie_animations.gd` because the model came without animations. Tracks target `%GeneralSkeleton`, so animations from a Godot humanoid-retargeted import play here unchanged |
| `zombies/sprite_baker.tscn` | SubViewport with a transparent background and its own WorldEnvironment, an orthographic camera and one zombie, drawn unlit |
| `zombies/zombie_roster.tres` | The list of models the horde picks from, and the shared body material |

**Sprite size.** The baker screen has two settings, with the sizes they give shown next to them: **Cell height** (pixels per cell, top to bottom; the width follows at 2:3, so 96 gives 64 × 96) and **In-game scale** (how big the sprites are drawn in game, height and width together: 1 matches the 3D zombie, 1.1 is 10% bigger). They start from the saved bake, so they show what the game uses. Both are saved in the bake when you click Bake and save, and the horde sizes its billboards and far triangles from it. The `intCellHeight` and `fltSpriteScale` exports on the SpriteBaker node are only the starting values when there is no saved bake yet.

**Sprite bakes.** Each model gets two small sheets of cells (64 × 96 px by default, covering 2 m of height):

| Row | Cells |
| --- | --- |
| 0 | front walk cycle (8 frames), side view (still), rear view (still) |
| 1 | slightly turned walk cycle (8 frames), 2 reaching poses for the far triangles |

The turned and side views are mirrored in the shader for the other side. One sheet holds colour (DXT5; its alpha also carries the tint group), the other holds normals (BC5), so the sprites are lit by the scene's sun and sky like the 3D zombies. That's about 320 KB per model, so 20 models come to about 6.5 MB.

### Boss zombies

A few zombies in the horde are bosses: bigger, slower, tougher, and killing one gives the player health back. Their settings are on the **Horde** node in `main.tscn`, under **Bosses**: `intBossCount` (how many of the horde are bosses), `fltBossScale` and `fltBossScaleVariation` (how much bigger they're drawn), `fltBossHealth`, `fltBossSpeed`, `fltBossKnockback` (share of a hit's knock they take), `bolBossKnockdown` (whether charged swings and barges floor them; otherwise they only stagger) and `fltBossKillHeal`. Bosses also keep more room around them, stop and grab from further away, and get hit from further away to match their size. The Horde emits `boss_killed(vc3Position, fltHealed)`.

**Boss models.** Put them in `zombies/models/bosses/`, run the baker scene and press **Import zombies**: they become variants in `zombies/variants/bosses/`, listed in `zombies/boss_roster.tres`. They're bound to the same shared skeleton as the other zombies, so they need the zombie rig's bone names; a model whose own rig is taller keeps its size through the variant's `fltModelScale` (set at import, editable). The import report warns about missing bones or different proportions. Until there are boss models, bosses are the normal models scaled up.

**Boss sprites.** Bosses are drawn bigger, so their billboards and far triangles come from their own bake with bigger cells: on the baker screen, set **Boss cell height** (default 160 px, about 1.6x the normal 96) and press **Bake bosses**. It saves `zombies/baked/boss_sprites.res`. The camera frames tall boss models automatically (`fltBossCaptureHeight` 0 on the SpriteBaker node), or set a height. From the command line: `-- --bake-bosses`.

## Terrain

The simulation stays 2D, but the flow field bakes a ground height for every 1 m cell by raycasting the level's collision at startup. Neighbouring cells only connect when the height step is 0.5 m or less, so ramps and stairs are walkable while ledges and walls block. Slopes steeper than 50° are blocked too. Zombies take their height from the cell under them, eased so steps look smooth. The test arena has a 3 m terrace with a staircase and a ramp.

![Zombies on the terrace and stairs](docs/terrain-terrace.png)

Stairs need a ramp collision shape under the visible steps (see `_make_slope` in `scripts/test_level.gd`); the bake then sees a smooth slope.

## Running it

Open the folder in Godot 4.7 or later and press F5. Click the window to capture the mouse.

| Key | Action |
| --- | --- |
| WASD / Shift | Move / sprint |
| Mouse | Look (over-the-shoulder camera) |
| Left mouse | Tap: quick swing. Hold: charged swing. Tap right after a strong charged swing: shoulder barge |
| Esc | Release the mouse |
| `=` / `-` | Add or remove 100 zombies |
| `[` / `]` | Lower or raise the cap on full 3D zombies |
| F2 | Colour zombies by tier: red 3D, yellow sprites, blue far triangles |
| V | Toggle vsync, to see uncapped FPS |
| F3 | Hide the stats readout |

The readout at the top left shows FPS, how many zombies are in each tier, the fight (swings, hits, kills, zombies knocked down or grabbing you, charge) and how much CPU time the horde takes each frame.

## How the horde works

Zombies are plain data in packed arrays (`scripts/horde.gd`), not nodes. Each zombie has a position, velocity, heading, speed and walk phase.

**Movement.** A flow field (`scripts/flow_field.gd`) stores, for every 1 m cell of the arena, the direction toward the player around obstacles. It is rebuilt on a background thread when the player moves into a new cell, so a zombie only reads the cell under its feet and the cost doesn't grow with crowd size. Zombies push apart from neighbours with a spatial hash. The work is tiered by distance from the player: within 12 m zombies update every frame, check up to 8 neighbours and queue behind the zombie in front; mid-range zombies decide every other frame with a lighter check; zombies beyond 55 m (`fltThinkLessRadius`, separate from the visual swap to triangles) just follow the field, a quarter of them deciding each frame. In between decisions every zombie keeps walking with its last velocity, so all of them move smoothly every frame. That keeps about 1 m of personal space near the player without the whole horde paying for it. Chasing zombies slow down over the last metre and stop 1.3 m from the player instead of piling in. In the crowd, a zombie with someone right in front walks on at that zombie's speed (so a queue moves as a whole and stands still when the front stands still), and won't step into a patch of ground that is fuller than its own. Pushing apart is done as a capped velocity, not a jump in position, and small overlaps in a settled crowd are left alone, so a crowd packed around a standing player stands still instead of twitching. Zombies also get shoved aside (again as a velocity) when the player pushes through, which slows the player down. `tests/judder_horde.gd` measures this: it surrounds a standing (or, with `-- --walk`, walking) player and reports how often nearby zombies reverse direction from one frame to the next. Zombies more than 35 m from the player mill around slowly, and some just stand, until you come close. Chasing zombies within 6 m turn to face the player even when they're stuck in the crowd.

**Three render tiers by distance from the camera.**

![Tiers coloured with F2](docs/horde-prototype-tiers.png)

| Tier | Distance | How it's drawn |
| --- | --- | --- |
| Near | under 9 m, closest 32 only | Full 3D `zombie.tscn` from a fixed pool, animation seeked to the zombie's walk phase |
| Mid | 9 to 55 m | Billboards from a flipbook atlas (8 view angles × 8 walk frames), one MultiMesh, one draw call |
| Far | beyond 55 m | One triangle each, carrying a posed zombie image (facing you, arms reaching) from the atlas. The triangle's tip drifts gently so they look idle but restless, and they grow slightly with distance so they still read in the fog. One MultiMesh |

All tiers share the zombie's position, heading and walk phase, so a zombie keeps its stride when it changes tier. Zombies swap to 3D inside 9 m (`fltNearRadius`) but only back to billboards beyond 11 m (`fltNearExitRadius`), so zombies hovering at the edge don't flip back and forth. When more than 32 are in range, a zombie that already has a 3D body counts as 1.5 m closer (`fltNearCapMargin`), so two zombies at about the same distance don't trade the last body every frame. `tests/tier_flips_horde.gd` counts how often zombies get a new 3D body around a standing or walking player.

**Tier changes fade.** There is no alpha blending: while a zombie changes tier it is drawn by both tiers, and a fine fixed screen pattern decides which of the two draws each pixel, moving from one to the other (`shaders/zombie_dither.gdshaderinc`). Depth stays correct and nothing needs sorting. A zombie entering or leaving the 3D range cross-fades between body and billboard over 0.25 s (`fltNearFadeTime`); its pool slot stays in use until the fade-out ends. Between 55 and 59 m (`fltMidRadius` plus `fltMidFadeBand`) zombies fade from billboard to far triangle with distance.

**Blob shadows.** Zombies cast no real shadows. Every simulated zombie, in every tier, has a soft dark disc under it instead, all in one MultiMesh (`shaders/zombie_blob.gdshader`), so near and far zombies look the same. The script only writes each disc's x and z; the shader looks up the ground height and slope there in a texture of the flow field's ground grid, so the disc lies flat on ramps and on each stair. Size is `BLOB_SIZE`; darkness and softness are uniforms on the shader.

The sprites come from the saved bake described under [Zombie models and textures](#zombie-models-and-textures), one texture-array layer per look, so each sprite matches the 3D zombie it replaces.

![Mid sprites and far posed triangles](docs/horde-far-tiers.png)

## Performance

Measured with the headless benchmark (`godot --headless --path . -s res://tests/bench_horde.gd`), which runs 20 simulated seconds with a crowd forming around a player walking in a circle, plus a worst case where every zombie chases a player standing still. These are CPU costs per frame for the horde script only, on a 4-core cloud machine:

| Scenario | Simulation | Tier pass | Total |
| --- | --- | --- | --- |
| 600, circling | 1.7 ms | 0.6 ms | 2.3 ms |
| 1,200, circling | 3.3 ms | 1.0 ms | 4.3 ms |
| 2,400, circling | 6.4 ms | 1.7 ms | 8.1 ms |
| 2,000, all chasing a standing player | 9.7 ms | 1.3 ms | 11.0 ms |

Blob shadows and the tier cross-fades add about 0.1 to 0.5 ms to the tier pass (2,400 zombies: 1.6 ms to 2.2 ms). Before the behaviour tiers, the all-chasing case cost about 19 ms of simulation. The machine is shared, so numbers move by about 20% between runs.

The flow field rebuild takes about 130 ms on a background thread and doesn't block frames.

GPU cost hasn't been measured on real hardware yet; the screenshots come from a software renderer. The near tier is the expensive part on the GPU: 32 skinned zombies (no longer casting shadows). Use `[` and `]` in game to try a different cap.

If the simulation becomes the bottleneck past a couple of thousand zombies, the loop in `Horde._simulate` is the part to port to C# or a GDExtension; the data layout already suits that.

## Code style

Variables use type-prefixed camelCase: `str` String, `int` int, `flt` float, `bol` bool, `vc2` Vector2, `vc3` Vector3, `dic` Dictionary, `col` Color, `trn` Transform or Basis, `nod` nodes, `res` resources, `obj` other objects and own non-node classes. Arrays (including packed arrays) take the element's prefix and end in `Array`, for example `vc2PosArray`. Private members keep a leading underscore (`_objRng`). Function names, signal names, constants and shader uniforms keep their usual Godot style.

## Layout

```
project.godot
scenes/main.tscn            entry scene: environment, sun, level, player, horde
scripts/scene_defaults.gd   fallback WorldEnvironment and Sun
scripts/main.gd             links the scene's nodes, HUD, input map
scripts/test_level.gd       builds the default test level (fallback / regeneration)
scripts/player.gd           stand-in player and shoulder camera
scripts/player_clips.gd     layers tagged clips over the player's code poses
addons/animation_manager/   Animation Manager editor panel (extract, tag, assign, retarget)
animations/clips/           extracted clips (HumanoidClip resources)
player/animations/          the player's tagged animation library
scripts/horde.gd            crowd simulation and tier rendering
scripts/flow_field.gd       threaded Dijkstra flow field with height bake
zombies/zombie.tscn         base zombie scene (zombie.gd)
zombies/sprite_baker.tscn   baker screen: import zombies, sprite size, bake (sprite_baker.gd)
zombies/zombie_roster.tres  models to pick from, and the body material
zombies/materials/          body material and tint group id map
zombies/models/, textures/  source art
zombies/baked/              saved sprite bake
tools/import_zombies.gd     editor script: import models and textures
tools/zombie_importer.gd    the importer itself
tools/zombie_animations.gd  generates walk, idle and reach
shaders/zombie_body.gdshader       3D zombies
shaders/zombie_billboard.gdshader  mid sprites
shaders/zombie_far.gdshader        far triangles
shaders/zombie_blob.gdshader       blob shadows
shaders/zombie_dither.gdshaderinc  dithered cross-fade between tiers
shaders/zombie_bake.gdshader       used by the sprite baker
shaders/zombie_tint.gdshaderinc    clothing tint shared by all of them
tests/bench_horde.gd        headless simulation benchmark
tests/make_main_scene.gd    adds any missing setup nodes to main.tscn
```
