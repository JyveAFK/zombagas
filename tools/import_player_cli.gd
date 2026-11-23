extends SceneTree
## Command-line entry point for PlayerImporter (tools/player_importer.gd):
##
##   godot --headless --path . -s res://tools/import_player_cli.gd
##
## Rebuilds res://player/player_model.tscn from the model in res://player/models/.
## In the editor, tools/import_player.gd does the same (File > Run).


func _initialize() -> void:
	print(PlayerImporter.import_player())
	quit()
