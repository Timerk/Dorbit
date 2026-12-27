class_name HudScale
extends RefCounted
## Resolution-aware flight HUD scale.
##
## The HUD is designed in UI units on a 1440 x 900 base. At 1920 x 1080 it draws
## at 1.2 screen pixels per unit; that is the reference look. Auto keeps the HUD
## the same share of the screen height at any resolution: 1.0 at 1080p, 1.33 at
## 1440p and 2.0 at 2160p relative to it. Player steps multiply the automatic
## size. The flight HUD's CanvasLayer is scaled by whatever the window's
## canvas_items stretch does not already provide (on 16:9 screens the stretch
## matches Auto, so only steps and narrow windows add layer scale). Text and the
## plate shader render at the final resolution, so they stay crisp.

## Player choices, as multipliers of the automatic size. 1.0 is Auto.
const STEPS: Array[float] = [0.8, 0.9, 1.0, 1.15, 1.3]
const LABELS: Array[String] = ["80%", "90%", "Auto", "115%", "130%"]
const AUTO := 1.0
const REFERENCE_HEIGHT := 1080.0
## The design height of the UI base (project window/size/viewport_height).
const BASE_HEIGHT := 900.0
## Screen pixels per HUD unit that Auto never goes below, so that a small window
## keeps its instrument text readable. It uses the short layout instead.
const LEAST_PIXELS := 1.0
## The smallest UI area the HUD layout supports.
const MIN_UI := Vector2(960, 600)


## HUD size relative to the 1080p look, from the window height in pixels.
static func auto(window_height: float) -> float:
	return maxf(window_height, 1.0) / REFERENCE_HEIGHT


## Screen pixels per HUD unit for a window and player step. `base_height` is
## the UI base height in use; harnesses that set the base to the window size
## (1:1 UI units) get 1.0 at Auto.
static func screen_scale(window: Vector2, step: float = AUTO, base_height: float = BASE_HEIGHT) -> float:
	return auto(window.y) * REFERENCE_HEIGHT / maxf(base_height, 1.0) * step


## Scale for the HUD layer, on top of the window stretch `stretch` (screen pixels
## per UI unit). Auto never shrinks the HUD below the project stretch or one
## screen pixel per unit, and growth stops where the HUD would get less than
## MIN_UI units of room.
static func layer_scale(window: Vector2, stretch: float, step: float = AUTO, base_height: float = BASE_HEIGHT) -> float:
	stretch = maxf(stretch, 0.01)
	var scale := maxf(maxf(step, screen_scale(window, step, base_height) / stretch), LEAST_PIXELS * step / stretch)
	if scale > 1.0:
		var room := window / stretch
		scale = maxf(1.0, minf(scale, minf(room.x / MIN_UI.x, room.y / MIN_UI.y)))
	return snappedf(scale, 0.001)


static func valid_step(value: Variant) -> bool:
	return (value is float or value is int) and STEPS.has(float(value))
