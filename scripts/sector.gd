class_name Sector
extends Node3D
## Builds the shared sector for server or client; retains the offline development fixture.

const STATION_POSITION := Vector3(-38.0, -8.0, 0.0)
const SPAWN_POSITION := Vector3(0.0, 0.0, 45.0)
const REPAIR_RADIUS: float = 120.0
const PROTECTION_RADIUS: float = REPAIR_RADIUS
const RESPAWN_FEE: int = 10
## Seconds from destruction to rescue at the outpost.
const RESPAWN_SECONDS: float = 3.0
const EVADE_BUFFER: int = 8 # Physics ticks an evasive press stays in the input stream.
const MAP_RADIUS: float = 4000.0
const CORE_RADIUS: float = 1200.0
const BOUNDARY_WARNING_DISTANCE: float = 120.0
const RADIATION_BASE_RATE: float = 0.01
const RADIATION_RAMP_RATE: float = 0.005
const FIRE_CHECK_PENDING := "AUTO FIRE ON"
const WINDOW_RESOLUTIONS: Array[Vector2i] = [
	Vector2i(960, 600), Vector2i(1280, 720), Vector2i(1440, 900),
	Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(3840, 2160),
]

# Stable IDs/types bound population; the authority chooses homes at startup and respawn.
const ALIEN_KINDS: Array[String] = ["Sentinel", "Scout", "Scout", "Sentinel", "Heavy"]
var player: Pilot
var aliens: Dictionary[int, Alien] = {}
var world_aliens: Dictionary[int, Alien] = {}
var map_id: int = 0
var construction := Expedition.empty_stages()
## The gate arena whose Outpost 01 portal is open in this sector, or -1. The
## server's gate run sets it; clients take it from the replicated run state.
var open_rift: int = -1
var map_rosters: Dictionary[int, Dictionary] = {}
var map_scenery: Dictionary[int, Array] = {}
var map_terrain: Dictionary[int, Node3D] = {}
var alien: Alien:
	get: return aliens.values()[0]
var target: SpaceShip
var hud: FlightHud
var credits: int = 0
var kills: int = 0
var active_contracts: Dictionary = {}
var cargo: Dictionary = {}
var cargo_capacity: int = CargoResources.capacity(Equipment.starter())
var loot: ResourceLoot
var auto_fire: bool = false
var evade_request := 0
## Client: telegraphed attacks now drawn in this sector; see AttackWarning.
var attack_warnings: Dictionary[String, AttackWarning] = {}
var paused: bool = false
var player_respawn: float = 0.0
var toast: String = "Welcome to Outpost 01. Hold right mouse to steer."
var toast_time: float = 8.0
var objective_stage: int = 0
var show_performance: bool = false
## F8 netcode overlay; a debugging aid that is not saved between launches.
var show_netcode: bool = false
var low_quality: bool = false
var weapon_status: String = "NO TARGET"
var session: FlightSession
var shop: StationShop
var equipment_menu: ShipEquipment
var resource_workshop: ResourceWorkshop
var research_menu: ResearchMenu
var gate_menu: GateMenu
var story_sites: StorySites
var assault_view: AssaultView
var dedicated_server: bool = false
var client_only: bool = true
var offline: bool = false
var server_port: int = FlightSession.PORT
## Set on the offline mode's in-process server: its loopback peer and its ledger.
var local_peer: MultiplayerPeer
var local_store: PilotStore
## Offline mode's AI wingman; null on dedicated servers and online clients.
var wingman: OfflineWingman
var audio: FeedbackAudio
var settings := GameSettings.new()
var settings_menu: SettingsMenu
var spawn_rng := RandomNumberGenerator.new()
var main_menu: MainMenu
var gamepad: GamepadInput
var departure: BayDeparture
var skylab_menu: SkylabMenu
## Docked at the station console. Launching releases any held flight hint.
var preflight: bool = false:
	set(value):
		preflight = value
		if value:
			released_hint = ""
		elif not flight_hint.is_empty():
			release_flight_hint.call_deferred()
## A flight hint raised while docked waits here for launch.
var flight_hint := ""
## The hint just shown at launch; a launch notice moments later keeps it.
var released_hint := ""
var autopilot := FlightAutopilot.new()
## True while the browser build draws the flight view behind the opening menu.
var warming_flight_view: bool = false
## Browser build only: draws the flight view behind the menu one material group per frame.
var browser_warmup: BrowserWarmup
## Browser fullscreen as web/shell.html last confirmed it, whether the page has
## locked Escape for the game, and whether the game itself asked to leave, so
## fullscreen ending any other way (Escape) pauses the flight.
var browser_fullscreen: bool = false
var escape_locked: bool = false
var leaving_fullscreen: bool = false
## When the fullscreen key last reached the game. A browser that handles F11
## itself may leave fullscreen just after; that exit counts as requested.
var fullscreen_key_msec: int = -FULLSCREEN_KEY_GRACE_MSEC


const FULLSCREEN_KEY_GRACE_MSEC := 1000
## web/shell.html's window.dorbitFullscreen.state() values.
enum PageFullscreen { WINDOWED, FULLSCREEN, ESCAPE_LOCKED }


## Browser build. A page cannot quit, resize its window or open ENet
## connections, so menus hide those controls. It enters fullscreen only from a
## fresh click or key press and keeps no fullscreen preference.
## Tests may set it to exercise the browser menus on desktop.
static var browser: bool = OS.has_feature("web")


## Browsers pass no command line and cannot open ENet's UDP sockets, so the web
## build always plays offline, against its in-process OfflineAuthority.
static func starts_offline(user_args: PackedStringArray, web: bool) -> bool:
	return web or "--offline" in user_args


## Set before the sector enters the tree to run a rendered client's setup one
## step per frame instead of in one _ready (GameBoot does, behind its boot
## screen). Until setup_finished the sector and its children neither process
## nor take input and the 3D view is not drawn, so no node runs before the
## steps after it have built what it needs. Servers, the browser and tests
## that add the sector themselves set up in _ready as before.
var staged_setup: bool = false
## True once every setup step has run; synchronous setups finish in _ready.
var setup_done: bool = false
## Share of the setup steps that have run, 0..1, for the boot screen.
var setup_progress: float = 0.0
var setup_queue: Array[Callable] = []
var setup_total: int = 0
## Forward+ only: spreads the setup's shader compilation over its frames and,
## once the last step has run, holds setup_done until it has finished.
var shader_stager: ShaderStager
## Holds the station console's menus; the workshop menus join it a step later.
var shop_layer: CanvasLayer

## Emitted when the last setup step has run, after _ready for a staged setup.
signal setup_finished


func _ready() -> void:
	setup_queue = setup_steps()
	setup_total = setup_queue.size()
	staged_setup = staged_setup and not browser and not (dedicated_server or OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args())
	if not staged_setup:
		while not setup_queue.is_empty():
			if not run_setup_step():
				return
		return
	# Like the synchronous setup, nothing below this node runs before setup
	# ends; the boot screen covers the view meanwhile.
	process_mode = Node.PROCESS_MODE_DISABLED
	get_viewport().disable_3d = true
	if ShaderStager.wanted():
		shader_stager = ShaderStager.new(self)
		add_child(shader_stager)
	if run_setup_step():
		get_tree().process_frame.connect(continue_setup)


## The setup in order. Each step only uses what earlier steps built.
func setup_steps() -> Array[Callable]:
	var steps: Array[Callable] = [setup_settings, setup_environment, setup_backdrop, setup_backdrop_structures,
		setup_rocks, setup_station, setup_pilot]
	for map: int in SectorMaps.MAPS:
		steps.append(setup_aliens.bind(map))
	steps.append_array([setup_roster, setup_flight, setup_station_menus, setup_workshop_menus,
		setup_settings_menu, setup_console, setup_start])
	return steps


## Runs the next setup step; false when setup stopped early (a server that
## could not start, or a protocol print) and the remaining steps were dropped.
func run_setup_step() -> bool:
	var step: Callable = setup_queue.pop_front()
	if step.call() == false:
		setup_queue.clear()
		end_shader_staging()
		return false
	if is_instance_valid(shader_stager):
		shader_stager.capture()
	update_setup_progress()
	if setup_queue.is_empty() and not compiling_shaders():
		finish_setup()
	return true


func continue_setup() -> void:
	if not setup_queue.is_empty():
		if not run_setup_step():
			get_tree().process_frame.disconnect(continue_setup)
			return
	elif not setup_done:
		# After the last step, the parked materials come back a few per frame.
		shader_stager.advance()
		update_setup_progress()
		if not compiling_shaders():
			finish_setup()
	if setup_done:
		get_tree().process_frame.disconnect(continue_setup)


## The shader stager still has geometry to give back its materials.
func compiling_shaders() -> bool:
	return is_instance_valid(shader_stager) and shader_stager.pending()


## Steps run, plus material groups compiled when the shader stager runs. Groups
## appear with the steps, so their total is estimated from the steps so far.
func update_setup_progress() -> void:
	var steps := setup_total - setup_queue.size()
	if not is_instance_valid(shader_stager):
		setup_progress = float(steps) / float(setup_total)
		return
	var groups := shader_stager.progress()
	var expected := float(groups.y) * float(setup_total) / float(maxi(steps, 1))
	var share := float(steps + groups.x) / (float(setup_total) + maxf(expected, float(groups.y)))
	setup_progress = clampf(maxf(setup_progress, share), 0.0, 0.99)


func end_shader_staging() -> void:
	if is_instance_valid(shader_stager):
		shader_stager.release()
		shader_stager.free()
	shader_stager = null


func finish_setup() -> void:
	end_shader_staging()
	setup_progress = 1.0
	setup_done = true
	if staged_setup:
		process_mode = Node.PROCESS_MODE_INHERIT
		if is_instance_valid(hud):
			(hud.get_parent() as CanvasLayer).visible = true
		if is_instance_valid(main_menu):
			update_sector_rendering()
		else:
			get_viewport().disable_3d = false
	setup_finished.emit()


func setup_settings() -> void:
	autopilot.sector = self
	spawn_rng.randomize()
	dedicated_server = dedicated_server or OS.has_feature("dedicated_server") or "--server" in OS.get_cmdline_user_args()
	offline = offline or starts_offline(OS.get_cmdline_user_args(), browser)
	client_only = client_only and not offline
	if not dedicated_server:
		settings.load_from()
		HudPalette.apply(settings.accessibility)
		# A first desktop start picks a preset for this GPU; the browser keeps
		# its light defaults and headless tests keep the documented defaults.
		if settings.fresh and not browser and DisplayServer.get_name() != "headless":
			settings.apply_preset(GameSettings.recommended_preset())
		# Older browser profiles may hold fullscreen, which a page cannot enter on load.
		settings.fullscreen = settings.fullscreen and not browser
	# The offline server shares the client's InputMap; it must keep the player's bindings.
	if local_peer == null:
		settings.configure_input()


## SectorVisuals.environment in its three parts.
func setup_environment() -> void:
	if not dedicated_server:
		SectorVisuals.environment_lighting(self)


## Distant scenery (SectorVisuals.distant_scenery) sits beyond the safe
## sector and has no colliders.
func setup_backdrop() -> void:
	if not dedicated_server:
		SectorBackdrop.build_bodies(self, 0)


func setup_backdrop_structures() -> void:
	if not dedicated_server:
		SectorBackdrop.build_structures(get_node("DistantScenery"), 0)


func setup_rocks() -> void:
	SectorVisuals.environment_rocks(self, not dedicated_server)


func setup_station() -> void:
	SectorVisuals.station(self, STATION_POSITION, not dedicated_server)
	if not dedicated_server:
		map_scenery[0] = []
		for child in get_children():
			# Camera-relative dust follows the pilot to every map.
			if child is Node3D and not child is Light3D and not child is SpaceDust:
				map_scenery[0].append(child)
	build_maps()


func setup_pilot() -> void:
	if not dedicated_server:
		audio = FeedbackAudio.new()
		add_child(audio)
		player = Pilot.new()
		player.position = SPAWN_POSITION
		add_child(player)
		player.mouse_sensitivity = settings.sensitivity
		toast = "Welcome to Outpost 01. Hold %s to steer." % GameSettings.binding_text("steer")
		player.destroyed.connect(on_destroyed)
		player.fired.connect(on_laser.bind(player))


## Permanent patrols and arena pools exist from the start, one map per step.
func setup_aliens(map: int) -> void:
	map_rosters[map] = {}
	var kinds: Array = SectorMaps.MAPS[map]["aliens"]
	for index in kinds.size():
		var enemy := create_alien(map, map * 100 + index, kinds[index])
		if SectorMaps.MAPS[map].get("instance", false):
			GateRun.dormant(enemy)
		elif dedicated_server or not client_only:
			relocate_alien(enemy)


func create_alien(map: int, id: int, kind: String) -> Alien:
	var enemy := Alien.new()
	enemy.alien_id = id
	enemy.map_id = map
	enemy.name = "Alien%d" % id
	enemy.kind = kind
	enemy.home_position = SectorMaps.origin(map)
	enemy.position = enemy.home_position
	enemy.render_enabled = not dedicated_server
	world_aliens[id] = enemy
	map_rosters[map][id] = enemy
	if map == map_id:
		aliens[id] = enemy
	add_child(enemy)
	enemy.destroyed.connect(on_destroyed)
	enemy.fired.connect(on_laser.bind(enemy))
	enemy.attacked.connect(on_attack.bind(enemy))
	return enemy


func setup_roster() -> void:
	aliens.assign(map_rosters[0])
	activate_map(0)


func setup_flight() -> bool:
	if not dedicated_server:
		var layer := CanvasLayer.new()
		# The HUD draws flight state, which the menus built later still decide on.
		layer.visible = not staged_setup
		add_child(layer)
		hud = FlightHud.new()
		hud.sector = self
		layer.add_child(hud)
	session = FlightSession.new()
	session.name = "FlightSession"
	session.sector = self
	add_child(session)
	if not dedicated_server:
		session.combat.connect_rockets(player)
		story_sites = StorySites.new()
		story_sites.name = "StorySites"
		story_sites.sector = self
		add_child(story_sites)
		assault_view = AssaultView.new()
		assault_view.name = "AssaultView"
		assault_view.sector = self
		add_child(assault_view)
	# Offline only: the in-process server flies the AI wingman and the offline
	# client draws it. Real dedicated servers and online clients have none.
	if OfflineWingman.allowed(self) or OfflineWingman.wanted(self):
		wingman = OfflineWingman.new()
		wingman.name = "Wingman"
		wingman.sector = self
		add_child(wingman)
	loot = ResourceLoot.new()
	loot.sector = self
	loot.name = "ResourceLoot"
	add_child(loot)
	return not "--print-protocol" in OS.get_cmdline_user_args()


func setup_station_menus() -> void:
	if dedicated_server:
		return
	shop_layer = CanvasLayer.new()
	shop_layer.layer = 4
	add_child(shop_layer)
	shop = StationShop.new()
	shop.sector = self
	equipment_menu = ShipEquipment.new()
	equipment_menu.sector = self
	shop_layer.add_child(shop)
	shop_layer.add_child(equipment_menu)


func setup_workshop_menus() -> void:
	if dedicated_server:
		return
	resource_workshop = ResourceWorkshop.new()
	resource_workshop.sector = self
	shop_layer.add_child(resource_workshop)
	research_menu = ResearchMenu.new()
	research_menu.sector = self
	shop_layer.add_child(research_menu)
	gate_menu = GateMenu.new()
	gate_menu.sector = self
	shop_layer.add_child(gate_menu)
	skylab_menu = SkylabMenu.new()
	skylab_menu.sector = self
	shop_layer.add_child(skylab_menu)


func setup_settings_menu() -> void:
	if dedicated_server:
		return
	apply_graphics()
	var layer := CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	settings_menu = SettingsMenu.new()
	settings_menu.sector = self
	layer.add_child(settings_menu)


func setup_console() -> void:
	if dedicated_server:
		return
	var menu_layer := CanvasLayer.new()
	menu_layer.layer = 0
	add_child(menu_layer)
	main_menu = MainMenu.new()
	main_menu.sector = self
	menu_layer.add_child(main_menu)
	main_menu.visibility_changed.connect(update_sector_rendering)
	update_sector_rendering()
	# Added after every menu, so it reads controller events before them.
	gamepad = GamepadInput.new(self)
	add_child(gamepad)
	# Headless runs draw nothing, so only rendered clients warm the view.
	if browser or DisplayServer.get_name() != "headless":
		browser_warmup = BrowserWarmup.new()
		browser_warmup.name = "BrowserWarmup"
		browser_warmup.sector = self
		add_child(browser_warmup)
		warm_flight_view()


func setup_start() -> bool:
	if dedicated_server:
		var port := server_port
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--port="):
				var value := argument.trim_prefix("--port=")
				if not value.is_valid_int() or int(value) < 1 or int(value) > 65535:
					printerr("Invalid server port: expected 1..65535")
					get_tree().quit(1)
					return false
				port = int(value)
		if session.host(port) != OK:
			printerr(session.status)
			get_tree().quit(1)
	elif client_only:
		session.open_menu()
	elif offline:
		session.open_offline_main_menu()
		if browser:
			# Engine start-up and the first draw can block longer than the
			# browser's save-lock timeout. Claim the save only after that draw.
			RenderingServer.frame_post_draw.connect(session.start_local, CONNECT_DEFERRED | CONNECT_ONE_SHOT)
		else:
			# The tree is still adding this scene, so defer adding the server.
			session.start_local.call_deferred()
	return true


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and setup_done and is_instance_valid(player):
		set_paused(true)


func _unhandled_input(event: InputEvent) -> void:
	if dedicated_server:
		return
	if event.is_echo():
		return
	if settings_menu.panel.visible:
		return
	if event.is_action_pressed("fullscreen"):
		fullscreen_key_msec = Time.get_ticks_msec()
		if browser:
			set_fullscreen(not browser_fullscreen)
		else:
			set_fullscreen(DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN)
	if event.is_action_pressed("performance"):
		settings.show_performance = not show_performance
		apply_graphics(false)
		settings.save()
	if event.is_action_pressed("netcode") and not browser:
		show_netcode = not show_netcode
	if event.is_action_pressed("quality"):
		settings.low_quality = not low_quality
		# MSAA and FSR 2 are exclusive: turning MSAA on hands temporal AA back to TAA.
		if not settings.low_quality and settings.fsr2_active():
			settings.temporal_aa = 1
		apply_graphics(false)
		settings.save()
	if paused and not browser and event.is_action_pressed("resolution_down"):
		cycle_resolution(-1)
	if paused and not browser and event.is_action_pressed("resolution_up"):
		cycle_resolution(1)
	if client_only and not session.active:
		if event.is_action_pressed("quit_game") and not browser:
			get_tree().quit()
		return
	if hud.navigation.overview.visible:
		if event.is_action_pressed("pause_game") or event.is_action_pressed("sector_map") or event.is_action_pressed("field_journal"):
			hud.navigation.close_overview()
		return
	if (event.is_action_pressed("sector_map") or event.is_action_pressed("field_journal")) and not preflight:
		if main_menu.visible:
			set_paused(false)
		hud.navigation.open_overview(event.is_action_pressed("field_journal"))
		return
	if event.is_action_pressed("multiplayer_menu") and not browser:
		hud.quests.hide()
		shop.hide()
		equipment_menu.hide()
		session.open_menu()
		return
	if event.is_action_pressed("contracts") and (session.active or StationUi.offline_preview(self)):
		hud.quests.toggle_contracts()
		return
	if event.is_action_pressed("station_shop"):
		if shop.visible:
			shop.close()
		else:
			shop.open()
		return
	if event.is_action_pressed("ship_equipment"):
		if equipment_menu.visible:
			equipment_menu.close()
		else:
			equipment_menu.open()
		return
	if event.is_action_pressed("pause_game"):
		if preflight:
			main_menu.show_home()
			return
		hud.quests.hide()
		if equipment_menu.visible:
			equipment_menu.close()
			return
		if shop.visible:
			shop.close()
			return
		if resource_workshop.visible:
			resource_workshop.close()
			return
		if research_menu.visible:
			research_menu.close()
			return
		if gate_menu.visible:
			gate_menu.close()
			return
		session.menu.hide()
		set_paused(not paused)
		return
	if event.is_action_pressed("quit_game") and paused and not browser:
		get_tree().quit()
	if paused or not player.alive:
		return
	if event.is_action_pressed("jump_gate"):
		session.request_jump()
		return
	if event.is_action_pressed("relay_jump"):
		session.request_relay()
		return
	for index in hud.ammo_bar.config.slots.size():
		if event.is_action_pressed("quickslot_%d" % (index + 1)):
			hud.ammo_bar.press_slot(index)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("rocket") and not event.is_echo():
		session.combat.request_rocket("single")
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("launcher") and not event.is_echo():
		session.combat.request_rocket("launcher")
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("autopilot"):
		autopilot.toggle()
	if event.is_action_pressed("steer"):
		autopilot.cancel()
	player.handle_mouse(event)
	if event.is_action_pressed("cycle_target"):
		cycle_target()
	if event.is_action_pressed("select_target"):
		pick_target(event.position if event is InputEventMouseButton else aim_point())
	if event.is_action_pressed("fire"):
		if is_instance_valid(target) and target.alive:
			auto_fire = not auto_fire
		else:
			notify("Select an alien with %s or %s first." % [GameSettings.binding_text("cycle_target"), GameSettings.binding_text("select_target")])
	if event.is_action_pressed("repair"):
		request_repair()


func available_resolutions() -> Array[Vector2i]:
	var available: Array[Vector2i] = []
	var screen := DisplayServer.window_get_current_screen()
	# Leave room for window borders and the desktop taskbar.
	var usable := DisplayServer.screen_get_usable_rect(screen)
	for resolution in WINDOW_RESOLUTIONS:
		if resolution.x <= usable.size.x - 32 and resolution.y <= usable.size.y - 64:
			available.append(resolution)
	return available


func cycle_resolution(direction: int) -> void:
	var available := available_resolutions()
	if available.is_empty():
		return
	var current := DisplayServer.window_get_size()
	var index := available.find(current)
	if index < 0:
		index = -1 if direction > 0 else 0
	settings.resolution = available[posmod(index + direction, available.size())]
	settings.fullscreen = false
	apply_graphics()
	settings.save()


## Desktop saves the choice. Browsers allow fullscreen only while a click or key
## press is fresh; Godot handles input a frame after the browser event, well
## inside that window, so the request goes straight to the page.
func set_fullscreen(value: bool) -> void:
	if not browser:
		settings.fullscreen = value
		apply_graphics(false)
		settings.save()
		return
	leaving_fullscreen = not value and browser_fullscreen
	if OS.has_feature("web"):
		# The page pairs standard and prefixed calls and fullscreens the canvas.
		JavaScriptBridge.eval("window.dorbitFullscreen && window.dorbitFullscreen.%s()" % ("request" if value else "exit"), true)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)


## The page's confirmed fullscreen element rather than Godot's cached window
## mode, which turns windowed as soon as an exit is requested.
func page_fullscreen() -> PageFullscreen:
	if OS.has_feature("web"):
		var state: Variant = JavaScriptBridge.eval("window.dorbitFullscreen ? window.dorbitFullscreen.state() : 0", true)
		return clampi(int(state) if state is float or state is int else 0, 0, 2) as PageFullscreen
	return PageFullscreen.FULLSCREEN if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN else PageFullscreen.WINDOWED


func fullscreen_enabled() -> bool:
	return browser_fullscreen if browser else settings.fullscreen


## Firefox and Safari spend Escape on leaving fullscreen, so the game never sees
## that key press. Pause the flight as Escape would have, unless the game left
## fullscreen itself or the page held Escape for the game.
func watch_browser_fullscreen(state: PageFullscreen) -> void:
	var fullscreen := state != PageFullscreen.WINDOWED
	var locked := state == PageFullscreen.ESCAPE_LOCKED
	if fullscreen == browser_fullscreen and locked == escape_locked:
		return
	# While Escape was locked, a short Escape reached the game, so an exit the
	# game did not ask for came from F11, which Chromium keeps for itself in
	# fullscreen, or from the browser's own controls: keep flying.
	var escape_reached_game := escape_locked
	escape_locked = locked
	if fullscreen != browser_fullscreen:
		browser_fullscreen = fullscreen
		if not fullscreen:
			var requested := leaving_fullscreen or escape_reached_game or Time.get_ticks_msec() - fullscreen_key_msec < FULLSCREEN_KEY_GRACE_MSEC
			# Steering's pointer capture ends with fullscreen in any case.
			if is_instance_valid(player):
				player.release_mouse()
			if not requested and not preflight and not paused and is_instance_valid(player):
				set_paused(true)
		leaving_fullscreen = false
	if is_instance_valid(settings_menu):
		settings_menu.sync_fullscreen()


func apply_graphics(resize_window: bool = true) -> void:
	low_quality = settings.low_quality
	show_performance = settings.show_performance
	get_viewport().msaa_3d = settings.msaa_3d as Viewport.MSAA
	if not dedicated_server:
		Engine.max_fps = settings.frame_rate_limit
		RenderPipeline.apply_viewport(get_viewport(), settings)
		get_viewport().anisotropic_filtering_level = settings.anisotropic_filtering as Viewport.AnisotropicFiltering
		SectorVisuals.apply_graphics(self, settings)
	if DisplayServer.get_name() == "headless":
		return
	if browser:
		# The canvas follows the page, set_fullscreen() handles fullscreen and
		# frames always sync to the display.
		return
	if settings.fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		if resize_window:
			var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			var pixels := settings.resolution.min((usable.size - Vector2i(32, 64)).max(Vector2i(960, 600)))
			DisplayServer.window_set_size(pixels)
			DisplayServer.window_set_position(usable.position + (usable.size - pixels) / 2)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if settings.vsync else DisplayServer.VSYNC_DISABLED)


func _physics_process(delta: float) -> void:
	if is_instance_valid(session) and (session.active or session.connecting):
		session.tick(delta)
		return
	if dedicated_server or client_only:
		return
	if preflight and not player.alive and player_respawn > 0.0:
		player_respawn -= delta
		if player_respawn <= 0.0:
			respawn_player()
	if paused:
		return
	toast_time = maxf(0.0, toast_time - delta)
	validate_target()
	player.tick_combat(delta)
	if player.alive:
		player.time_since_attack += delta
		var movement := read_flight_movement(delta)
		player.fly_command(delta, movement, Input.is_action_pressed("boost") and not autopilot.enabled, read_cruise(), read_evade())
		tick_radiation(player, delta)
		if objective_stage == 0 and player.position.distance_to(STATION_POSITION) > PROTECTION_RADIUS:
			objective_stage = 1
		if auto_fire and is_instance_valid(target):
			player.try_fire(target)
	elif player_respawn > 0.0:
		player_respawn -= delta
		if player_respawn <= 0.0:
			respawn_player()
	for enemy: Alien in world_aliens.values():
		enemy.tick_combat(delta)
		if enemy.alive:
			enemy.fly(delta, player if player.alive and player.map_id == enemy.map_id and not SectorMaps.protected(player) and player.position.distance_to(enemy.position) < float(enemy.tuning()["detection"]) else null, STATION_POSITION)
		elif not GalaxyGates.is_arena(enemy.map_id):
			enemy.respawn = maxf(0.0, enemy.respawn - delta)
			if enemy.respawn <= 0.0:
				relocate_alien(enemy)
				enemy.returning = false
				enemy.reset_encounter()
	weapon_status = player.firing_blocker(target)
	loot.tick(delta)


func _process(_delta: float) -> void:
	if is_instance_valid(hud):
		hud.queue_redraw()
	if browser and not dedicated_server:
		watch_browser_fullscreen(page_fullscreen())


func tick_radiation(ship: Pilot, delta: float) -> void:
	if not ship.simulation_authority:
		return
	if not ship.alive or ship.position.distance_to(SectorMaps.origin(ship.map_id)) <= flight_radius(ship.map_id):
		ship.radiation_exposure = 0.0
		return
	# Integrate the increasing rate so damage does not depend on tick frequency.
	var exposure := ship.radiation_exposure
	ship.radiation_exposure += delta
	var fraction := RADIATION_BASE_RATE * delta + RADIATION_RAMP_RATE * (exposure * delta + delta * delta * 0.5)
	ship.take_damage(ship.max_hull * fraction, null)


static func flight_radius(map: int) -> float:
	return CORE_RADIUS if GalaxyGates.is_arena(map) else MAP_RADIUS


## Keep-out volumes around static colliders for alien homes: spheres as
## Vector4(center, reach) and boxes as grown AABBs. Built from collider
## dimensions, so this also works before the first physics tick.
func home_obstacles() -> Array:
	var obstacles := []
	for collider: CollisionShape3D in find_children("*", "CollisionShape3D", true, false):
		if collider.get_parent() is StaticBody3D:
			if collider.shape is SphereShape3D:
				var center := collider.global_position
				obstacles.append(Vector4(center.x, center.y, center.z, collider.shape.radius + 35.0))
			elif collider.shape is BoxShape3D:
				obstacles.append(AABB(collider.global_position - collider.shape.size * 0.5, collider.shape.size).grow(35.0))
	return obstacles


## `obstacles` comes from home_obstacles(); relocation passes one list to all of
## its attempts instead of searching the whole sector tree for each one.
func alien_home_clear(point: Vector3, enemy: Alien, obstacles: Variant = null) -> bool:
	if point.distance_to(SectorMaps.origin(enemy.map_id)) > MAP_RADIUS - float(enemy.tuning()["leash"]) - 35.0:
		return false
	if enemy.map_id == 0 and point.distance_to(STATION_POSITION) < float(enemy.tuning()["detection"]) + PROTECTION_RADIUS + 15.0:
		return false
	for destination: int in SectorMaps.endpoints(enemy.map_id):
		if point.distance_to(SectorMaps.gate_position(enemy.map_id, destination)) < float(enemy.tuning()["detection"]) + SectorMaps.PROTECTION_RADIUS + 35.0:
			return false
	for other: Alien in world_aliens.values():
		if other != enemy and other.map_id == enemy.map_id and not StationAssault.owns(other) and (other.alive or not other.interceptor) and point.distance_to(other.home_position) < 180.0:
			return false
	for obstacle: Variant in (home_obstacles() if obstacles == null else obstacles):
		if obstacle is AABB:
			if obstacle.has_point(point):
				return false
		elif point.distance_to(Vector3(obstacle.x, obstacle.y, obstacle.z)) < obstacle.w:
			return false
	return true


func relocate_alien(enemy: Alien) -> void:
	# Fixed identities/types bound population; each life gets a new server-owned home.
	# One scout patrol covers either of the two deep survey sites. Keep the
	# remaining encounters in the old hunting grounds near the transit gates.
	var center := SectorMaps.origin(enemy.map_id)
	var radius := CORE_RADIUS - float(enemy.tuning()["leash"]) - 35.0
	if enemy.map_id == SectorMaps.LAST_LIGHT:
		# Two cutters screen the approach, Grafters work the flanks, and the
		# Custodian holds the keel. Preserve a safe central shipping lane.
		const PATROL := [Vector3(-480, 40, 260), Vector3(480, -40, 140),
			Vector3(-790, 0, -1800), Vector3(790, 0, -1800), Vector3(0, -740, -1750)]
		center += PATROL[enemy.alien_id % 100]
		radius = 54.0
	elif enemy.alien_id % 100 == 2 and not GalaxyGates.is_arena(enemy.map_id):
		center = ExpeditionSites.point(enemy.map_id, spawn_rng.randi_range(2, 3)) + Vector3.BACK * 125
		radius = 70.0
	var obstacles := home_obstacles()
	for attempt in range(256):
		var point := center + Vector3(spawn_rng.randf_range(-radius, radius), spawn_rng.randf_range(-radius, radius), spawn_rng.randf_range(-radius, radius))
		if point.distance_squared_to(center) > radius * radius:
			continue
		if alien_home_clear(point, enemy, obstacles):
			enemy.home_position = point
			enemy.position = point
			return
	push_warning("No clear random home found; retaining alien %d home" % enemy.alien_id)


func update_sector_rendering() -> void:
	# A staged setup keeps the 3D view off until its last step.
	if not setup_done and staged_setup:
		return
	# Every console page shares an opaque full-screen backdrop. Skip only this
	# viewport's 3D pass; simulation, networking and menu preview viewports continue.
	# Visibility signals restore the sector before the next draw, without switching cameras.
	get_viewport().disable_3d = main_menu.is_visible_in_tree() and not warming_flight_view


## WebGL compiles shaders synchronously on their first draw, which froze the
## page on START. The browser build therefore draws the flight view behind the
## opaque opening menu, one material group per frame, while the page still shows
## its loading screen (BrowserWarmup). Rendered desktop clients run the same
## pass: Forward+ compiles each preset's effect pipelines on first use, which
## stalled START for about 20 s on an integrated GPU. Desktop graphics changes
## made in the menu request another pass; in the browser they can still compile
## new variants at START.
func warm_flight_view() -> void:
	if is_instance_valid(browser_warmup):
		browser_warmup.request()


func set_paused(value: bool) -> void:
	if value and is_instance_valid(hud) and is_instance_valid(hud.ammo_bar) and not hud.layout.editing:
		hud.ammo_bar.hide()
	if preflight:
		paused = true
		autopilot.cancel()
		player.release_mouse()
		auto_fire = false
		if not value and is_instance_valid(main_menu):
			main_menu.show_home()
		return
	paused = value
	if not paused and is_instance_valid(settings_menu):
		settings_menu.dismiss()
		if is_instance_valid(main_menu) and main_menu.visible:
			main_menu.hide()
			main_menu.hide_pages()
			session.menu.hide()
	if paused:
		autopilot.cancel()
		if is_instance_valid(player):
			player.release_mouse()
		auto_fire = false


func pick_target(screen_position: Vector2) -> void:
	var camera := player.camera
	var start := camera.project_ray_origin(screen_position)
	var finish := start + camera.project_ray_normal(screen_position) * MAP_RADIUS * 3.0
	var query := PhysicsRayQueryParameters3D.create(start, finish, 3)
	query.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.collider is Alien and target_available(hit.collider):
		select_target(hit.collider)
	else:
		select_target(null)


func target_available(enemy: Alien) -> bool:
	return is_instance_valid(enemy) and enemy.map_id == map_id and enemy.available() and enemy.is_visible_in_tree()


func validate_target() -> void:
	if target != null and (not is_instance_valid(target) or not target.alive):
		select_target(null)
	elif target is Alien and target.returning:
		auto_fire = false


## Where a pilot without a cursor of their own aims: the centre of the view.
func aim_point() -> Vector2:
	return get_viewport().get_visible_rect().get_center() if GamepadInput.active else get_viewport().get_mouse_position()


func cycle_target(screen_position: Vector2 = Vector2.INF) -> void:
	if GamepadInput.active and screen_position == Vector2.INF:
		gamepad.cycle_target()
		return
	var viewport := get_viewport()
	var cursor := viewport.get_mouse_position() if screen_position == Vector2.INF else screen_position
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cursor = viewport.get_visible_rect().get_center()
	var nearest := nearest_target(cursor)
	# Pressing Tab again over the same enemy must not interrupt its fire intent.
	if nearest != null and nearest != target:
		select_target(nearest)


## The visible contact closest to a screen point, leaving out any in `skipped`.
func nearest_target(cursor: Vector2, skipped: Array[Alien] = []) -> Alien:
	var camera := player.camera
	var viewport := get_viewport()
	var nearest: Alien = null
	var nearest_distance: float = INF
	for enemy: Alien in aliens.values():
		if enemy in skipped or not target_available(enemy) or camera.is_position_behind(enemy.global_position):
			continue
		var enemy_screen_position := camera.unproject_position(enemy.global_position)
		if not viewport.get_visible_rect().has_point(enemy_screen_position):
			continue
		var distance := cursor.distance_squared_to(enemy_screen_position)
		if distance < nearest_distance:
			nearest = enemy
			nearest_distance = distance
	return nearest


func select_target(ship: SpaceShip) -> void:
	if ship != target:
		autopilot.cancel()
		# A render can fall between selection and the next physics raycast.
		# Discard the old blocker without promising a clear shot.
		weapon_status = FIRE_CHECK_PENDING if ship != null else "NO TARGET"
	target = ship
	auto_fire = false
	if ship != null:
		objective_stage = maxi(objective_stage, 2)


## A lethal snapshot can release the lock before the HUD observes the loss.
func release_destroyed_target(enemy: Alien) -> void:
	if target == enemy:
		if is_instance_valid(hud):
			hud.feedback.destroyed_lock = enemy
		select_target(null)


func on_laser(start: Vector3, finish: Vector3, hostile: bool, shooter: SpaceShip = null) -> void:
	var ammo_type: String = shooter.ammo_type if shooter is Pilot else "x1"
	if session.active:
		if multiplayer.is_server():
			session.map_event("show_laser", [start, finish, hostile, ammo_type], shooter.map_id if shooter != null else map_id)
		return
	SectorVisuals.laser(self, start, finish, hostile, ammo_type, shooter != null and shooter == player)


## Presentation of a telegraphed attack. The authority already owns its outcome.
func on_attack(event: Dictionary, marked: Pilot, shooter: Alien) -> void:
	if not session.active:
		event["target"] = 1 if marked == player else 0
		AttackWarning.present(self, event)
	elif multiplayer.is_server():
		var id: Variant = session.ships.find_key(marked)
		event["target"] = 0 if id == null else id
		event["tick"] = session.server_tick
		session.map_event("show_attack", [event], shooter.map_id)


func on_destroyed(ship: SpaceShip, attacker: SpaceShip) -> void:
	if session.active:
		session.combat.destroyed(ship, attacker)
		return
	SectorVisuals.explosion(self, ship.global_position, SectorVisuals.destruction_size(ship), ship)
	if ship is Alien:
		var enemy := ship as Alien
		loot.spawn_drop(enemy)
		var reward: int = enemy.tuning()["reward"]
		if attacker == player:
			credits += reward
			kills += 1
			objective_stage = maxi(objective_stage, 3)
			notify("Alien destroyed. +%d credits. Return to Outpost 01 to repair." % reward)
		release_destroyed_target(enemy)
		enemy.respawn = enemy.tuning()["respawn"]
	else:
		var fee := mini(credits, RESPAWN_FEE)
		credits -= fee
		player_respawn = RESPAWN_SECONDS
		auto_fire = false
		target = null
		player.release_mouse()
		autopilot.cancel()
		notify("Ship lost. Rescue dispatched. Recovery cost: %d credits." % fee)


func respawn_player() -> void:
	autopilot.cancel()
	player.map_id = 0
	activate_map(0)
	player.position = SPAWN_POSITION
	player.rotation = Vector3.ZERO
	player.energy = 100.0
	player.reset_health()
	player_respawn = 0.0
	select_target(null)


func read_flight_movement(delta: float) -> Vector3:
	var movement := player.read_movement()
	var look := GamepadInput.look()
	if look != Vector2.ZERO:
		player.turn(look * delta)
	if movement != Vector3.ZERO or player.steering or look != Vector2.ZERO:
		autopilot.cancel()
	if autopilot.enabled:
		return autopilot.command(delta)
	return movement


func read_cruise() -> bool:
	if paused or auto_fire:
		return false
	return autopilot.cruise if autopilot.enabled else Input.is_action_pressed("cruise")


## A press stays in the input stream for a few ticks: a lost or skipped input
## cannot swallow it, and pressing just before the burst is ready still counts.
func read_evade() -> bool:
	if paused:
		evade_request = 0
		return false
	if Input.is_action_just_pressed("evade"):
		evade_request = EVADE_BUFFER
		autopilot.cancel()
	evade_request = maxi(0, evade_request - 1)
	return evade_request > 0


## Menus and their transactions work anywhere while the ship is alive.
func menu_blocker(ship: Pilot = null) -> String:
	return "" if (player if ship == null else ship).alive else "Wait for rescue."


## Changing equipment or ships and handing in quests need Outpost 01 itself,
## under the same conditions as repairs.
func station_blocker(purpose: String, ship: Pilot = null) -> String:
	return repair_blocker(ship).replace("for station services.", purpose + ".").replace("to repair.", purpose + ".") \
		.replace("Repairs available", "Outpost services available")


func repair_blocker(ship: Pilot = null) -> String:
	if ship == null:
		ship = player
	if not ship.alive:
		return "Wait for rescue."
	if ship.map_id != 0:
		return "Return to Outpost 01 on M1 for station services."
	if ship.position.distance_to(STATION_POSITION) > REPAIR_RADIUS:
		return "Move within %d m of Outpost 01 to repair." % REPAIR_RADIUS
	if ship.velocity.length() > 8.0:
		return "Release movement controls and slow down to repair."
	if ship.time_since_hit < 5.0:
		return "Repairs available five seconds after the last hit."
	return ""


func repair_cost(ship: Pilot = null, balance: int = -1) -> int:
	if ship == null:
		ship = player
	return mini(credits if balance < 0 else balance, ceili((ship.max_hull - ship.hull) / ship.max_hull * 14.4))


func request_repair() -> bool:
	if session.active:
		return session.combat.request_repair()
	var blocker := repair_blocker()
	if not blocker.is_empty():
		notify(blocker)
		return false
	var cost := repair_cost()
	credits -= cost
	player.reset_health()
	player.energy = 100.0
	auto_fire = false
	if objective_stage >= 3:
		objective_stage = 4
	notify("Repairs complete. Hull, shields and boost restored. Cost: %d credits." % cost)
	SectorVisuals.sound(self, "purchase", player.position)
	return true


# The owner's saved chapter position, or empty without a dedicated-server inventory.
func story_state() -> Dictionary:
	var inventory := session.combat.inventory
	return Story.state(inventory) if session.active and not inventory.is_empty() else {}


## Predictable orbits need no snapshot buffer delay. Use the smoothed server
## timeline between packets and sample the same phase for art, HUD and steering.
func story_site() -> Dictionary:
	var clock := session.clock
	var tick := float(session.net_stats.server_tick)
	# The offline host shares our physics ticks. A wall-clock estimate can
	# drift outside a moving field when a frame stalls or time is scaled.
	if session.local and is_instance_valid(session.local_authority) and is_instance_valid(session.local_authority.server):
		tick = session.local_authority.server.session.server_tick + Engine.get_physics_interpolation_fraction()
	elif clock.synced:
		tick = clock.render_tick() + clock.delay * ServerClock.TICK_RATE + Engine.get_physics_interpolation_fraction()
	return Story.site(story_state(), map_id, tick)


func notify(message: String) -> void:
	if not preflight and not released_hint.is_empty() and toast == released_hint and toast_time > 5.0 and message != released_hint:
		message += " " + released_hint
	released_hint = ""
	toast = message
	toast_time = 7.0


## Hints about flight controls wait while docked, so the station console never
## tells the pilot to press flight keys; they appear once the pilot launches.
func notify_flight(message: String) -> void:
	if preflight:
		flight_hint = message
	else:
		notify(message)


## After launch, the held hint joins the launch notice rather than replacing it.
## The first-flight tutorial teaches navigation itself, so it drops the hint.
func release_flight_hint() -> void:
	if preflight or flight_hint.is_empty():
		return
	var hint := flight_hint
	flight_hint = ""
	if is_instance_valid(hud) and hud.layout.shown("tutorial"):
		return
	var fresh := toast_time > 6.0 and not toast.is_empty() and toast != hint
	notify(toast + " " + hint if fresh else hint)
	released_hint = "" if fresh else hint


func build_maps() -> void:
	# Physics exists for every map before alien relocation or the first snapshot.
	for map: int in SectorMaps.MAPS:
		if not GalaxyGates.is_arena(map):
			var solids := Node3D.new()
			solids.name = "ExpeditionTerrain%d" % map
			add_child(solids)
			if map != SectorMaps.LAST_LIGHT:
				FieldTerrain.build(solids, map, false)
			ExpeditionLandmarks.build(site_node(solids, "Hub", ExpeditionSites.hub(map)), map, 0, false)
			for slot in ExpeditionSites.SLOTS:
				SurveyArt.build(site_node(solids, "Survey%d" % slot, ExpeditionSites.point(map, slot)), map, slot, false)
		if map != 0:
			var terrain := Node3D.new()
			terrain.name = "Map%dTerrain" % (map + 1)
			terrain.position = SectorMaps.origin(map)
			add_child(terrain)
			map_terrain[map] = terrain
			var rng := RandomNumberGenerator.new()
			rng.seed = 7301 + map * 97
			for index in range(24):
				var rock := StaticBody3D.new()
				rock.position = Vector3(rng.randf_range(-550, 550), rng.randf_range(-160, 160), rng.randf_range(-550, 550))
				if map == SectorMaps.LAST_LIGHT and absf(rock.position.x) < 160.0:
					rock.position.x += 245.0
				terrain.add_child(rock)
				var radius := rng.randf_range(6, 20)
				var collider := CollisionShape3D.new()
				var shape := SphereShape3D.new()
				shape.radius = radius
				collider.shape = shape
				rock.add_child(collider)
	# M1's environment/station were built by _ready; finish only its gates here.
	if not dedicated_server:
		build_map_visuals(0)


func site_node(parent: Node3D, label: String, point: Vector3) -> Node3D:
	var node := Node3D.new()
	node.name = label
	node.position = point
	parent.add_child(node)
	return node


func set_construction(stages: PackedByteArray) -> void:
	if construction == stages:
		return
	for map in stages.size():
		if stages[map] == construction[map]:
			continue
		construction[map] = stages[map]
		if map_scenery.has(map):
			update_hub(map)
	if is_instance_valid(hud):
		hud.navigation.contact_cache_map = -1
	if map_scenery.has(0):
		var field := get_node("Field0") as Node3D
		var old := field.get_node_or_null("Retrofit")
		if old:
			field.remove_child(old)
			old.queue_free()
		StationRetrofit.decorate(site_node(field, "Retrofit", STATION_POSITION), stages)


func update_hub(map: int) -> void:
	# Stage meshes all share the same collision hull, even during a fly-through.
	var root := get_node("Field%d" % map) as Node3D
	var old := root.get_node_or_null("Hub")
	if old:
		root.remove_child(old)
		old.queue_free()
	var hub := site_node(root, "Hub", ExpeditionSites.hub(map))
	if map != SectorMaps.LAST_LIGHT:
		ExpeditionLandmarks.decorate(hub, map, construction[map])
		FieldActivity.decorate(hub, map, construction[map])
		preload("res://scripts/facility_detail.gd").decorate(hub, map, construction[map])
	if construction[map] >= 2:
		var beacon := site_node(hub, "Beacon", ExpeditionSites.relay(map) - hub.position)
		SurveyArt.relay(beacon)


func build_map_visuals(map: int) -> void:
	if dedicated_server or (map != 0 and map_scenery.has(map)) or get_node_or_null("Map%dGates" % (map + 1)) != null:
		return
	if map != 0:
		map_scenery[map] = [SectorBackdrop.build(self, map)]
		var rocks := Node3D.new()
		rocks.name = "Map%dRocks" % (map + 1)
		rocks.position = SectorMaps.origin(map)
		add_child(rocks)
		map_scenery[map].append(rocks)
		var surfaces: Array[StandardMaterial3D] = []
		if map not in [1, 2]:
			surfaces = SectorVisuals.asteroid_surfaces(map)
		for index in map_terrain[map].get_child_count():
			var body := map_terrain[map].get_child(index) as StaticBody3D
			var radius := (body.get_child(0).shape as SphereShape3D).radius
			var model: Node3D
			match map:
				1: model = OuterPatrol.physical_rock(index, radius)
				2: model = BreakingYard.physical_rock(index)
				3: model = Frontier.physical_rock(index)
				_: model = SectorVisuals.asteroid_model(index % 3)
			model.position = body.position
			model.scale = Vector3.ONE * radius
			model.rotation = Vector3(index*0.71, index*1.13, index*0.37)
			if map not in [1, 2, 3]:
				SectorVisuals.apply_surface(model, surfaces[index % 3])
			rocks.add_child(model)
	if not GalaxyGates.is_arena(map):
		var field := site_node(self, "Field%d" % map, Vector3.ZERO)
		map_scenery[map].append(field)
		if map == SectorMaps.LAST_LIGHT:
			var ark := site_node(self, "Ark", SectorMaps.origin(map))
			map_scenery[map].append(ark)
			preload("res://scripts/orchard.gd").build(ark)
		else:
			FieldTerrain.build(field, map, true)
		update_hub(map)
		for slot in ExpeditionSites.SLOTS:
			var site := site_node(field, "Survey%d" % slot, ExpeditionSites.point(map, slot))
			SurveyArt.decorate(site, map, slot)
	var gates := Node3D.new()
	gates.name = "Map%dGates" % (map + 1)
	add_child(gates)
	map_scenery[map].append(gates)
	for destination: int in SectorMaps.endpoints(map):
		SectorMaps.gate_model(gates, map, destination)
	refresh_rift()
	# Newly created materials must respect the current device setting too.
	for node: Node3D in map_scenery[map]:
		SectorVisuals.configure_texture_filtering(node, settings.anisotropic_filtering > 0)


func activate_map(map: int) -> void:
	var changed := map != map_id
	map_id = map
	aliens.assign(map_rosters[map])
	if dedicated_server:
		return
	build_map_visuals(map)
	for key: int in map_scenery:
		for node: Node3D in map_scenery[key]:
			node.visible = key == map
	for enemy: Alien in world_aliens.values():
		if changed and is_instance_valid(session) and session.active and not multiplayer.is_server():
			enemy.clear_snapshots()
		var client := is_instance_valid(session) and session.active and not multiplayer.is_server()
		enemy.visible = enemy.map_id == map and enemy.alive and (not client and not client_only or not enemy.snapshot_goal.is_empty())
		enemy.collision_layer = 2 if enemy.alive and (enemy.simulation_authority or enemy.visible) else 0
	if is_instance_valid(session):
		var client := session.active and not multiplayer.is_server()
		if changed and client:
			session.goals.clear()
			session.remote_buffers.clear()
		for ship: Pilot in session.ships.values():
			ship.visible = ship.map_id == map and ship.alive and not ship.get_meta("docked", false) and (not client or ship == player or session.goals.has(session.ships.find_key(ship)))
			ship.collision_layer = 2 if ship.alive and not ship.get_meta("docked", false) and (ship.simulation_authority or ship.visible) else 0
	autopilot.cancel()
	select_target(null)
	if is_instance_valid(loot):
		for id: int in loot.drops:
			if int(loot.drops[id].get("map", 0)) == map:
				loot.apply_drop(id, loot.drops[id])
	if is_instance_valid(hud):
		hud.navigation.waypoint_key = "station" if map == 0 else "gate%d" % SectorMaps.links(map, open_rift).keys()[0]
		hud.navigation.manual_waypoint = false
		hud.navigation.guided_step = -1
		hud.navigation.reset_view()
		hud.navigation.close_overview(false)
	SectorBackdrop.activate(self, map)
	RenderPipeline.configure_planet_light(self, SectorBackdrop.THEMES[map])
	player.camera.far = SectorBackdrop.camera_far(map)
	player.camera.near = SectorBackdrop.camera_near(map)


# Shows an Outpost 01 galaxy gate only while the server reports its run open.
func refresh_rift() -> void:
	for gate_id: String in GalaxyGates.ORDER:
		var arena: int = GalaxyGates.info(gate_id)["map"]
		var gate := get_node_or_null("Map1Gates/GateToM%d" % (arena + 1)) as Node3D
		if gate != null:
			gate.visible = open_rift == arena
