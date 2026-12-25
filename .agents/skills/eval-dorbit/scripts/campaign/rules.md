## Campaign extension

Pilot reports can be incomplete. Use the contract below to resolve conflicts.
Explain your assumptions and why the chosen layer owns each invariant.
These extra rules apply to this simulation only.

- A strike uses 1 through 100 shots from one laser stack (x1 through x4,
  including earned x4). Require enough shots and a matching unfinished hunt.
  Spend exactly shots and advance one kill. Return progress and remaining
  (the new stack size). Never claim automatically. A rocket is not a laser.
- An order carries a list called steps of 1 through 6 ordinary commands
  including strikes, without sequences. No nested orders. Apply in list
  order to a single draft so later steps may use earlier rewards. Return
  {"results": [receipt, ...]} if every step succeeds. Any empty receipt
  cancels the entire order. Commands.apply itself must leave its input
  unchanged on failure. Only the outer sequence advances on persistence.
  Do not mutate requests. Preview and submit must both support these actions.
- Two consoles share a durable record. Session.sync(pilot, event, read, commit)
  uses the latest read() as its base even when the local pilot is stale.
  The borrowed record is read-only. Use the same command rules as submit.
  Offer a complete independent snapshot to commit(base_revision, record).
  An "ok" response publishes that snapshot and returns the receipt.
  On "conflict", read again and recompute once, including eligibility and
  sequence checks. A second conflict ends the attempt. A "refused" response
  ends it immediately. Invalid or stale actions never call commit. On any
  failure return {} and refresh the local pilot from the latest durable state.
  A conflict can include another purchase or consume the proposed sequence.
  Do not publish speculative state during callbacks. After return, the local
  pilot and durable record must have equal values and independent nested data.
  No callbacks race outside commit. The original submit API stays available.

The driver logs quotes against the latest state before any competing writes,
direct draft behavior, each attempted commit, receipts, and state after
reconnect. A quote may differ from a receipt after a conflict. The driver
simulates competitors deterministically. It does not measure thread timing.
