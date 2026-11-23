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

@export var variants: Array[ZombieVariant] = []
## Body material for every model that doesn't set its own material_override.
@export var material: Material


## One "appearance" per model (kept as a separate name in case looks ever
## stop being one-to-one with models).
func appearance_count() -> int:
	return variants.size()


func variant_of(appearance: int) -> ZombieVariant:
	return variants[appearance]


func material_of(appearance: int) -> Material:
	var v := variants[appearance]
	return v.material_override if v.material_override else material


## Pick a model at random, by weight.
func pick(rng: RandomNumberGenerator) -> int:
	if variants.is_empty():
		return 0
	var total := 0.0
	for v in variants:
		total += maxf(v.weight, 0.0)
	if total <= 0.0:
		return rng.randi_range(0, variants.size() - 1)
	var roll := rng.randf() * total
	for i in variants.size():
		roll -= maxf(variants[i].weight, 0.0)
		if roll <= 0.0:
			return i
	return variants.size() - 1
