@tool
class_name HumanoidClip
extends Resource
## One animation pulled out of a model by the Animation Manager dock (saved
## in the clips folder set in Project Settings > Animation Manager), stored
## rig-free so it can be put onto any humanoid rig. Edit the tags in the Inspector, then assign the clip
## to a rig again to update it there.
##
## The motion is kept as each humanoid bone's rotation in the canonical
## frame (X left, Y up, Z forward, see HumanoidRig) for every frame, plus
## the hips' position in metres. Assigning bakes it into a normal Animation
## for a given skeleton, with the tags as metadata ("clip_type",
## "hit_time", "move_speed") and a "hit" marker for attacks.

@export var strClipName := ""
## What the clip is for. Game code asks for clips by type ("a walk").
## The list comes from Project Settings > Animation Manager > Clips > Types.
@export var strType := "other"
@export var bolLoop := false
## On: the hips keep the clip's travel across the ground (the clip moves
## the character). Off: the travel is taken out so the clip plays on the
## spot, for code-driven movement like the player's.
@export var bolRootMotion := false
## Attacks: seconds into the clip where the hit lands (-1 = none).
@export var fltHitTime := -1.0
## Ground speed the clip was made for, metres per second (measured from
## the hips' travel, or a typical speed for clips made on the spot). The
## player scales walk and run playback by it so the feet don't slide.
@export var fltMoveSpeed := 0.0
@export_group("Source")
@export var strSourcePath := ""
@export var strSourceAnimation := ""
@export var fltLength := 0.0
@export var fltFps := 30.0

## Rig-free motion (kept in the file, not shown in the Inspector).
@export_storage var intFrames := 0
## Hip to ankle of the source rig, metres.
@export_storage var fltLegLength := 1.0
## Humanoid bone name -> Quaternion: global rest rotation, canonical frame.
@export_storage var dicRestRotations := {}
## Humanoid bone name -> Vector3: rest position, canonical frame, metres.
@export_storage var dicRestPositions := {}
## Humanoid bone name -> PackedFloat32Array: x, y, z, w per frame.
@export_storage var dicRotationTracks := {}
## Hips position per frame, canonical frame, metres.
@export_storage var vc3HipsArray := PackedVector3Array()


func _validate_property(dicProperty: Dictionary) -> void:
	if dicProperty.name == "strType":
		dicProperty.hint = PROPERTY_HINT_ENUM_SUGGESTION
		dicProperty.hint_string = ",".join(AnimationManagerSettings.types())


func rotation_at(strProfile: StringName, intFrame: int) -> Quaternion:
	var fltTrackArray: PackedFloat32Array = dicRotationTracks[strProfile]
	var intBase := clampi(intFrame, 0, intFrames - 1) * 4
	return Quaternion(fltTrackArray[intBase], fltTrackArray[intBase + 1], fltTrackArray[intBase + 2], fltTrackArray[intBase + 3])


## A sensible type from a clip's name.
static func guess_type(strName: String) -> String:
	var strLower := strName.to_lower()
	for dicGuess in [
			{"type": "die", "words": ["death", "dying", "die", "dead", "killed"]},
			{"type": "attack", "words": ["attack", "swing", "punch", "slash", "kick", "strike", "hit", "smash", "bat"]},
			{"type": "turn", "words": ["turn"]},
			{"type": "run", "words": ["run", "jog", "sprint"]},
			{"type": "walk", "words": ["walk", "stride", "stagger_walk"]},
			{"type": "idle", "words": ["idle", "breath", "stand", "wait"]}]:
		for strWord in dicGuess.words:
			if strLower.contains(strWord):
				return dicGuess.type
	return "other"


## Defaults that suit a type: walks, runs and idles loop and play on the spot.
func apply_type_defaults() -> void:
	bolLoop = strType in ["idle", "walk", "run"]
	bolRootMotion = not bolLoop
	if strType == "attack" and fltHitTime < 0.0:
		fltHitTime = fltLength * 0.4
	if fltMoveSpeed < 0.05:
		fltMoveSpeed = {"walk": 1.5, "run": 4.5}.get(strType, 0.0)
