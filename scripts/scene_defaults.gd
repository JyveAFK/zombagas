class_name SceneDefaults
extends RefCounted
## Default setup nodes for the test arena.
##
## main.tscn already contains these, so this is only used to regenerate that
## scene (tests/make_main_scene.gd) or as a fallback if a node gets deleted.


static func make_world_environment() -> WorldEnvironment:
	var resSkyMaterial := ProceduralSkyMaterial.new()
	resSkyMaterial.sky_top_color = Color(0.17, 0.19, 0.25)
	resSkyMaterial.sky_horizon_color = Color(0.55, 0.45, 0.38)
	resSkyMaterial.ground_horizon_color = Color(0.36, 0.31, 0.27)
	resSkyMaterial.ground_bottom_color = Color(0.1, 0.1, 0.1)
	var resSky := Sky.new()
	resSky.sky_material = resSkyMaterial

	var resEnvironment := Environment.new()
	resEnvironment.background_mode = Environment.BG_SKY
	resEnvironment.sky = resSky
	resEnvironment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	resEnvironment.ambient_light_energy = 0.7
	resEnvironment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	resEnvironment.glow_enabled = true
	# Fog sells the distance and hides the far tier's simplicity.
	resEnvironment.fog_enabled = true
	resEnvironment.fog_light_color = Color(0.45, 0.4, 0.36)
	resEnvironment.fog_density = 0.008
	resEnvironment.fog_sky_affect = 0.5
	var nodWorldEnvironment := WorldEnvironment.new()
	nodWorldEnvironment.name = "WorldEnvironment"
	nodWorldEnvironment.environment = resEnvironment
	return nodWorldEnvironment


static func make_sun() -> DirectionalLight3D:
	var nodSun := DirectionalLight3D.new()
	nodSun.name = "Sun"
	nodSun.rotation_degrees = Vector3(-32, -40, 0)
	nodSun.light_color = Color(1.0, 0.82, 0.66)
	nodSun.light_energy = 1.1
	nodSun.shadow_enabled = true
	nodSun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	nodSun.directional_shadow_max_distance = 40.0
	return nodSun
