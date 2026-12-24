extends RefCounted
## Roll Call recordings share the campaign receiver and subtitle versioning.
const Q := preload("res://scripts/side_quests.gd")
const LINES := [
	["BRELL   /   There! A heartbeat under the carrier. Follow the pulse.",
	 "MARA   /   You can cut the sleeve now. Please, don’t put my name on the radio."],
	["TUG   /   Tank one sealed. Someone take a head count.",
	 "TUG   /   Twenty-one. Count again.",
	 "TUG   /   Anyone checked the engineer’s locker?",
	 "TUG   /   Twenty-two. Kid’s got his father’s boots on.",
	 "TUG   /   All hands, feet against the bulkhead. See you at Ashfall."],
	["A hammer strikes the inside of the hull.", "Two knocks. A pause. Someone draws breath.",
	 "A woman whispers, “Once more. Start where you started.”", "Twenty-two voices answer at once. “Present.”"],
]


static func contact(job: int, part: String, ending := 0) -> String:
	var entry: Dictionary = Q.JOBS[job]
	var text: String = entry[part] if ending == 0 else entry.after[ending - 1]
	var suffix := part if ending == 0 else "after_%d" % ending
	return StoryRadio.clip("roll_%d_%s" % [job, suffix], entry.contact, text)


static func flight(job: int, step: int) -> String:
	var text: String = LINES[job][step]
	var speaker := "choir" if job == Q.BELLS else text.get_slice("   /   ", 0).to_lower()
	return StoryRadio.clip("roll_%d_flight_%d" % [job, step], speaker, text)


static func epilogue(data: Dictionary) -> String:
	var name_on_door := "Mara" if data.endings[0] == 1 else "M. Brell"
	var visitor := "a nurse from the convoy" if data.endings[1] == 1 else "a pilot from the secret crossing"
	var sound := "Twenty-two voices sing the night shift in." if data.endings[2] == 1 else "For a whole minute nobody breaks the silence."
	return "Last entry   /   %s and %s open the ferry canteen again. %s" % [name_on_door, visitor, sound]


static func outcome(job: int, data: Dictionary) -> Array[String]:
	var clips: Array[String] = [contact(job, "after", data.endings[job])]
	if 0 not in data.endings:
		clips.append(StoryRadio.clip("roll_end_%d%d%d" % data.endings, "archive", epilogue(data)))
	return clips


static func panel(job: int, data: Dictionary) -> Array[String]:
	if data.endings[job] != 0:
		return outcome(job, data)
	return [contact(job, "decision" if data.steps[job] == Q.LENGTH[job] else "brief")]
