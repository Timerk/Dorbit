class_name HudMeter
extends RefCounted
## Presentation state for one segmented HUD bar: an eased fill, a trailing
## damage ghost, a hit flash and a break pulse when the value empties.
## Values stay authoritative; this only smooths how they are shown.

## Seconds the ghost holds before draining toward the current value.
const GHOST_HOLD := 0.45
## Fraction of the bar the ghost drains per second.
const GHOST_RATE := 0.9
## Seconds a hit flash and an emptied-bar pulse last.
const FLASH_TIME := 0.35
const BREAK_TIME := 0.9

## Current authoritative fraction (0 to 1).
var target := 1.0
## Eased fill fraction the bar draws.
var shown := 1.0
## Damage trail fraction, never below the fill.
var ghost := 1.0
var hold := 0.0
## Remaining seconds of the hit flash and of the emptied pulse.
var flash := 0.0
var broken := 0.0
var primed := false


## Jumps to a value without feedback, such as on a new target or a rescue.
func snap(value: float, maximum: float) -> void:
	target = fraction(value, maximum)
	shown = target
	ghost = target
	hold = 0.0
	flash = 0.0
	broken = 0.0
	primed = true


static func fraction(value: float, maximum: float) -> float:
	return clampf(value / maxf(maximum, 0.001), 0.0, 1.0)


## Advances the animation; returns true when this update registered a loss.
func update(value: float, maximum: float, delta: float) -> bool:
	var next := fraction(value, maximum)
	if not primed:
		snap(value, maximum)
		return false
	var lost := next < target - 0.0005
	if lost:
		# The ghost keeps the highest recent value until it starts to drain.
		ghost = maxf(ghost, shown)
		hold = GHOST_HOLD
		flash = FLASH_TIME
		if next <= 0.0 and target > 0.0:
			broken = BREAK_TIME
	target = next
	# Losses read instantly; gains (regeneration, repair) fill smoothly.
	if target < shown:
		shown = target
	else:
		shown = move_toward(shown, target, delta * maxf(0.6, (target - shown) * 8.0))
	if hold > 0.0:
		hold = maxf(0.0, hold - delta)
	else:
		ghost = move_toward(ghost, shown, delta * GHOST_RATE)
	ghost = maxf(ghost, shown)
	flash = maxf(0.0, flash - delta)
	broken = maxf(0.0, broken - delta)
	return lost
