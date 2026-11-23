class_name ZombieRoster
extends Resource
## Every zombie model the horde can spawn.
##
## All models share one body material (shaders/zombie_body.gdshader, one
## texture). Variety between zombies of the same model comes from random
## clothing colours per zombie, applied in the shader, so it costs nothing
## in the sprite bakes.
##
## To add models, drop them in res://zombies/models/ and run the importer
## (tools/import_zombies.gd), then re-run the sprite baker scene
## (zombies/sprite_baker.tscn, F6) so the distant tiers match.

@export var resVariantArray: Array[ZombieVariant] = []
## Body material for every model that doesn't set its own material_override.
@export var resMaterial: Material


## One "appearance" per model (kept as a separate name in case looks ever
## stop being one-to-one with models).
func appearance_count() -> int:
	return resVariantArray.size()


func variant_of(intAppearance: int) -> ZombieVariant:
	return resVariantArray[intAppearance]


func material_of(intAppearance: int) -> Material:
	var resVariant := resVariantArray[intAppearance]
	return resVariant.resMaterialOverride if resVariant.resMaterialOverride else resMaterial


## Pick a model at random, by weight.
func pick(objRng: RandomNumberGenerator) -> int:
	if resVariantArray.is_empty():
		return 0
	var fltTotal := 0.0
	for resVariant in resVariantArray:
		fltTotal += maxf(resVariant.fltWeight, 0.0)
	if fltTotal <= 0.0:
		return objRng.randi_range(0, resVariantArray.size() - 1)
	var fltRoll := objRng.randf() * fltTotal
	for intIndex in resVariantArray.size():
		fltRoll -= maxf(resVariantArray[intIndex].fltWeight, 0.0)
		if fltRoll <= 0.0:
			return intIndex
	return resVariantArray.size() - 1
