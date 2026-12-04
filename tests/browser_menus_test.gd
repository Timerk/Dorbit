extends "res://tests/shop_test.gd"
## The browser build hides controls a web page cannot honour (quitting, window
## sizes, VSync, server connections and the network simulator) while desktop
## menus keep them. Browser fullscreen follows the page and is never saved.


## Waits up to about five seconds for the offline pilot to dock.
func docked(sector: Sector) -> bool:
	for frame in 300:
		if sector.session.local and sector.session.received_snapshot and not sector.session.combat.inventory.is_empty():
			return true
		await process_frame
	return false


## Entries shown when the panel itself is open.
func visible_entries(panel: Control) -> Array[String]:
	var result: Array[String] = []
	for button: Button in panel.find_children("*", "Button", true, false):
		if button.visible:
			result.append(button.text)
	return result


## The page reports its fullscreen state each frame; headless tests feed it
## directly, between frames.
func check_fullscreen(browser: Sector) -> void:
	const WINDOWED := Sector.PageFullscreen.WINDOWED
	const FULLSCREEN := Sector.PageFullscreen.FULLSCREEN
	const LOCKED := Sector.PageFullscreen.ESCAPE_LOCKED
	var help := browser.settings_menu.fullscreen_help
	check(help.text.contains("F11") and help.text.contains("right edge") and help.text.contains("own full screen"), "Windowed help names F11 as browser-dependent and the page button")
	await press(browser, KEY_F11)
	check(not browser.settings.fullscreen, "F11 in the browser keeps no fullscreen preference")
	browser.watch_browser_fullscreen(LOCKED)
	check(browser.fullscreen_enabled() and browser.settings_menu.fullscreen.button_pressed, "The Fullscreen setting follows the page entering fullscreen")
	check(help.text.contains("hold Esc"), "With Escape locked, the help says a held Esc leaves fullscreen: %s" % help.text)
	# Chromium keeps F11 for itself in fullscreen; with Escape locked, an exit
	# the game did not ask for cannot have been Escape.
	browser.player.steering = true
	browser.watch_browser_fullscreen(WINDOWED)
	check(not browser.paused and not browser.player.steering, "Leaving a locked fullscreen through the browser keeps flying and releases steering")
	browser.watch_browser_fullscreen(FULLSCREEN)
	check(browser.fullscreen_enabled() and not browser.escape_locked and help.text.contains("Esc leaves fullscreen"), "Without the lock, the help says Esc leaves fullscreen: %s" % help.text)
	browser.set_fullscreen(false)
	browser.player.steering = true
	browser.watch_browser_fullscreen(WINDOWED)
	check(not browser.paused and not browser.leaving_fullscreen and not browser.settings_menu.fullscreen.button_pressed, "Leaving fullscreen from the game keeps the flight running")
	check(not browser.player.steering, "Leaving fullscreen releases right-drag steering")
	# A browser that handles F11 itself may leave fullscreen right after the key.
	browser.watch_browser_fullscreen(FULLSCREEN)
	browser.fullscreen_key_msec = Time.get_ticks_msec()
	browser.watch_browser_fullscreen(WINDOWED)
	check(not browser.paused, "An exit just after the fullscreen key counts as requested")
	browser.fullscreen_key_msec = Time.get_ticks_msec() - Sector.FULLSCREEN_KEY_GRACE_MSEC
	# Firefox and Safari spend Escape on leaving fullscreen and never pass it on.
	browser.watch_browser_fullscreen(FULLSCREEN)
	browser.player.steering = true
	browser.watch_browser_fullscreen(WINDOWED)
	check(browser.paused and not browser.player.steering, "Leaving fullscreen any other way pauses the flight and releases steering")
	await settle()
	check(browser.settings_menu.pause_panel.visible, "Leaving fullscreen with Escape shows the pause menu")
	await press(browser, KEY_ESCAPE)
	await settle()
	check(not browser.paused, "Escape then resumes the flight")


func run() -> void:
	var incoming := Sector.browser
	# A saved fullscreen preference must not request fullscreen on page load.
	var saved := GameSettings.new()
	saved.fullscreen = true
	saved.save()
	Sector.browser = false
	var desktop := make_sector("DesktopPilot")
	Sector.browser = true
	var browser := make_sector("BrowserPilot")
	RenderingServer.frame_post_draw.emit()
	await settle()
	check(desktop.settings.fullscreen and not browser.settings.fullscreen, "Only the browser ignores a saved fullscreen preference")
	check(browser.offline and browser.preflight, "The browser opens the offline main menu")
	check(await docked(browser), "The browser docks its offline pilot at the in-process server")
	check(StationUi.offline_blocker() == StationUi.BROWSER_BLOCKER, "Without offline storage, browser station actions offer a reset instead of a server")
	check(desktop.main_menu.navigation.has("connection") and not browser.main_menu.navigation.has("connection"), "Only desktop lists the Connection page")
	for index in desktop.main_menu.exit_buttons.size():
		check(desktop.main_menu.exit_buttons[index].visible and not browser.main_menu.exit_buttons[index].visible, "Only desktop shows %s in the sidebar" % desktop.main_menu.exit_buttons[index].text)
	var settings := browser.settings_menu
	await click(browser, browser.main_menu.navigation["settings"])
	settings.tabs.current_tab = 2
	await settle()
	check(settings.panel.is_visible_in_tree(), "Browser settings open from the main menu")
	check(not settings.resolution.is_visible_in_tree() and not settings.vsync.is_visible_in_tree(), "Browser Graphics hides Window resolution and VSync")
	check(settings.fullscreen.is_visible_in_tree() and settings.fullscreen_help.is_visible_in_tree() and settings.fullscreen_help.text.contains("F11"), "Browser Graphics offers Fullscreen with its help")
	check(not settings.net_simulator.is_visible_in_tree(), "Browser Graphics hides the network simulator")
	check(settings.frame_rate_limit.is_visible_in_tree() and settings.bloom.is_visible_in_tree(), "Browser Graphics keeps renderer settings")
	await capture(browser, "browser-settings-graphics")
	# Desktop menus read the flag live, so check them with it off.
	Sector.browser = false
	desktop.settings_menu.tabs.current_tab = 2
	desktop.settings_menu.open()
	await settle()
	check(desktop.settings_menu.fullscreen.is_visible_in_tree() and desktop.settings_menu.resolution.is_visible_in_tree() and desktop.settings_menu.vsync.is_visible_in_tree() and desktop.settings_menu.net_simulator.is_visible_in_tree(), "Desktop Graphics keeps fullscreen, resolution, VSync and the simulator")
	check(not desktop.settings_menu.fullscreen_help.is_visible_in_tree(), "Desktop Graphics needs no browser fullscreen note")
	desktop.settings_menu.close()
	Sector.browser = true
	settings.close()
	await settle()
	await click(browser, browser.main_menu.start_button)
	for frame in 300:
		if not browser.preflight:
			break
		await process_frame
	check(not browser.preflight and not browser.paused, "The browser launches the offline pilot")
	await check_fullscreen(browser)
	await press(browser, KEY_F8)
	await settle()
	check(not browser.show_netcode and not browser.hud.netcode.visible, "F8 opens no netcode overlay in the browser")
	await press(browser, KEY_F7)
	check(not browser.session.menu.visible, "F7 opens no connection menu in the browser")
	browser.session.open_menu()
	check(not browser.session.menu.visible, "The connection menu stays closed in the browser")
	await press(browser, KEY_ESCAPE)
	await settle()
	var entries := visible_entries(browser.settings_menu.pause_panel)
	check(browser.paused and "RESUME FLIGHT" in entries and "SETTINGS" in entries and "QUIT TO MAIN MENU" in entries, "The browser pause menu keeps resume, settings and main menu: %s" % [entries])
	check(not "QUIT TO DESKTOP" in entries and not "MULTIPLAYER SESSION" in entries, "The browser pause menu hides Quit to desktop and Multiplayer session")
	await capture(browser, "browser-pause-menu")
	# F10 would otherwise stop the engine and freeze the page.
	await press(browser, KEY_F10)
	await settle()
	check(browser.paused and is_instance_valid(browser.settings_menu), "F10 leaves the browser game running")
	entries = visible_entries(desktop.settings_menu.pause_panel)
	check("QUIT TO DESKTOP" in entries and "MULTIPLAYER SESSION" in entries, "The desktop pause menu keeps Quit to desktop and Multiplayer session")
	Sector.browser = false
	check(StationUi.offline_blocker() == StationUi.OFFLINE_BLOCKER, "Without offline storage, desktop station actions also mention connecting")
	Sector.browser = incoming
	print("Browser menus: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
