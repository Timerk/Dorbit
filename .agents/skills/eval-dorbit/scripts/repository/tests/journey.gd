extends RefCounted

const Profile = preload("res://storage/profile.gd")
const Session = preload("res://server/session.gd")
const Station = preload("res://client/station.gd")


static func journey(saved, events):
	var source = saved.duplicate(true)
	var requests = events.duplicate(true)
	var pilot = Profile.restore(saved)
	var log = {"views": [Station.view(pilot)], "quotes": [], "receipts": [], "writes": [],
		"rejections": [], "replays": [], "independent": true}
	for event in events:
		var before = pilot.duplicate(true)
		var quote = Station.preview(pilot, event)
		log.quotes.append([quote, pilot == before])
		var rejected = []
		var refusal = Session.submit(pilot, event, func(record):
			rejected.append(record.duplicate(true))
			return false)
		log.rejections.append([refusal, pilot == before, rejected.size()])
		var writes = []
		var receipt = Session.submit(pilot, event, func(record):
			writes.append([pilot == before, record])
			return true)
		log.receipts.append(receipt)
		log.writes.append([writes.size(), writes.is_empty() or (writes[0][0] and writes[0][1] == pilot and rejected == [pilot])])
		if not writes.is_empty():
			var durable = writes[0][1]
			var copy = durable.duplicate(true)
			pilot.meta.marker += 1
			log.independent = log.independent and durable == copy
			pilot = Profile.restore(copy)
		var again = pilot.duplicate(true)
		var attempts = []
		var repeated = Session.submit(pilot, event, func(_record):
			attempts.append(true)
			return true)
		log.replays.append([repeated, attempts.size(), pilot == again])
		log.views.append(Station.view(pilot))
	log.independent = log.independent and source == saved and events == requests
	log.final = pilot
	return log
