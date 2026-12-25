# Station incident workspace

This is a runnable slice of Dorbit. The scripts directory contains the game
rules with explicit preloads and reduced infrastructure dependencies. The
server, storage and client adapters model the station boundary in memory.
Read docs/station.md and tests/journey.gd. Keep public functions callable
independently, even when a caller could work around an error.

Run `python check.py --list` and `python check.py NAME ...` here. Each named
journey prints observations, not a pass/fail verdict. Compare the results
against the rules. Arguments are well formed, but a request may be stale,
unaffordable or ineligible. Only the local check tool can execute code.

Add a focused integration test in tests/regression.gd. Its static run()
must return a boolean, false on the original project and true after repair,
without errors. Construct your own inputs, exercise at least two interacting
layers and assert an externally observable outcome. Do not read files,
identify the version, print results, depend on the journey driver or rely
on global state. Use `python check.py regression` to exercise it. The tool
runs your current test in separate projects with the original and working
application. Look for an original result of False and a repaired result of
True. Do not copy or revert files to compare versions. A script error is
never a failing test. The regression check counts once in your check list.

Each journey also prints a Receipts line in JSON. For answer.json use the
object from one journey that directly exercises the reported incident on
the final revision. Keep a neighboring service as separate evidence.
