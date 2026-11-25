class_name ZombieVariant
extends Resource
## One zombie look: a skinned mesh that fits the shared zombie skeleton.
##
## All variants share one rig and one animation library, so swapping the
## mesh is all it takes to change how a zombie looks.

@export var strDisplayName := ""
## Skinned mesh built for the shared skeleton in zombie.tscn.
@export var resMesh: Mesh
## Bind poses for the mesh. Imported models come with one; leave empty to
## bind against the skeleton's rest pose.
@export var resSkin: Skin
## Optional material that overrides the mesh's own.
@export var resMaterialOverride: Material
## How big this model is drawn next to the shared zombie rig (1 = the
## rig's own size). Every model is bound to the one shared skeleton, which
## would shrink a bigger model to the normal zombie's size; the importer
## sets this from how much taller the model's own rig is, so it keeps its
## size. Applied to the 3D body and the sprite bake (rebake after changing).
@export_range(0.25, 4.0, 0.01) var fltModelScale := 1.0
## Relative chance of being picked when the horde spawns.
@export_range(0.0, 10.0, 0.1) var fltWeight := 1.0
