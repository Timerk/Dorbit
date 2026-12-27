extends SceneTree
const Buffer = preload("res://input_buffer.gd")


func apply_input(q, seq):
	q.receive(seq, {"seq": seq, "boost": true})
	return q.consume().get("seq")


func run(sample):
	var n = sample[0]
	var jump = sample[1]
	var depth = sample[2]
	var q = Buffer.new()
	apply_input(q, n)
	apply_input(q, n + 2)
	q.receive(n + jump * 3, {"seq": -1})
	q.reset()
	var idle = q.consume().is_empty()
	var first = apply_input(q, n + jump)
	q.reset()
	var second = apply_input(q, n + jump * 2)
	for seq in [n + 1, n + 1, n + jump - 1]:
		q.receive(seq, {})
	var lives = [idle, first, second, q.lost, q.late, q.duplicates, q.dropped, q.depth()]

	# Keep one gap outstanding while newer gaps arrive late.
	q = Buffer.new()
	apply_input(q, n)
	for i in range(1, sample[3] + 1):
		apply_input(q, n + 2 * i)
		if i > 1:
			q.receive(n + 2 * i - 1, {})
	q.receive(n + 1, {})
	q.receive(n + 1, {})
	var sparse = [q.lost, q.late, q.duplicates]

	# Maintain a surplus for one complete catch-up window.
	q = Buffer.new()
	for i in depth:
		q.receive(n + i, {"seq": n + i})
	for i in 120:
		apply_input(q, n + depth + i)
	var window = [q.depth(), q.dropped, q.lost, q.last_seq, q.consume().get("seq")]
	return {"resets": lives, "sparse": sparse, "catch_up": window}
