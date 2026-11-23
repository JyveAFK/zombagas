class_name ZombieVariant
extends Resource
## One zombie look: a skinned mesh that fits the shared zombie skeleton.
##
## All variants share one rig and one animation library, so swapping the
## mesh is all it takes to change how a zombie looks.

@export var display_name := ""
## Skinned mesh built for the shared skeleton in zombie.tscn.
@export var mesh: Mesh
## Bind poses for the mesh. Imported models come with one; leave empty to
## bind against the skeleton's rest pose.
@export var skin: Skin
## Optional material that overrides the mesh's own.
@export var material_override: Material
## Relative chance of being picked when the horde spawns.
@export_range(0.0, 10.0, 0.1) var weight := 1.0
