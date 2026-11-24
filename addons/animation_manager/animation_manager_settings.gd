@tool
class_name AnimationManagerSettings
extends RefCounted
## The Animation Manager's settings, kept in Project Settings under
## "animation_manager/" so each project can use its own folders and clip
## types. The plugin adds them with these defaults when it is enabled.

const KEY_CLIPS_DIR := "animation_manager/folders/clips"
const KEY_BONE_MAPS_DIR := "animation_manager/folders/bone_maps"
const KEY_TYPES := "animation_manager/clips/types"
const DEFAULT_CLIPS_DIR := "res://animations/clips"
const DEFAULT_BONE_MAPS_DIR := "res://animations/bone_maps"
const DEFAULT_TYPES: Array[String] = ["idle", "walk", "run", "turn", "attack", "die", "other"]


static func register() -> void:
	_add(KEY_CLIPS_DIR, DEFAULT_CLIPS_DIR, TYPE_STRING, PROPERTY_HINT_DIR, "")
	_add(KEY_BONE_MAPS_DIR, DEFAULT_BONE_MAPS_DIR, TYPE_STRING, PROPERTY_HINT_DIR, "")
	_add(KEY_TYPES, PackedStringArray(DEFAULT_TYPES), TYPE_PACKED_STRING_ARRAY, PROPERTY_HINT_NONE, "")


## Where extracted clips are saved.
static func clips_dir() -> String:
	return String(ProjectSettings.get_setting(KEY_CLIPS_DIR, DEFAULT_CLIPS_DIR))


## Where "Save auto map" puts bone maps.
static func bone_maps_dir() -> String:
	return String(ProjectSettings.get_setting(KEY_BONE_MAPS_DIR, DEFAULT_BONE_MAPS_DIR))


## The clip types to tag with, in list order.
static func types() -> Array[String]:
	var strOutArray: Array[String] = []
	for strType in ProjectSettings.get_setting(KEY_TYPES, PackedStringArray(DEFAULT_TYPES)):
		strOutArray.append(String(strType))
	if strOutArray.is_empty():
		strOutArray.assign(DEFAULT_TYPES)
	return strOutArray


static func _add(strKey: String, varDefault: Variant, intType: int, intHint: int, strHint: String) -> void:
	if not ProjectSettings.has_setting(strKey):
		ProjectSettings.set_setting(strKey, varDefault)
	ProjectSettings.set_initial_value(strKey, varDefault)
	ProjectSettings.add_property_info({"name": strKey, "type": intType, "hint": intHint, "hint_string": strHint})
