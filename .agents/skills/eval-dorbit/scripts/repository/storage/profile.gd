extends RefCounted

const Ammo = preload("res://scripts/ammunition.gd")
const Research = preload("res://scripts/research.gd")


# Old accounts predate rockets, skill trees and the shared request counter.
static func restore(saved):
	var p = saved.duplicate(true)
	p.revision = int(p.get("revision", 0))
	p.equipment.research = Research.state(p.equipment)
	p.ammo.merge(Ammo.starter())
	return p


static func snapshot(next, request):
	var saved = next.duplicate(true)
	saved.revision = request.seq
	return saved
