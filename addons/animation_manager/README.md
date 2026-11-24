# Animation Manager

A Godot 4.6+ editor panel for managing humanoid animations: **extract** clips from imported models, **tag** them (idle, walk, run, turn, attack, die, ...), and **assign** them to any humanoid rig, retargeted.

To install it, copy this folder to `addons/animation_manager/` in a project, then enable it in Project Settings > Plugins. The panel appears at the bottom of the editor.

- **Extract:** pick an FBX/GLB/Blend/scene and tick the animations to keep. Each one is saved as a rig-free `HumanoidClip`. Armature scale (Blender's x100) is measured out.
- **Tag:** set the type and loop flag in the list, or click a clip to set its hit time, root motion and speed in the Inspector.
- **Assign:** pick a scene with a skeleton and tick clips. They're baked for that skeleton into a `tagged` AnimationLibrary on the scene's AnimationPlayer, which is added if missing. Tags are stored as Animation metadata (`clip_type`, `hit_time`, `move_speed`, `root_motion`), with a `hit` marker for attacks.

Bones are matched to `SkeletonProfileHumanoid` by name (Mixamo, Synty/Unreal and Godot humanoid names), or by a `BoneMap` you pick. *Save auto map* writes one to edit. Retargeting lines bones up with the source's rest directions, so T-pose and A-pose rigs share clips.

Settings live in Project Settings > Animation Manager: the clips folder, the bone-map folder and the list of types.

Scripts: `humanoid_rig.gd` (bone matching, canonical frame), `humanoid_clip.gd` (clip resource), `clip_extractor.gd`, `clip_baker.gd` (retarget and assign), `animation_manager_dock.gd` (UI), `animation_manager_settings.gd`.
