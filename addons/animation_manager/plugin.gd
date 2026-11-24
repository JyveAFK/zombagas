@tool
extends EditorPlugin
## Adds the Animation Manager panel (bottom of the editor, next to Output).

var _nodDock: EditorDock


func _enter_tree() -> void:
	AnimationManagerSettings.register()
	_nodDock = preload("res://addons/animation_manager/animation_manager_dock.gd").new()
	add_dock(_nodDock)


func _exit_tree() -> void:
	if _nodDock:
		remove_dock(_nodDock)
		_nodDock.queue_free()
		_nodDock = null
