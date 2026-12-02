class_name OfflineWingman
extends Node
## Offline-only AI wingman: a second local Pilot that WingmanBrain flies beside
## the player in the solo encounter. It moves, fires and takes damage through
## the same Pilot and SpaceShip code as the player's ship. The sector creates it
## only for offline play and hides it whenever a session is active, so it never
## reaches the dedicated server or online clients. HUD, radar and notices label
## it as a bot, because the full game's wingmen are other pilots.

const CALLSIGN := "WINGMAN-BOT"
const LABEL := "WINGMAN-BOT / AI"
const RADAR_NAME := "Wingman-bot (AI)"
## Violet-blue, apart from human pilots' cyan and the alien hull colours.
const COLOR := Color("9d8cff")
const NOTICE := "AI wingman launched. It is a bot: the full game is multiplayer, with other pilots on a dedicated server."
const NOTICE_SECONDS := 10.0
const RELAUNCH_DELAY := 8.0
## Ahead of the player's right wing and a little above, so it stays in the
## chase camera's view while in formation.
const FORMATION := Vector3(35.0, 3.0, -25.0)
## Parked beside the outpost before START, in the opening camera's view so the
## browser build compiles its materials while warming the flight view.
const PARKED := Sector.SPAWN_POSITION + Vector3(28.0, 0.0, -14.0)

## Whether this game run already showed NOTICE.
static var notice_shown := false

var sector: Sector
var ship: Pilot
var brain := WingmanBrain.new()
var relaunch: float = 0.0
## Seconds the HUD still shows NOTICE.
var notice_time: float = 0.0


func _ready() -> void:
	brain.wing_offset = FORMATION
	ship = Pilot.new()
	ship.name = "WingmanBot"
	ship.set_meta("bot", true)
	ship.position = PARKED
	sector.add_child(ship)
	# Pilot cameras start current; the player's view stays in charge.
	ship.camera.current = false
	sector.player.camera.make_current()
	ship.destroyed.connect(sector.on_destroyed)
	ship.fired.connect(sector.on_laser.bind(ship))
	for enemy: Alien in sector.world_aliens.values():
		enemy.damaged.connect(on_alien_damaged)
	refresh()


## True while the wingman takes part: enabled in the offline settings and
## no listen host or server session is running.
func enabled() -> bool:
	return sector.settings.offline_wingman and not sector.session.active and not sector.session.connecting


## Shows or hides the ship for the current setting, session and map.
func refresh() -> void:
	var shown := ship.alive and (enabled() and ship.map_id == sector.map_id or sector.warming_flight_view)
	if ship.visible != shown:
		ship.visible = shown
	var layer := 2 if ship.alive and enabled() and ship.map_id == sector.map_id else 0
	if ship.collision_layer != layer:
		ship.collision_layer = layer


func _process(_delta: float) -> void:
	refresh()


## Parks the ship beside the outpost with full health, as at startup.
func park() -> void:
	ship.map_id = 0
	ship.map_visit += 1
	ship.position = PARKED
	ship.rotation = Vector3.ZERO
	ship.velocity = Vector3.ZERO
	ship.energy = 100.0
	ship.reset_health()
	ship.ammo = Ammunition.starter()
	brain.enemy = null
	relaunch = 0.0
	refresh()


## One offline simulation tick, after the player's.
func tick(delta: float) -> void:
	if not enabled():
		return
	var player := sector.player
	if not ship.alive:
		relaunch -= delta
		if relaunch <= 0.0:
			# Relaunches from the outpost and catches up with the player.
			park()
		return
	notice_time = maxf(0.0, notice_time - delta)
	if not notice_shown:
		notice_shown = true
		notice_time = NOTICE_SECONDS
	if player.alive and ship.map_id != player.map_id:
		join_player()
	ship.tick_combat(delta)
	var actions := brain.think(ship, [player], sector.aliens.values() if ship.map_id == sector.map_id else [], delta, brain.enemy)
	ship.fly_command(delta, WingmanBrain.movement(actions), "boost" in actions)
	sector.tick_radiation(ship, delta)
	if is_instance_valid(brain.enemy):
		ship.try_fire(brain.enemy)


## Follows the player through a gate: arrives at its wing on the player's map.
func join_player() -> void:
	var player := sector.player
	ship.map_id = player.map_id
	ship.map_visit += 1
	ship.position = WingmanBrain.wing_position(player.position, player.rotation.y, FORMATION)
	ship.rotation = Vector3(0.0, player.rotation.y, 0.0)
	ship.velocity = Vector3.ZERO
	brain.enemy = null
	refresh()


## Called from Sector.on_destroyed() when aliens destroy the wingman.
func lost() -> void:
	relaunch = RELAUNCH_DELAY
	brain.enemy = null
	sector.notify("AI wingman destroyed. The bot relaunches from Outpost 01 in %d s." % RELAUNCH_DELAY)


## Remembers which alien lives the player damaged, for shared kill rewards.
func on_alien_damaged(enemy: SpaceShip, attacker: SpaceShip) -> void:
	if attacker == sector.player and enemy is Alien:
		enemy.set_meta("player_hit_life", (enemy as Alien).life)


## Whether the player damaged this alien life. A wingman kill then pays the
## player in full; kills by the bot alone pay nothing.
static func player_assisted(enemy: Alien) -> bool:
	return int(enemy.get_meta("player_hit_life", -1)) == enemy.life


## The nearer of the player and the wingman (null while disabled) that this
## alien detects, matching the dedicated server's nearest eligible pilot.
static func alien_target(enemy: Alien, player: Pilot, wingman: Pilot) -> Pilot:
	var chosen: Pilot = null
	var nearest: float = enemy.tuning()["detection"]
	for pilot: Pilot in [player, wingman]:
		if pilot == null or not pilot.alive or pilot.map_id != enemy.map_id or SectorMaps.protected(pilot):
			continue
		var distance := pilot.position.distance_to(enemy.position)
		if distance < nearest:
			chosen = pilot
			nearest = distance
	return chosen
