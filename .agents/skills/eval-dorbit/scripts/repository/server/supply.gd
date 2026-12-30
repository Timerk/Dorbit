extends RefCounted

const Ammo = preload("res://scripts/ammunition.gd")


static func purchase(pilot, kind, batches):
	if Ammo.purchase_blocker(kind) != "" or batches < 1 or batches > Ammo.MAX_PURCHASE_BATCHES:
		return {}
	var shots = batches * Ammo.BATCH_SIZE
	var price = batches * Ammo.types()[kind].price
	if pilot.credits < price or pilot.ammo[kind] + shots > Ammo.MAX_SHOTS:
		return {}
	pilot.credits -= price
	pilot.ammo[kind] += shots
	return {"shots": shots, "charged": price}
