extends SceneTree
## Leader, target, formation and steering choices shared by the playtest bot's
## wingman mode and the offline AI wingman.

## Loaded beside this script so it also resolves when run against an exported pack.
var TestProfile: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("test_profile.gd"))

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
	check(WingmanBrain.choose_leader(bot, [bot, far, near], null) == near, "The wingman follows the nearest other pilot, never itself")
	check(WingmanBrain.choose_leader(bot, [bot, far, near], far) == far, "A leader stays chosen while it remains eligible")
	far.set_meta("docked", true)
	check(WingmanBrain.choose_leader(bot, [bot, far, near], far) == near, "A docked leader is replaced")
	near.alive = false
	check(WingmanBrain.choose_leader(bot, [bot, far, near], null) == null, "Destroyed and docked pilots cannot lead")
	near.alive = true
	near.map_id = 1
	check(WingmanBrain.choose_leader(bot, [bot, near], null) == null, "Pilots on another map cannot lead")
	near.map_id = 0

	var close := alien(Vector3(0, 0, -150))
	var distant := alien(Vector3(0, 0, -350))
	var outside := alien(Vector3(0, 0, -900))
	check(WingmanBrain.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0) == close, "The wingman attacks the alien nearest its leader")
	check(WingmanBrain.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0, distant) == distant, "The wingman keeps its current target while it stays in range")
	distant.position = Vector3(0, 0, -480)
	check(WingmanBrain.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0, distant) == distant, "A target just beyond the engage radius is kept")
	distant.position = Vector3(0, 0, -520)
	check(WingmanBrain.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0, distant) == close, "A target that strays well beyond the radius is dropped")
	distant.position = Vector3(0, 0, -350)
	close.returning = true
	check(WingmanBrain.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0) == distant, "Returning aliens are not attacked")
	distant.alive = false
	check(WingmanBrain.choose_enemy(Vector3.ZERO, [outside, distant, close], 400.0) == null, "Aliens beyond the engage radius are ignored")

	# Forward is -Z, so the right wing of an unrotated leader is +X and behind is +Z.
	var wing := WingmanBrain.wing_position(Vector3(10, 5, 20), 0.0)
	check(wing.is_equal_approx(Vector3(10, 5, 20) + WingmanBrain.WING_OFFSET), "Formation sits off the right wing, behind the leader")
	var turned := WingmanBrain.wing_position(Vector3.ZERO, PI / 2.0)
	check(turned.is_equal_approx(WingmanBrain.WING_OFFSET.rotated(Vector3.UP, PI / 2.0)) and turned.x > 0.0 and turned.z < 0.0,
		"Formation turns with the leader's heading")
	check(WingmanBrain.wing_position(Vector3.ZERO, 0.0, Vector3(30, 0, -20)).is_equal_approx(Vector3(30, 0, -20)), "A custom formation offset applies in the leader's frame")

	check(WingmanBrain.movement(["forward", "boost"]).is_equal_approx(Vector3(0, 0, -1)), "Forward moves along -Z, as the forward key does")
	check(WingmanBrain.movement(["backward"]).is_equal_approx(Vector3(0, 0, 1)) and WingmanBrain.movement(["strafe_right"]).is_equal_approx(Vector3(1, 0, 0)), "Backward and strafe match the player's keys")
	check(WingmanBrain.movement([]).is_zero_approx(), "No actions hold still")

	# think(): the decisions both wingmen act on.
	var brain := WingmanBrain.new()
	var leader := pilot(Vector3(0, 0, 0))
	var wingman := pilot(Vector3(300, 0, 0))
	check(brain.think(wingman, [wingman], [], 0.1, null).is_empty() and brain.leader == null and brain.enemy == null, "Alone, think() asks for nothing and leaves the choice to its caller")
	var far_actions := brain.think(wingman, [leader, wingman], [], 0.1, null)
	check(brain.leader == leader and brain.enemy == null and far_actions == ["forward", "boost"], "Far from formation, the wingman boosts back to its leader")
	check(wingman.pending_look.x > 0.0, "It turns toward the wing position, as the mouse would")
	wingman.position = WingmanBrain.wing_position(leader.position, 0.0)
	wingman.pending_look = Vector2.ZERO
	check(brain.think(wingman, [leader, wingman], [], 0.1, null).is_empty(), "In formation beside a stationary leader it holds position")
	var target := alien(Vector3(0, 0, -150))
	var attack := brain.think(wingman, [leader, wingman], [target], 0.1, null)
	check(brain.enemy == target and attack == ["strafe_right"], "An alien near the leader is attacked, circling inside the engagement band")
	target.position = Vector3(0, 0, -300)
	wingman.position = Vector3(0, 0, -280)
	check(brain.think(wingman, [leader, wingman], [target], 0.1, brain.enemy) == ["backward"], "Too close, it backs off")
	target.position = Vector3(0, 0, -390)
	wingman.position = Vector3(0, 0, 200)
	check(brain.think(wingman, [leader, wingman], [target], 0.1, brain.enemy) == ["forward", "boost"], "Far away, it boosts toward the target")
	var stray := alien(Vector3(900, 0, 0))
	wingman.position = Vector3(800, 0, 0)
	brain.think(wingman, [leader, wingman], [stray], 0.1, null)
	check(brain.enemy == stray, "It defends itself against an alien within laser range")

	# Arrival easing (offline wingman): coast in fast, thrust when slow.
	var easing := WingmanBrain.new()
	easing.arrive = true
	easing.boost_distance = 80.0
	var escort := pilot(WingmanBrain.wing_position(leader.position, 0.0) + Vector3(0, 0, 100))
	escort.velocity = Vector3(0, 0, -90)
	check(easing.think(escort, [leader, escort], [], 0.1, null).is_empty(), "Arriving faster than it needs, the wingman eases off instead of overshooting")
	escort.velocity = Vector3.ZERO
	escort.position = WingmanBrain.wing_position(leader.position, 0.0) + Vector3(0, 0, 200)
	check(easing.think(escort, [leader, escort], [], 0.1, null) == ["forward", "boost"], "Slow and far from its slot, it boosts in")
	escort.position = WingmanBrain.wing_position(leader.position, 0.0) + Vector3(0, 0, 70)
	check(easing.think(escort, [leader, escort], [], 0.1, null) == ["forward"], "Near its slot it closes without boost")

	print("Wingman brain checks: %d assertions, %d failures" % [checks, failures])
	for node in made:
		node.free()
	quit(0 if failures == 0 else 1)
