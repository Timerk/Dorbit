class_name RequestBudget
extends RefCounted
## Per-peer token bucket for client requests that can save the ledger.
##
## Station, Skylab, trade, contract and repair requests can each rewrite the
## whole pilot ledger on the server's main thread. The UI keeps at most one
## station or trade request in flight and refreshes Skylab every 15 seconds, so
## people never approach these limits; a modified or faulty client that floods
## requests receives a busy reply instead of stalling combat for everyone.

## Sustained requests per second for one peer.
const RATE := 10.0
## Requests a peer may send at once after being idle.
const BURST := 20.0
const BUSY := "Server busy. Try again."
## Always true in the game. Network tests send requests back to back at machine
## speed to check protocol, not pacing, and turn it off; the budget's own test
## turns it back on.
static var enforced := true

var tokens: Dictionary[int, float] = {}
var updated: Dictionary[int, int] = {}
# Peers already reported as over budget in their current burst.
var limited: Dictionary[int, bool] = {}


## Spends one token for `id`. Returns false, without spending, when it has none.
func allow(id: int, now_msec: int = Time.get_ticks_msec()) -> bool:
	if not enforced:
		return true
	var last: int = updated.get(id, now_msec)
	var saved: float = tokens.get(id, BURST)
	var available := minf(saved + maxi(now_msec - last, 0) / 1000.0 * RATE, BURST)
	updated[id] = now_msec
	if available >= BURST:
		limited.erase(id) # A full bucket ends the reported burst.
	if available < 1.0:
		tokens[id] = available
		if not limited.has(id):
			limited[id] = true
			print("Peer %d exceeded the request budget; replying busy." % id)
		return false
	tokens[id] = available - 1.0
	return true


func forget(id: int) -> void:
	tokens.erase(id)
	updated.erase(id)
	limited.erase(id)
