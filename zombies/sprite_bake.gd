class_name SpriteBake
extends Resource
## A saved sprite bake: per zombie model, one colour sheet and one normal
## sheet (normal in red/green, tint group in blue), in the layout described
## in sprite_baker.gd. Saved as images (not textures) so they keep their
## compressed format on disk whatever GPU did the baking.

@export var layers: Array[Image] = []
@export var normal_layers: Array[Image] = []


func albedo_texture() -> Texture2DArray:
	return _array(layers)


func normal_texture() -> Texture2DArray:
	return _array(normal_layers)


func size_bytes() -> int:
	var total := 0
	for img in layers + normal_layers:
		total += img.get_data_size()
	return total


static func _array(images: Array[Image]) -> Texture2DArray:
	if images.is_empty():
		return null
	var tex := Texture2DArray.new()
	if tex.create_from_images(images) != OK:
		return null
	return tex
