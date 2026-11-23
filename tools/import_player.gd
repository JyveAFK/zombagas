@tool
extends EditorScript
## Editor entry point: open this script and use File > Run (Ctrl+Shift+X) to
## rebuild res://player/player_model.tscn from res://player/models/.


func _run() -> void:
	print(PlayerImporter.import_player())
	EditorInterface.get_resource_filesystem().scan()
