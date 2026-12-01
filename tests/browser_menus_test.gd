extends "res://tests/shop_test.gd"
## The browser build hides controls a web page cannot honour (quitting, window
## sizes, VSync, server connections and the network simulator) while desktop
## menus keep them.


## Entries shown when the panel itself is open.
func visible_entries(panel: Control) -> Array[String]:
	var result: Array[String] = []
	for button: Button in panel.find_children("*", "Button", true, false):
		if button.visible:
			result.append(button.text)
	return result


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
	await settle()
	check(desktop.settings.fullscreen and not browser.settings.fullscreen, "Only the browser ignores a saved fullscreen preference")
	check(browser.offline and browser.preflight, "The browser opens the offline main menu")
	check(StationUi.offline_blocker() == StationUi.BROWSER_BLOCKER, "Browser station actions explain the solo preview instead of asking for a server")
	check(desktop.main_menu.navigation.has("connection") and not browser.main_menu.navigation.has("connection"), "Only desktop lists the Connection page")
	for index in desktop.main_menu.exit_buttons.size():
		check(desktop.main_menu.exit_buttons[index].visible and not browser.main_menu.exit_buttons[index].visible, "Only desktop shows %s in the sidebar" % desktop.main_menu.exit_buttons[index].text)
	var settings := browser.settings_menu
	await click(browser, browser.main_menu.navigation["settings"])
	settings.tabs.current_tab = 2
	await settle()
	check(settings.panel.is_visible_in_tree(), "Browser settings open from the main menu")
	check(not settings.fullscreen.is_visible_in_tree() and not settings.resolution.is_visible_in_tree() and not settings.vsync.is_visible_in_tree(), "Browser Graphics hides Fullscreen, Window resolution and VSync")
	check(not settings.net_simulator.is_visible_in_tree(), "Browser Graphics hides the network simulator")
	check(settings.frame_rate_limit.is_visible_in_tree() and settings.bloom.is_visible_in_tree(), "Browser Graphics keeps renderer settings")
	await capture(browser, "browser-settings-graphics")
	# Desktop menus read the flag live, so check them with it off.
	Sector.browser = false
	desktop.settings_menu.tabs.current_tab = 2
	desktop.settings_menu.open()
	await settle()
	check(desktop.settings_menu.fullscreen.is_visible_in_tree() and desktop.settings_menu.resolution.is_visible_in_tree() and desktop.settings_menu.vsync.is_visible_in_tree() and desktop.settings_menu.net_simulator.is_visible_in_tree(), "Desktop Graphics keeps fullscreen, resolution, VSync and the simulator")
	desktop.settings_menu.close()
	Sector.browser = true
	settings.close()
	await settle()
	await click(browser, browser.main_menu.start_button)
	check(not browser.preflight and not browser.paused, "The browser starts the solo encounter")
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
	check(StationUi.offline_blocker() == StationUi.OFFLINE_BLOCKER, "Desktop offline station actions still point to a server")
	Sector.browser = incoming
	print("Browser menus: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
