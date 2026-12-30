# Station simulation

These are self-contained excerpts for a local headless simulation. A state
is a saved dictionary for one service with a shared command sequence.
Inputs are well formed. Preserve unknown fields, including nested metadata.
Keep the existing public entry points and response shapes.

## Lifecycle

- A restored record is an independent copy. Old records missing the last
  accepted sequence start at zero. Commands with a sequence less than or
  equal to the last accepted one are stale.
- A preview returns the receipt the command would produce on success.
  Planning and preview must leave both arguments unchanged. Invalid, stale
  or inapplicable commands have an empty receipt and make no writes.
- On a valid command the server offers one complete independent record to
  the save callback, including the new sequence. The callback can retain
  its argument. Only after success may the live state change. On rejection
  return an empty receipt and leave everything retryable.
- After success, live state and saved record must be equal and independent.
  Replaying an accepted sequence after reload does nothing. Commands and
  unrelated data must never be modified.

## Operations

**Deliver.** Stock left the lab and capacity was checked at dispatch. A
nonempty manifest arrives in full at or after its due time, on the original
hull, even if the pilot switched ships or filled the hold. Merge each stack
and clear the manifest. Missing hulls leave the shipment pending. A
successful receipt identifies the hull and total units delivered.

**Refine.** Produce exactly the requested positive number of units on the
active hull. Use the existing recipes. Consume existing ingredients first,
then make missing intermediates from raw ore. Shared inputs can only be
spent once. Remove empty stacks. Reject the entire request on shortage
or unknown output. Return the output ore and count made.

**Award.** Split a positive credit pool equally among connected contributors
to this enemy life. Count each numeric peer once, including rescued or
downed pilots. Only positive damage from the current connection qualifies.
Distribute leftover credits in ascending numeric peer order. Award each
eligible pilot one kill even if their share rounds to zero. Store the life
in the cleared list once. Ignore a cleared life even under a new command
sequence. No contributors means no award. Receipts map string peer IDs to
shares under `shares`.

## Local tools

`python check.py --list` lists available scenarios. `python check.py NAME ...`
runs selected scenarios in headless Godot. The scenario script shows the
input and output formats. Only application GDScript is editable. The local
runner, scenarios, documentation and any skill files are read-only.
