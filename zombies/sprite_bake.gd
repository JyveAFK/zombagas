class_name SpriteBake
extends Resource
## A saved sprite bake: per zombie model, one colour sheet and one normal
## sheet (normal in red/green, tint group in blue), in the layout described
## in sprite_baker.gd. Saved as images (not textures) so they keep their
## compressed format on disk whatever GPU did the baking.

@export var resLayerArray: Array[Image] = []
@export var resNormalLayerArray: Array[Image] = []
## Pixel size of one sprite cell.
@export var intCellWidth := 64
@export var intCellHeight := 96
## Metres one cell covers in game (the billboard and far triangle size).
@export var fltSpriteWidth := 2.0 * 64.0 / 96.0
@export var fltSpriteHeight := 2.0
## Metres of height the bake camera framed (SpriteBaker.CAPTURE_H for the
## normal zombies; more for big bosses). fltSpriteHeight / this is the
## in-game scale the sprites were baked with.
@export var fltCaptureHeight := 2.0


func albedo_texture() -> Texture2DArray:
	return _array(resLayerArray)


func normal_texture() -> Texture2DArray:
	return _array(resNormalLayerArray)


func size_bytes() -> int:
	var intTotal := 0
	for resImage in resLayerArray + resNormalLayerArray:
		intTotal += resImage.get_data_size()
	return intTotal


static func _array(resImageArray: Array[Image]) -> Texture2DArray:
	if resImageArray.is_empty():
		return null
	var resTexture := Texture2DArray.new()
	if resTexture.create_from_images(resImageArray) != OK:
		return null
	return resTexture
