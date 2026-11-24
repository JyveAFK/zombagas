# Animation Manager

A Godot 4.6+ editor panel for managing humanoid animations: **extract** clips from imported models, **tag** them (idle, walk, run, turn, attack, die, ...), and **assign** them to any humanoid rig, retargeted.

To install it, copy this folder to `addons/animation_manager/` in a project, then enable it in Project Settings > Plugins. The panel appears at the bottom of the editor.

- **Extract:** pick an FBX/GLB/Blend/scene and tick the animations to keep. Each one is saved as a rig-free `HumanoidClip`. Armature scale (Blender's x100) is measured out.
- **Tag:** rename a clip (its file too), set the type and loop flag in the list, or delete clips (to the trash, after asking).
- **Preview:** plays the selected animation, from the model before extracting, from a clip's source, or from the rig. Scrub it, and press *Set hit here* to set a clip's hit time on the right frame.
- **Tag (Inspector):** or click a clip to set its hit time, root motion and speed in the Inspector.
- **Assign:** pick a scene with a skeleton and tick clips. They're baked for that skeleton into a `tagged` AnimationLibrary on the scene's AnimationPlayer, which is added if missing. *Remove selected* takes animations back off a rig. Tags are stored as Animation metadata (`clip_type`, `hit_time`, `move_speed`, `root_motion`), with a `hit` marker for attacks.

- **Bake options** (folded under the Assign column): *Optimize* (drop keys the motion doesn't need, with max velocity, angle and precision errors), *Remove unchanged tracks* (bone tracks that never leave the rest pose) and *Compress* (with page size in KB). They work like Godot's own animation import options and apply the next time clips are assigned. Defaults: optimize and remove unchanged tracks on, compression off.

The columns run in working order: Extract, Preview, Clips, Assign. Each has a ◀ button before its title that folds it to a thin strip at the side, giving the others its room; click the strip to open it again. Folded columns are remembered per project.

Bones are matched to `SkeletonProfileHumanoid` by name (Mixamo, Synty/Unreal and Godot humanoid names), or by a `BoneMap` you pick. *Make map* writes one to edit (only needed when the panel says bones are not recognised; clips share Godot's standard humanoid bones, so there is no default map to make). Retargeting lines bones up with the source's rest directions, so T-pose and A-pose rigs share clips.

Settings live in Project Settings > Animation Manager: the clips folder, the bone-map folder, the list of types, and the bake options (also editable in the panel).

Scripts: `humanoid_rig.gd` (bone matching, canonical frame), `humanoid_clip.gd` (clip resource), `clip_extractor.gd`, `clip_baker.gd` (retarget and assign), `animation_manager_dock.gd` (UI), `animation_manager_settings.gd`.
