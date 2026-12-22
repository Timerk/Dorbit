class_name SkylabForecast
extends RefCounted
## One read-only projection. Only this disposable pilot reaches Skylab.advance.
## A dispatched shipment is already out of storage and only changes ship cargo.

const HOURS := 24
const CHALK := "xenomit"
const SUN := "promerium"

var source: Dictionary
var rows := {}
var virtual_used := 0
var _pilot: Dictionary
var _tick := int(Skylab.data()["policies"]["tick_seconds"])
var _minutes := 0
var _rates: Dictionary
var _caps: Dictionary
var _missing_power: Dictionary
var _event: int


static func producer(ore: String) -> String:
	if ore == CHALK: return "xeno" # Support module, never a physical producer.
	if ore in Skylab.COLLECTORS.values(): return Skylab.COLLECTORS.find_key(ore)
	return Skylab.OUTPUT.find_key(ore)


static func ingredients(ore: String) -> Dictionary:
	var recipe: Dictionary = Skylab.RECIPES.get(producer(ore), {}).duplicate()
	if ore == SUN: recipe[CHALK] = 1
	return recipe


func _init(snapshot: Dictionary) -> void:
	source = snapshot.duplicate(true)
	var at := int(source["server_time"])
	# Carry and the shared-ore tie turn are private. Estimate the open minute
	# from its UTC boundary at the visible settings, with zero incoming carry.
	var lab := Skylab.bootstrap(at - at % _tick)
	lab["inventory"] = source["inventory"].duplicate()
	lab["robots"] = source["robots"].duplicate(true)
	for id: String in Skylab.MODULES:
		var module: Dictionary = source["modules"][id]
		lab["modules"][id] = {"enabled": module["enabled"], "level": module["level"], "upgrade": module["upgrade"]}
	_pilot = {"skylab": lab}
	_refresh_conditions()
	for ore: String in Skylab.RESOURCES:
		var stock := int(lab["inventory"][ore])
		rows[ore] = {
			"made": 0, "used": 0, "stock": stock, "hourly": [stock],
			"full": 0 if stock >= source["capacities"][ore] else -1,
			"empty": 0 if stock == 0 else -1, "plant": producer(ore),
			"inputs": ingredients(ore), "limits": {}, "potential": 0.0, "batch": 0, "low": -1,
		}
	for row: Dictionary in rows.values():
		for input: String in row["inputs"]:
			var amount := int(row["inputs"][input])
			var current := int(rows[input]["batch"])
			rows[input]["batch"] = amount if current == 0 else mini(amount, current)


func _refresh_conditions() -> void:
	var lab: Dictionary = _pilot["skylab"]
	_rates = Skylab.rates(lab)
	_caps = Skylab.capacities(lab)
	_missing_power = Skylab.power(lab)["missing"]
	_event = Skylab.next_event(lab, int(source["server_time"]) + HOURS * 3600)


func calculate(budget_usec := 0) -> bool:
	var deadline := Time.get_ticks_usec() + budget_usec
	while _minutes * _tick < HOURS * 3600:
		_step()
		if budget_usec > 0 and Time.get_ticks_usec() >= deadline: return false
	return true


func _step() -> void:
	var lab: Dictionary = _pilot["skylab"]
	var boundary := int(lab["lastSimulatedAt"]) + _tick
	Skylab.advance(_pilot, boundary)
	# Events on the boundary apply after settlement, earlier events before it.
	if _event < boundary: _refresh_conditions()
	_minutes += 1
	virtual_used += lab["last_outputs"]["xeno"]
	for ore: String in rows:
		var row: Dictionary = rows[ore]
		var stock := int(lab["inventory"][ore])
		var made := 0 if ore == CHALK else int(lab["last_outputs"][row["plant"]])
		var used := made - int(lab["last_net"][ore])
		row["made"] += made
		row["used"] += used
		row["stock"] = stock
		if _minutes * _tick % 3600 == 0: row["hourly"].append(stock)
		# Production sees the cap before downstream modules spend this minute's output.
		if stock + used >= _caps[ore] and row["full"] < 0: row["full"] = boundary - source["server_time"]
		if stock == 0 and row["empty"] < 0: row["empty"] = boundary - source["server_time"]
		if used > 0 and stock < row["batch"] and row["low"] < 0: row["low"] = boundary - source["server_time"]
		if ore == CHALK: continue
		var rate: float = _rates[row["plant"]] * _tick / 3600.0
		row["potential"] += rate
		# Diagnose underproduction separately from settlement. Count minutes
		# lacking room or ingredients for the next batch, even when a slower
		# refinery loses fractional work before a whole unit becomes due.
		# Recommend upgrades for persistent constraints, not startup delays.
		# The final two hours include a full batch even at Lv 1 Violetite.
		if rate <= made or _minutes * _tick <= (HOURS - 2) * 3600: continue
		var limits: Dictionary = row["limits"]
		if stock + used >= _caps[ore]:
			limits["storage"] = limits.get("storage", 0) + 1
			continue
		for input: String in row["inputs"]:
			if input == CHALK and _rates["xeno"] >= _rates[row["plant"]]: continue
			if lab["inventory"][input] < row["inputs"][input]:
				limits[input] = limits.get(input, 0) + 1
	if boundary >= _event: _refresh_conditions()


func limit(ore: String) -> String:
	var row: Dictionary = rows[ore]
	var limits: Dictionary = row["limits"]
	if limits.is_empty() or row["potential"] - row["made"] < 1.0: return ""
	return limits.find_key(limits.values().max())


func _upgrade(id: String) -> String:
	var module: Dictionary = source["modules"][id]
	var title: String = Skylab.MODULES[id]
	if module["upgrade"] != null: return "Wait for %s Lv %d." % [title, module["upgrade"]["targetLevel"]]
	if module["next"].is_empty(): return "%s is at maximum level." % title
	var level := int(module["level"]) + 1
	if level > source["modules"]["basic"]["level"]:
		return "Raise Basic to Lv %d, then %s." % [level, title]
	return "Upgrade %s to Lv %d (%s CR)." % [title, level, StationShop.credits_text(module["next"]["credits"])]


func _action(ore: String) -> String:
	var id: String = rows[ore]["plant"]
	var module: Dictionary = source["modules"][id]
	if module["level"] == 0: return _upgrade(id)
	if not module["enabled"]: return "Switch on %s." % Skylab.MODULES[id]
	if _missing_power[id] > 0:
		var solar: Dictionary = source["modules"]["solar"]
		var fix := _upgrade("solar") if solar["enabled"] else "Switch on Solar."
		return "%s needs %d more power. %s" % [Skylab.MODULES[id], _missing_power[id], fix]
	if module["upgrade"] != null: return _upgrade(id)
	var cause := limit(ore)
	if cause == "storage": return "Ship out %s. %s" % [CargoResources.TYPES[ore]["name"], _upgrade("storage")]
	if not cause.is_empty(): return _action(cause)
	return _upgrade(id)


## Lead with the action. A second line gives context when needed.
func advice(ore: String) -> String:
	var row: Dictionary = rows[ore]
	var module: Dictionary = source["modules"][row["plant"]]
	if module["level"] == 0 or not module["enabled"] or _missing_power[row["plant"]] > 0 or module["upgrade"] != null:
		return _action(ore)
	if module["missing_power"] > 0:
		return "Short %d power now. Scheduled upgrades restore power." % module["missing_power"]
	if ore == CHALK:
		return "Only stored Chalksalt can ship. Catalyst supplies virtual units first."
	var cause := limit(ore)
	if cause == "storage": return _action(ore) + "\nStorage limits production."
	if not cause.is_empty():
		# A tie between stopped suppliers needs more than the first remedy.
		var stopped := PackedStringArray()
		for input: String in row["inputs"]:
			if not row["limits"].has(input): continue
			var id: String = rows[input]["plant"]
			var supplier: Dictionary = source["modules"][id]
			if supplier["level"] > 0 and not supplier["enabled"]:
				stopped.append(Skylab.MODULES[id])
		if stopped.size() > 1:
			return "Switch on %s and %s." % [", ".join(stopped.slice(0, -1)), stopped[-1]]
		var name: String = CargoResources.TYPES[cause]["name"]
		if cause == CHALK: name = "Catalyst or Chalksalt"
		if rows[cause]["low"] > 0 and cause != CHALK:
			return "%s\n%s falls below %d in %s." % [_action(cause), name, row["inputs"][cause], SkylabMenu.duration(rows[cause]["low"])]
		return "%s\nShort of %s (%d per batch)." % [_action(cause), name, row["inputs"][cause]]
	for product: String in rows:
		if limit(product) == ore:
			return "%s\n%s needs more %s." % [_action(ore), CargoResources.TYPES[product]["name"], CargoResources.TYPES[ore]["name"]]
	return "No lasting shortage expected."
