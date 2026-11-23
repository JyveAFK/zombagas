class_name SceneDefaults
extends RefCounted
## Default setup nodes for the test arena.
##
## main.tscn already contains these, so this is only used to regenerate that
## scene (tests/make_main_scene.gd) or as a fallback if a node gets deleted.


static func make_world_environment() -> WorldEnvironment:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.17, 0.19, 0.25)
	sky_mat.sky_horizon_color = Color(0.55, 0.45, 0.38)
	sky_mat.ground_horizon_color = Color(0.36, 0.31, 0.27)
	sky_mat.ground_bottom_color = Color(0.1, 0.1, 0.1)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	# Fog sells the distance and hides the far tier's simplicity.
	env.fog_enabled = true
	env.fog_light_color = Color(0.45, 0.4, 0.36)
	env.fog_density = 0.008
	env.fog_sky_affect = 0.5
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	return world_env


static func make_sun() -> DirectionalLight3D:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-32, -40, 0)
	sun.light_color = Color(1.0, 0.82, 0.66)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 40.0
	return sun
