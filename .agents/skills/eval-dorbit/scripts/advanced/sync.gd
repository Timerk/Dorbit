extends SceneTree
const Buffer = preload("res://input_buffer.gd")


func reorder(n: int):
	var queue = Buffer.new()
	for seq in [n + 2, n, n + 1, n + 2]:
		queue.receive(seq, {"seq": seq})
	var applied = []
	for i in 3:
		applied.append(queue.consume().get("seq"))
	return [applied, queue.applied, queue.duplicates, queue.lost]


func gap(n: int):
	var queue = Buffer.new()
	queue.receive(n, {"seq": n})
	queue.consume()
	queue.receive(n + 3, {"seq": n + 3})
	queue.consume()
	for seq in [n + 1, n + 1, n + 2, n + 3]:
		queue.receive(seq, {"seq": seq})
	return [queue.lost, queue.late, queue.duplicates, queue.depth()]


func relaunch(n: int):
	var queue = Buffer.new()
	queue.receive(n, {"boost": true})
	queue.consume()
	queue.receive(n + 1, {"boost": true})
	queue.reset()
	var idle = queue.consume().is_empty()
	queue.receive(n, {"boost": true})
	queue.receive(n + 40, {"boost": false})
	var boost = queue.consume().get("boost")
	return [idle, boost, queue.lost, queue.applied, queue.duplicates, queue.depth()]


func jitter(n: int):
	var queue = Buffer.new()
	for i in 30:
		queue.receive(n + i, {"seq": n + i})
	var first = queue.consume().get("seq")
	for i in 12:
		queue.consume()
	var held = 0
	for tick in 32:
		if queue.consume().get("seq") == n + 29:
			held += 1
	return [first, queue.dropped, queue.lost, held, queue.last_seq]


func peers(n: int):
	var a = Buffer.new()
	var b = Buffer.new()
	for i in 124:
		a.receive(n + i, {"seq": n + i})
	for i in 120:
		b.receive(n + i, {"seq": n + i})
		if i >= 4:
			b.receive(n + i - 4, {"seq": -1})
		if i == 60:
			a.reset()
		if i < 60:
			a.consume()
		b.consume()
	return [a.depth(), a.dropped, a.applied, b.duplicates, b.lost, b.last_seq]


func handoff(n: int):
	var queue = Buffer.new()
	queue.receive(n, {"seq": n})
	queue.consume()
	queue.receive(n + 50, {"seq": n + 50})
	queue.reset()
	var floor_after_jump = queue.last_seq
	queue.receive(n + 7, {"seq": n + 7})
	return [floor_after_jump, queue.consume().get("seq"), queue.lost, queue.dropped, queue.applied]
