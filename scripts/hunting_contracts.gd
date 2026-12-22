class_name HuntingContracts
extends RefCounted
## Concurrent hunts. Saved runs keep their own objective and reward across tuning changes.
## Runs accepted before research existed pay the current offer's research points.

const MAX_ACTIVE := 3
const OFFERS: Dictionary = {
	"scout": {"type": "scout", "required": 3, "reward": 900, "research": 1},
	"sentinel": {"type": "sentinel", "required": 2, "reward": 4500, "research": 2},
	"heavy": {"type": "heavy", "required": 1, "reward": 30000, "research": 4},
	"skirmisher": {"type": "skirmisher", "required": 4, "reward": 6000, "research": 2},
	"raider": {"type": "raider", "required": 2, "reward": 10500, "research": 3},
	"marauder": {"type": "marauder", "required": 4, "reward": 18000, "research": 3},
	"warden": {"type": "warden", "required": 2, "reward": 31000, "research": 4},
	"ravager": {"type": "ravager", "required": 3, "reward": 42000, "research": 4},
	"overlord": {"type": "overlord", "required": 2, "reward": 60000, "research": 5},
	"needle": {"type": "needle", "required": 3, "reward": 72000, "research": 5},
	"grafter": {"type": "grafter", "required": 2, "reward": 85000, "research": 5},
	"custodian": {"type": "custodian", "required": 1, "reward": 100000, "research": 6},
}


static func sector_code(offer: String) -> String:
	for map: int in SectorMaps.GATES:
		if offer.capitalize() in SectorMaps.MAPS[map]["aliens"]:
			return SectorMaps.code(map)
	return ""


static func accept(offer: String) -> Dictionary:
	if not OFFERS.has(offer):
		return {}
	var contract: Dictionary = OFFERS[offer].duplicate()
	contract["run"] = Crypto.new().generate_random_bytes(32).hex_encode()
	contract["progress"] = 0
	return contract


static func valid(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	if value.is_empty():
		return true
	if not value.size() in [5, 6] or not value.get("type") is String or not OFFERS.has(value["type"]):
		return false
	if value.size() == 6 and not Skylab.integer(value.get("research"), 0, 1000):
		return false
	if not value.get("run") is String or not PilotStore.valid_hex(value["run"]):
		return false
	for field in ["required", "reward", "progress"]:
		var number: Variant = value.get(field)
		if not (number is int or number is float) or not is_finite(number) or number != floor(number):
			return false
	return value["required"] >= 1 and value["required"] <= 1000 and value["reward"] >= 1 and value["reward"] <= PilotStore.MAX_CREDITS and value["progress"] >= 0 and value["progress"] <= value["required"]


static func after_kill(contract: Dictionary, alien_type: String) -> Dictionary:
	var next := contract.duplicate()
	if not next.is_empty() and next["type"] == alien_type:
		next["progress"] = mini(next["required"], next["progress"] + 1)
	return next


static func valid_collection(value: Variant) -> bool:
	if not value is Dictionary or value.size() > MAX_ACTIVE:
		return false
	for kind: Variant in value:
		if not kind is String or not OFFERS.has(kind) or not valid(value[kind]) or value[kind].is_empty() or value[kind]["type"] != kind:
			return false
	return true


# Clear paid runs in the same transaction as their rewards. Full wallets keep pending runs.
# The server checks every pilot on every tick, so with nothing ready to pay this
# returns `contracts` itself rather than a copy.
static func settle(contracts: Dictionary, credits: int) -> Dictionary:
	var payable := false
	for contract: Dictionary in contracts.values():
		payable = payable or ready(contract)
	if not payable:
		return {"contracts": contracts, "credits": credits, "reward": 0, "research": 0, "paid": [] as Array[String]}
	var next := contracts.duplicate(true)
	var paid: Array[String] = []
	var reward := 0
	var research := 0
	for kind: String in OFFERS:
		if next.has(kind) and ready(next[kind]) and credits <= PilotStore.MAX_CREDITS - int(next[kind]["reward"]):
			var amount := int(next[kind]["reward"])
			credits += amount
			reward += amount
			research += research_reward(next[kind])
			paid.append(kind.capitalize())
			next.erase(kind)
	return {"contracts": next, "credits": credits, "reward": reward, "research": research, "paid": paid}


static func research_reward(contract: Dictionary) -> int:
	return int(contract.get("research", OFFERS[contract["type"]]["research"]))


static func paid_notice(payout: Dictionary) -> String:
	var notice := "%s hunt completed: +%d credits" % [", ".join(payout["paid"]), payout["reward"]]
	if payout["research"] > 0:
		notice += " and +%d research points" % payout["research"]
	return notice + " paid automatically."


static func ready(contract: Dictionary) -> bool:
	return not contract.is_empty() and contract["progress"] == contract["required"]


static func objective(contract: Dictionary) -> String:
	return "%s hunt: %d / %d  |  %d CR + %d RP%s" % [str(contract["type"]).capitalize(), contract["progress"], contract["required"], contract["reward"], research_reward(contract), "  |  WALLET FULL / REWARD PENDING" if ready(contract) else ""]
