extends SceneTree
const Hunts = preload("res://hunting_contracts.gd")
const CAP = 2_000_000_000


func order(n: int):
	var runs = {
		"heavy": {"type": "heavy", "required": 1, "progress": 1, "reward": 100 + n},
		"sentinel": {"type": "sentinel", "required": 2, "progress": 2, "reward": 500 + n},
		"scout": {"type": "scout", "required": 3, "progress": 3, "reward": 200 + n, "research": 7},
	}
	var saved = runs.duplicate(true)
	var first = Hunts.settle(runs, CAP - 300 - 2 * n)
	var retry = Hunts.settle(first.contracts, CAP - 500 - n)
	var again = Hunts.settle(retry.contracts, 0)
	return [first.paid, first.credits, first.research, first.contracts.keys(), retry.reward, retry.research, again.reward, saved == runs]


func blocked(n: int):
	var runs = {"scout": {"type": "scout", "required": 1, "progress": 1, "reward": n}}
	var result = Hunts.settle(runs, CAP - n + 1)
	return [result.credits, result.reward, result.research, result.paid, result.contracts.size()]


func history(n: int):
	var runs = {
		"scout": {"type": "scout", "required": 4, "progress": 4, "reward": n, "research": 0},
		"sentinel": {"type": "sentinel", "required": 1, "progress": 1, "reward": n * 2},
		"heavy": {"type": "heavy", "required": 2, "progress": 1, "reward": 800},
	}
	var result = Hunts.settle(runs, n)
	return [result.paid, result.credits, result.reward, result.research, result.contracts.keys(), runs.size()]


func pending(n: int):
	var runs = {"scout": {"type": "scout", "required": n, "progress": n - 1, "reward": 10}}
	var result = Hunts.settle(runs, 25)
	return [result.credits, result.reward, result.research, result.paid, is_same(result.contracts, runs)]
