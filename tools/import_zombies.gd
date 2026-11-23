@tool
extends EditorScript
## Editor entry point: open this script and use File > Run (Ctrl+Shift+X).
## Imports every model in res://zombies/models/ as a horde variant and
## updates the roster. Afterwards, run zombies/sprite_baker.tscn (F6) so the
## distant sprites include the new models.


func _run() -> void:
	print(ZombieImporter.import_models())
	EditorInterface.get_resource_filesystem().scan()
