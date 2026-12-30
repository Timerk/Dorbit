extends RefCounted

const Commands = preload("res://server/commands.gd")
const Profile = preload("res://storage/profile.gd")


static func submit(pilot, event, persist):
	var next = pilot.duplicate(true)
	var receipt = Commands.apply(next, event)
	if receipt.is_empty():
		return {}
	var record = Profile.snapshot(next, event)
	if not persist.call(record):
		return {}
	pilot.assign(record.duplicate(true))
	return receipt
