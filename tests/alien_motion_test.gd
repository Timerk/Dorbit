extends SceneTree
## Aliens lean into turns and burn their drives without moving the body that AI,
## aim, collision and the network use.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const STEP := 1.0 / 60.0

var checks := 0
var failures := 0


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


## Flies a circle: positive `rate` turns left. Returns the final motion state.
func fly(kind: String, rate: float, still: bool = false, frames: int = 240, repeats: int = 1) -> AlienMotion:
	var motion := AlienMotion.new(kind)
	var pose := Transform3D.IDENTITY
	var speed: float = Alien.TYPES[kind]["speed"]
	for frame in frames:
		pose.basis = pose.basis.rotated(Vector3.UP, rate * STEP)
		pose.origin -= pose.basis.z * speed * STEP
		for repeat in repeats:
			motion.advance(pose, still, STEP / repeats)
	return motion


func run() -> void:
	var left := fly("Scout", 0.9)
	var right := fly("Scout", -0.9)
	check(left.attitude().x.y > 0.3 and right.attitude().x.y < -0.3, "A fighter drops the wing on the inside of its turn")
	check(left.bend.x < 0.0 and right.bend.x > 0.0, "The plume swings out of the turn")
	check(left.throttle > 0.6 and left.throttle <= 1.0, "Cruising opens the throttle")
	check(absf(fly("Scout", 0.9, false, 240, 4).bank - left.bank) < 0.08, "Fast displays repeat physics poses without changing the lean")
	var previous := 1.0
	for kind: String in ["Skirmisher", "Raider", "Warden", "Overlord", "Siegebreaker"]:
		var bank := fly(kind, 0.9).bank
		check(bank > 0.0 and bank < previous, kind + " leans less than the lighter type before it")
		previous = bank
	var quick := fly("Skirmisher", 0.9, false, 24).bank / fly("Skirmisher", 0.9).bank
	var slow := fly("Warden", 0.9, false, 24).bank / fly("Warden", 0.9).bank
	check(quick > slow + 0.2, "Heavy hulls roll in later")

	var level := fly("Scout", 0.9, true)
	check(level.attitude().is_equal_approx(Basis.IDENTITY) and level.throttle > 0.6, "Reduced motion keeps the hull level and the drives lit")

	# Strafing with a fixed heading, as aliens do around a target.
	var strafe := AlienMotion.new("Scout")
	for frame in 120:
		strafe.advance(Transform3D(Basis.IDENTITY, Vector3.LEFT * 20.0 * frame * STEP), false, STEP)
	check(strafe.attitude().x.y > 0.15, "Strafing left leans left")
	strafe.advance(Transform3D(Basis.IDENTITY, Vector3(900, 0, 0)), false, STEP)
	check(absf(strafe.bank) < 0.01 and is_equal_approx(strafe.throttle, AlienMotion.IDLE), "A respawn or correction starts level at idle")

	# The live alien: only the artwork leans.
	for kind: String in ["Scout", "Bulwark", "Wisp"]:
		var alien := Alien.new()
		alien.kind = kind
		root.add_child(alien)
		alien.set_physics_process(false)
		var rest := alien.model.scale
		for frame in 90:
			alien.rotate_y(0.8 * STEP)
			alien.position -= alien.basis.z * alien.tuning()["speed"] * STEP
			var body := alien.transform
			alien._process(STEP)
			if alien.transform != body or not (alien.get_child(0) as CollisionShape3D).transform.is_equal_approx(Transform3D.IDENTITY):
				check(false, kind + " presentation moved the body")
				break
		check(alien.model.basis.x.y > 0.02 and alien.model.position == Vector3.ZERO, kind + " artwork banks in place")
		check(alien.model.scale.is_equal_approx(rest), kind + " keeps its size while banking")
		var drive := alien.model.get_node_or_null("Drive") as AlienDrive
		check((drive != null) == AlienDrive.NOZZLES.has(kind), kind + " has drives only where nozzles are known")
		if drive != null:
			check(is_equal_approx(drive.get_instance_shader_parameter("throttle"), alien._motion.throttle), kind + " plume follows the inferred thrust")
		alien.free()

	# Head-on, a level Skirmisher is a thin line; at range it shows its upper plates.
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var skirmisher := Alien.new()
	skirmisher.kind = "Skirmisher"
	root.add_child(skirmisher)
	skirmisher.set_physics_process(false)
	var tilts: Array[float] = []
	for distance: float in [145.0, 85.0, 30.0]:
		camera.position = Vector3.FORWARD * distance
		skirmisher._motion.reset()
		skirmisher._process(STEP)
		tilts.append(rad_to_deg(skirmisher.model.basis.orthonormalized().get_euler().x))
	check(tilts[0] < -11.0 and tilts[1] < -4.0 and tilts[1] > -8.0 and absf(tilts[2]) < 0.5, "The Skirmisher shows its wings at range and levels out during the approach")
	check(skirmisher.transform == Transform3D.IDENTITY, "The Skirmisher's aim and collision stay level")
	skirmisher.free()
	camera.free()
	print("Alien motion: %d passed, %d failed" % [checks - failures, failures])
	quit(0 if failures == 0 else 1)
