extends SceneTree
## Runtime values consumed by the Python provisioning parity guard.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	var models := {}
	for id: String in Equipment.MODELS:
		var model: Dictionary = Equipment.MODELS[id]
		models[id] = {"kind": model["kind"], "family": model.get("family", "")}
	print("PROVISIONING_SCHEMA:", JSON.stringify({
		"models": models,
		"laser_ammo": Ammunition.TYPES.keys(),
		"rocket_ammo": Ammunition.ROCKETS.keys(),
		"starter_ammo": Ammunition.starter(),
	}))
	quit()
