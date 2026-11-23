class_name ZombieRoster
extends Resource
## Every zombie look the horde can spawn.
##
## A look ("appearance") is one model from `variants` wearing one material
## from `materials`, so 20 models x 3 textures gives 60 looks. Each zombie
## picks a model (by weight) and a material (evenly) at random.
##
## To add models or textures, drop them in res://zombies/models/ or
## res://zombies/textures/ and run the importer (tools/import_zombies.gd),
## then re-run the sprite baker scene (zombies/sprite_baker.tscn, F6) so the
## distant tiers match.

@export var variants: Array[ZombieVariant] = []
## Materials zombies pick from at random. Empty means each model keeps its
## own material_override (or the mesh's material).
@export var materials: Array[Material] = []


func material_count() -> int:
	return maxi(materials.size(), 1)


func appearance_count() -> int:
	return variants.size() * material_count()


func variant_of(appearance: int) -> ZombieVariant:
	return variants[appearance / material_count()]


func material_of(appearance: int) -> Material:
	if materials.is_empty():
		return variant_of(appearance).material_override
	return materials[appearance % material_count()]


## Pick a look at random: model by weight, material evenly.
func pick(rng: RandomNumberGenerator) -> int:
	if variants.is_empty():
		return 0
	var total := 0.0
	for v in variants:
		total += maxf(v.weight, 0.0)
	var model := variants.size() - 1
	if total <= 0.0:
		model = rng.randi_range(0, variants.size() - 1)
	else:
		var roll := rng.randf() * total
		for i in variants.size():
			roll -= maxf(variants[i].weight, 0.0)
			if roll <= 0.0:
				model = i
				break
	return model * material_count() + rng.randi_range(0, material_count() - 1)
