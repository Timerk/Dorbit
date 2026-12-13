extends RefCounted
## Specialization belongs to a single copy. Missing fields mean factory stock.

const MAX_LEVEL := 10
const PATHS := {
	"weapons": ["Power", "Hunter"],
	"shields": ["Capacity", "Recovery"],
	"engines": ["Cruise", "Sprint"],
}


static func choices(item: Dictionary) -> Array:
	var model: String = item.get("model", "")
	if not Equipment.MODELS.has(model) or not Equipment.MODELS[model]["kind"] in ["laser", "generator"]:
		return []
	return PATHS[Equipment.category(model)]


static func valid(item: Dictionary) -> bool:
	if not item.has("level") and not item.has("specialization"):
		return true
	var level: Variant = item.get("level")
	return (level is int or level is float) and is_finite(level) and level >= 1 and level <= MAX_LEVEL and level == floor(level) and item.get("specialization") is String and item["specialization"] in choices(item)


static func label(item: Dictionary) -> String:
	var title: String = Equipment.MODELS[item["model"]]["name"]
	if item.has("level"):
		title += " +%d / %s" % [item["level"], item["specialization"]]
	return title


static func stats(item: Dictionary) -> Dictionary:
	var base: Dictionary = Equipment.MODELS[item["model"]]
	if not item.has("level"):
		return base
	var info := base.duplicate()
	var level := int(item["level"])
	# Keep primary bonuses below the tightest adjacent catalog gaps at +10.
	match item["specialization"]:
		"Power": info["damage"] *= 1.0 + 0.004 * level
		"Hunter": info["npc_bonus"] = info.get("npc_bonus", 0.0) + 0.006 * level
		"Capacity": info["shield"] *= 1.0 + 0.004 * level
		"Recovery": info["regen_bonus"] = info.get("regen_bonus", 0.0) + 0.004 * level
		"Cruise": info["speed"] *= 1.0 + 0.01 * level
		"Sprint": info["boost_extra"] = info["speed"] * 0.02 * level
	return info


static func cost(item: Dictionary, inventory: Dictionary) -> Dictionary:
	var level := int(item.get("level", 0)) + 1
	var model: String = item["model"]
	var price := int(Equipment.MODELS[model]["price"])
	# Gate drops and the legacy Ion have no shop price.
	if price == 0:
		price = {"lf-4": 1000000, "sg3n-b00": 250000, "engine": 100000}[model]
	var stock := {"prometid": 2 * level, "duranium": level}
	if level >= 4:
		stock["promerium"] = level - 3
	if level >= 6:
		stock["seprom"] = level - 5
	var fee := maxi(250, roundi(price * 0.01)) * level
	var discount := ExpeditionSites.discount(Expedition.state(inventory))
	return {"credits": roundi(fee * (100 - discount) / 100.0), "stock": stock}


static func blocker(inventory: Dictionary, item: Dictionary, path: String, credits: int, stock: Dictionary) -> String:
	if not path in choices(item):
		return "Choose a laser, shield or engine and a valid specialization."
	if item.get("specialization", path) != path:
		return "This copy already has a specialization."
	var level := int(item.get("level", 0))
	if level >= MAX_LEVEL:
		return "Maximum level reached."
	if level >= 5 and int(inventory.get("expedition", {}).get("intel", 0)) < 3:
		return "Survey 3 hidden sites to unlock +6 and above."
	var bill := cost(item, inventory)
	if credits < bill["credits"]:
		return "Insufficient credits."
	for resource: String in bill["stock"]:
		if stock.get(resource, 0) < bill["stock"][resource]:
			return "Need more %s in Foundry." % CargoResources.TYPES[resource]["name"]
	return ""


static func upgrade(pilot: Dictionary, id: String, path: String, target: String) -> String:
	var inventory: Dictionary = pilot["equipment"]
	var item: Dictionary = inventory["items"].get(id, {})
	if item.is_empty():
		return "You do not own that item."
	var next := int(item.get("level", 0)) + 1
	if target != str(next):
		return "Level changed. Review the upgrade."
	var stock: Dictionary = pilot["skylab"]["inventory"]
	var reason := blocker(inventory, item, path, pilot["credits"], stock)
	if not reason.is_empty():
		return reason
	var bill := cost(item, inventory)
	pilot["credits"] -= bill["credits"]
	for resource: String in bill["stock"]:
		stock[resource] -= bill["stock"][resource]
	item["level"] = next
	item["specialization"] = path
	return ""
