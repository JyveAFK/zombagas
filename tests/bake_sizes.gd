extends SceneTree
## Bakes the zombie sprites at a few cell heights (odd ones too) and checks
## each bake's sheets fit its cells, i.e. the horde would load it. Writes a
## PNG of each uncompressed colour sheet for checking by eye. Needs a display
## (in a container use xvfb-run):
##
##   xvfb-run godot --path . --rendering-method gl_compatibility -s res://tests/bake_sizes.gd -- [out_dir] [heights...]
## Nothing is saved over the game's bake.

var _strOutDir := "user://"
var _intHeightArray: Array[int] = [128, 127, 96]


func _initialize() -> void:
	var strArgArray := OS.get_cmdline_user_args()
	if strArgArray.size() > 0:
		_strOutDir = strArgArray[0]
	if strArgArray.size() > 1:
		_intHeightArray.clear()
		for intIndex in range(1, strArgArray.size()):
			_intHeightArray.append(strArgArray[intIndex].to_int())
	_run.call_deferred()


func _run() -> void:
	var intFailures := 0
	for intHeight in _intHeightArray:
		for bolCompress in [true, false]:
			var nodBaker := (load("res://zombies/sprite_baker.tscn") as PackedScene).instantiate() as SpriteBaker
			nodBaker.intCellHeight = intHeight
			nodBaker.bolCompress = bolCompress
			root.add_child(nodBaker)
			var resBake: SpriteBake = await nodBaker.bake()
			nodBaker.queue_free()
			if resBake == null:
				print("FAIL height %d: bake returned nothing" % intHeight)
				intFailures += 1
				continue
			var resSheet := resBake.resLayerArray[0]
			var strReason := SpriteBaker.unusable_reason(resBake)
			print("height %d (%s): cells %d x %d, sheet %d x %d, %s" % [intHeight,
					"compressed" if bolCompress else "uncompressed", resBake.intCellWidth, resBake.intCellHeight,
					resSheet.get_width(), resSheet.get_height(), "OK" if strReason == "" else "FAIL: " + strReason])
			if strReason != "" or resBake.albedo_texture() == null:
				intFailures += 1
			if not bolCompress:
				var resCopy := resSheet.duplicate() as Image
				resCopy.clear_mipmaps()
				resCopy.save_png(_strOutDir.path_join("bake_%d.png" % intHeight))
	print("bake_sizes: %s" % ("all OK" if intFailures == 0 else "%d failure(s)" % intFailures))
	quit(1 if intFailures > 0 else 0)
