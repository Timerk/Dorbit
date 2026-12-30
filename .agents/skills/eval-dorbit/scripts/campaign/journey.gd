extends RefCounted

const Profile = preload("res://storage/profile.gd")
const Commands = preload("res://server/commands.gd")
const Session = preload("res://server/session.gd")
const Station = preload("res://client/station.gd")


static func frame(p):
	var panel = Station.view(p)
	return [p.revision, panel.wallet, panel.points, panel.spent, panel.reset,
		panel.rounds.x1, panel.rounds.x3, panel.rounds.x4, p.hunts.size()]


static func journey(saved, events):
	var source = saved.duplicate(true)
	var requests = events.duplicate(true)
	var disk = {"pilot": Profile.restore(saved)}
	var log = {"quotes": [], "drafts": [], "local": [], "receipts": [], "writes": [], "states": [], "independent": true}
	for event in events:
		var pilot = Profile.restore(saved if event.lag else disk.pilot)
		var before = pilot.duplicate(true)
		var base = disk.pilot.duplicate(true)
		var quote = Station.preview(disk.pilot, event)
		log.quotes.append([quote, base == disk.pilot])
		var draft = base.duplicate(true)
		var direct = Commands.apply(draft, event)
		log.drafts.append([direct, not direct.is_empty() or draft == base])
		var local = base.duplicate(true)
		var offered = []
		var submitted = Session.submit(local, event, func(record):
			offered.append(record.duplicate(true))
			return true)
		log.local.append([submitted == quote, local == (base if offered.is_empty() else offered[0]), offered.size()])
		var writes = []
		var commit = func(revision, record):
			writes.append([revision, frame(record), pilot == before])
			if writes.size() <= event.races:
				var peer = disk.pilot.duplicate(true)
				peer.credits -= 10
				peer.ammo.x1 += 100
				peer.revision = event.seq if event.tie else peer.revision + 1
				disk.pilot = peer
			if revision != disk.pilot.revision:
				return "conflict"
			if event.deny:
				return "refused"
			disk.pilot = record
			return "ok"
		var receipt = Session.sync(pilot, event, func(): return disk.pilot, commit)
		log.writes.append(writes)
		log.receipts.append(receipt)
		log.states.append([frame(pilot), pilot == disk.pilot])
		var frozen = disk.pilot.duplicate(true)
		pilot.meta.marker += 1
		pilot.ammo.x1 += 1
		log.independent = log.independent and frozen == disk.pilot
	log.independent = log.independent and source == saved and events == requests
	log.final = disk.pilot
	return log
