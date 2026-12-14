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
## A loss counts as a hit only when it removes at least this share of the bar
## in one update, and hits register at most once per HIT_INTERVAL. Radiation's
## small per-frame losses and snapshot noise therefore do not flash.
const HIT_FRACTION := 0.004
const HIT_INTERVAL := 0.25

## False for spent resources such as boost energy: no ghost, flash or break.
var effects := true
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
## Seconds since the last registered hit.
var since_hit := HIT_INTERVAL
var primed := false


func _init(damage_effects: bool = true) -> void:
	effects = damage_effects


## Jumps to a value without feedback, such as on a new target or a rescue.
func snap(value: float, maximum: float) -> void:
	target = fraction(value, maximum)
	shown = target
	ghost = target
	hold = 0.0
	flash = 0.0
	broken = 0.0
	since_hit = HIT_INTERVAL
	primed = true


static func fraction(value: float, maximum: float) -> float:
	return clampf(value / maxf(maximum, 0.001), 0.0, 1.0)


## A broken shield must read empty immediately, including during the
## break pulse. Discard its trail before the first recharge tick.
func update_shield(value: float, maximum: float, delta: float) -> bool:
	var hit := update(value, maximum, delta)
	if target == 0.0:
		ghost = 0.0
		hold = 0.0
	return hit


## Advances the animation; returns true when this update registered a hit.
func update(value: float, maximum: float, delta: float) -> bool:
	var next := fraction(value, maximum)
	if not primed:
		snap(value, maximum)
		return false
	since_hit += delta
	var hit := false
	if effects and next < target - 0.0005:
		# The ghost keeps the highest recent value until it starts to drain.
		ghost = maxf(ghost, shown)
		hold = GHOST_HOLD
		if next <= 0.0 and target > 0.0:
			broken = BREAK_TIME
			hit = true
		elif target - next >= HIT_FRACTION and since_hit >= HIT_INTERVAL:
			hit = true
		if hit:
			flash = FLASH_TIME
			since_hit = 0.0
	target = next
	if target > 0.0:
		broken = 0.0
	# Losses read instantly; gains (regeneration, repair) fill smoothly.
	if target < shown:
		shown = target
	else:
		shown = move_toward(shown, target, delta * maxf(0.6, (target - shown) * 8.0))
	if not effects:
		ghost = shown
		return false
	if hold > 0.0:
		hold = maxf(0.0, hold - delta)
	else:
		ghost = move_toward(ghost, shown, delta * GHOST_RATE)
	ghost = maxf(ghost, shown)
	flash = maxf(0.0, flash - delta)
	broken = maxf(0.0, broken - delta)
	return hit
