class_name SpriteBake
extends Resource
## A saved sprite bake: one image per zombie look, in the layout described
## in sprite_baker.gd. Saved as images (not a texture) so they keep their
## compressed format on disk whatever GPU did the baking.

@export var layers: Array[Image] = []


func to_texture() -> Texture2DArray:
	if layers.is_empty():
		return null
	var tex := Texture2DArray.new()
	if tex.create_from_images(layers) != OK:
		return null
	return tex
