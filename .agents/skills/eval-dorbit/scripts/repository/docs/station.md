# Station rules

A pilot has one revision across all services. Old records default to revision
zero, an empty research tree and starter counts for missing ammo keys. Keep
all existing values and unrelated fields. Restore must be a deep copy.

Station.view is a snapshot for the UI. Show current wallet, available and
spent points, next reset price, promised research per hunt and all ammo counts.
Station.preview returns the same receipt a successful submit would produce.
Neither API may modify the pilot or command. Treat event sequences at or
below the current revision as stale, including after reload. Gaps are legal.

Commands.apply operates on a working copy. Session.submit offers a complete
snapshot with the accepted revision to persist exactly once, before changing
live state. A refused save returns {} and leaves the request retryable.
Invalid, stale and no-op commands return {} without writing. On success the
live state must equal the saved record and share no mutable data with it.

- kill advances only an unfinished hunt of the matching kind by one. Return
  progress. claim settles all finished hunts in offer order. Skip any reward
  exceeding the wallet cap and keep that run pending. Preserve saved objectives,
  credits and point awards, including zero. Only missing points use the offer.
  Return paid names, total credits and points granted before the research cap.
- learn spends one point and the next level's Foundry costs. Follow the tree,
  prerequisites and level limits. Keep empty stock slots. Return level.
  reset requires spent points and costs 100,000 credits doubled per previous
  reset, capped at 2 billion. Refund all levels up to the point cap, retain
  unspent points and never restore spent stock. Count resets up to 64.
  Return charged credits. Catalog and effect values must stay unchanged.
- buy accepts 1 through 10,000 batches of 100 shots each. Catalog prices are
  per batch. A purchase can exactly fill a stack or empty the wallet. Reject
  unknown kinds, reserved x4, insufficient funds or overflow as a whole.
  Return shots and charged credits. Rockets and lasers share one inventory.

All quantities, balances and sequences are integers. The wire fields and
receipt shapes in the project are public. Keep services independent, including
the supplied catalog, eligibility and validation APIs.
