class_name CrashNotice
extends PanelContainer
## Start menu offer after a session that did not end normally. It never blocks
## launching, and leaving it alone costs nothing: the report stays in its folder.

const WIDTH := 470.0
const MARGIN := 22.0

var sector: Sector
var folder: String
var open_button: Button
var dismiss_button: Button


func _init(owner_sector: Sector, report_folder: String) -> void:
	sector = owner_sector
	folder = report_folder
	name = "CrashNotice"
	var surface := StationUi.chamfer(Color(0.035, 0.055, 0.065, 0.96), StationUi.LINE, 0, 12)
	surface.border_width_left = 3
	surface.set_content_margin_all(16)
	add_theme_stylebox_override("panel", surface)
	custom_minimum_size.x = WIDTH
	# Placed on the screen itself, whichever menu it belongs to.
	top_level = true
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	add_child(rows)
	StationUi.heading(rows, "DORBIT CLOSED UNEXPECTEDLY", 17, StationUi.AMBER)
	var message := StationUi.text(rows, "A report with the last log, your graphics card and your settings is on this PC. Nothing was sent. You can pass it on to help fix the problem.", 15, FlightHud.INK)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = WIDTH - 32
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	rows.add_child(actions)
	open_button = StationUi.button(actions, "Open report folder", open_folder)
	dismiss_button = StationUi.button(actions, "Dismiss", queue_free)
	for button: Button in [open_button, dismiss_button]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	place()


func _process(_delta: float) -> void:
	# An online client starts on the connection form and sees the hangar later.
	# Belonging to the menu in front keeps the buttons in its focus order.
	var host := host_menu()
	if get_parent() != host:
		reparent.call_deferred(host, false)
	place()


func host_menu() -> Control:
	return sector.main_menu.home if sector.main_menu.visible else sector.session.menu


## The empty top right corner: above the ship, clear of its name and LAUNCH.
func place() -> void:
	size = get_combined_minimum_size()
	var top := sector.main_menu.home.get_global_rect().position.y if sector.main_menu.visible else 0.0
	position = Vector2(get_viewport_rect().size.x - size.x - MARGIN, top + MARGIN)


func open_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path(folder))
	queue_free()
