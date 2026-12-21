extends SceneTree
## Leader, target and formation choices of the playtest bot's wingman mode.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

const Bot := preload("res://tools/flight_bot.gd")

var failures: int = 0
var checks: int = 0
var made: Array[Node] = []


func _initialize() -> void:
	if not TestProfile.guard(self):
		return
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func pilot(position: Vector3) -> Pilot:
	var ship := Pilot.new()
	ship.render_enabled = false
	ship.position = position
	made.append(ship)
	return ship


func alien(position: Vector3) -> Alien:
	var enemy := Alien.new()
	enemy.render_enabled = false
	enemy.position = position
	made.append(enemy)
	return enemy


func run() -> void:
	var bot := pilot(Vector3.ZERO)
	var near := pilot(Vector3(80, 0, 0))
	var far := pilot(Vector3(400, 0, 0))
	check(Bot.choose_leader(bot, [bot, far, near], null) == near, "The bot follows the nearest other pilot, never itself")
	check(Bot.choose_leader(bot, [bot, far, near], far) == far, "A leader stays chosen while it remains eligible")
	far.set_meta("docked", true)
	check(Bot.choose_leader(bot, [bot, far, near], far) == near, "A docked leader is replaced")
	near.alive = false
	check(Bot.choose_leader(bot, [bot, far, near], null) == null, "Destroyed and docked pilots cannot lead")
	near.alive = true
	near.map_id = 1
	check(Bot.choose_leader(bot, [bot, near], null) == null, "Pilots on another map cannot lead")

	var close := alien(Vector3(0, 0, -150))
	var distant := alien(Vector3(0, 0, -350))
	var outside := alien(Vector3(0, 0, -900))
	check(Bot.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0) == close, "The bot attacks the alien nearest its leader")
	check(Bot.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0, distant) == distant, "The bot keeps its current target while it stays in range")
	distant.position = Vector3(0, 0, -480)
	check(Bot.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0, distant) == distant, "A target just beyond the engage radius is kept")
	distant.position = Vector3(0, 0, -520)
	check(Bot.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0, distant) == close, "A target that strays well beyond the radius is dropped")
	distant.position = Vector3(0, 0, -350)
	close.returning = true
	check(Bot.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0) == distant, "Returning aliens are not attacked")
	distant.alive = false
	check(Bot.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0) == null, "Aliens beyond the engage radius are ignored")

	# Forward is -Z, so the right wing of an unrotated leader is +X and behind is +Z.
	var wing := Bot.wing_position(Vector3(10, 5, 20), 0.0)
	check(wing.is_equal_approx(Vector3(10, 5, 20) + Bot.WING_OFFSET), "Formation sits off the right wing, behind the leader")
	var turned := Bot.wing_position(Vector3.ZERO, PI / 2.0)
	check(turned.is_equal_approx(Bot.WING_OFFSET.rotated(Vector3.UP, PI / 2.0)) and turned.x > 0.0 and turned.z < 0.0,
		"Formation turns with the leader's heading")

	print("Flight bot checks: %d assertions, %d failures" % [checks, failures])
	for node in made:
		node.free()
	quit(0 if failures == 0 else 1)
