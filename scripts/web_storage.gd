class_name WebStorage
extends RefCounted
## Browser storage for the offline save. Godot keeps `user://` in an in-memory
## filesystem and copies it to IndexedDB at the next frame after a written file
## closes, without reporting failures to the game. This bridge runs those copies
## in order, records failures for OfflineAuthority, and bounds every step.
##
## Slow frames (a software renderer, a busy device) delay IndexedDB's answers,
## so one slow copy is not a failure. A copy that reports an error is retried
## with backoff, and a copy still unanswered is waited for, never abandoned, so
## copies never overlap or land out of order and later writes stay queued
## behind it. A copy settles only once its IndexedDB transaction is over, even
## when IDBFS reported a failed write early. Only an error on every attempt, or
## a copy unanswered for STALL_MSEC of play time, is reported. That failure is
## final: the bridge copies nothing more until the page reloads, since the
## unanswered copy may still land and no later copy may land after it. Play
## time advances with animation frames, at most FRAME_MSEC per frame, and not
## at all while the page draws no frames (a background tab), so the limit
## stretches as the frame rate drops.
##
## It also claims an origin-wide Web Lock: browser tabs share IndexedDB but not
## their in-memory files, so only the tab that gets the lock at once saves. Its
## copy of the save is reloaded from IndexedDB under the lock first. Other tabs
## never copy the offline save folder to IndexedDB.
##
## The copy follows a write by about a frame, so closing the tab or a crash can
## lose the last change. OfflineStore writes combat use about once a second.

const LOCK_NAME := "dorbit-offline-pilot"
## The browser must answer the lock request within this time.
const CLAIM_MSEC := 5000
## An IndexedDB copy or reload unanswered for this much play time fails.
const STALL_MSEC := 60000
## A copy slower than this much play time is logged to the console.
const SLOW_MSEC := 10000
## The most play time one animation frame adds.
const FRAME_MSEC := 50
## Attempts at a copy or reload whose storage reports an error.
const ATTEMPTS := 4
## The wait before the second attempt; each later wait is four times longer.
const RETRY_MSEC := 500

# Runs inside Godot's module scope (JavaScriptBridge.eval without the global
# context), where Emscripten's FS and IDBFS and Godot's GodotFS are visible.
const SCRIPT := """(function () {
	if (window.dorbitStorage) { return "installed"; }
	var FOLDER = /\\/%s(\\/|$)/;
	var STALL = %d, SLOW = %d, FRAME = %d, ATTEMPTS = %d, RETRY = %d;
	var s = { error: "", lock: "none", detail: "", requested: 0, committed: 0, played: 0 };
	window.dorbitStorage = s;
	function text(error) { return String((error && (error.message || error.name)) || error); }
	function mounts() {
		return FS.getMounts(FS.root.mount).filter(function (mount) { return mount.type === IDBFS; });
	}
	function only(set, inside) {
		var entries = {};
		Object.keys(set.entries).forEach(function (path) {
			if (FOLDER.test(path) === inside) { entries[path] = set.entries[path]; }
		});
		set.entries = entries;
		return set;
	}
	// Only the lock owner copies the offline save folder. Another tab's copy is
	// stale, and IndexedDB would take it over the owner's newer save.
	function owned(set) { return s.lock === "held" ? set : only(set, false); }
	// IDBFS copies an entry only when its timestamp differs, so a replacement
	// with the same timestamp would be skipped while the copy still succeeds.
	// The offline save folder is copied in the lock owner's direction every time.
	function stale(set) {
		Object.keys(set.entries).forEach(function (path) {
			if (FOLDER.test(path)) { set.entries[path] = Object.assign({}, set.entries[path], { timestamp: new Date(NaN) }); }
		});
		return set;
	}
	// Emscripten lists changed files before reading the database and reads them
	// after. Reading the database first and then listing and reading local files
	// in one task stores a single moment of the save. `load` copies the other way,
	// for the offline save folder only.
	// IDBFS reports the first failed request at once, but cancels its abort, so
	// the copy's other writes may still commit afterwards. IndexedDB starts a
	// transaction only after every earlier one on the same store has finished,
	// so a later read waits until the failed copy's transaction is over.
	function finished(db, then) {
		try {
			var transaction = db.transaction([IDBFS.DB_STORE_NAME], "readonly");
			transaction.oncomplete = transaction.onabort = transaction.onerror = function (e) {
				if (e && e.preventDefault) { e.preventDefault(); }
				then();
			};
			transaction.objectStore(IDBFS.DB_STORE_NAME).count();
		} catch (e) { then(); }
	}
	function copy(mount, load) {
		return new Promise(function (resolve) {
			function done(error) { resolve(error ? text(error) : ""); }
			try {
				IDBFS.getRemoteSet(mount, function (error, remote) {
					if (error) { done(error); return; }
					// Settles once the copy's transaction is over, whatever it stored.
					function copied(copyError) {
						if (copyError) { finished(remote.db, function () { done(copyError); }); }
						else { done(null); }
					}
					try {
						IDBFS.getLocalSet(mount, function (localError, local) {
							if (localError) { done(localError); return; }
							try {
								if (load) { IDBFS.reconcile(only(remote, true), stale(only(local, true)), copied); }
								else if (s.lock === "held") { IDBFS.reconcile(local, stale(remote), copied); }
								else { IDBFS.reconcile(owned(local), owned(remote), copied); }
							} catch (e) { copied(e); }
						});
					} catch (e) { done(e); }
				});
			} catch (e) { done(e); }
		});
	}
	function copies(load) {
		try {
			var chain = Promise.resolve("");
			mounts().forEach(function (mount) {
				chain = chain.then(function (error) { return error || copy(mount, load); });
			});
			return chain.catch(text);
		} catch (e) { return Promise.resolve(text(e)); }
	}
	// Play time (`s.played`) advances with animation frames, at most FRAME per
	// frame, while a copy is waited for. Slow frames stretch the stall limit, and
	// a page that draws no frames never reaches it.
	var waiting = null, last = 0;
	function frame(now) {
		if (!waiting) { last = 0; return; }
		if (last) { s.played += Math.min(Math.max(now - last, 0), FRAME); }
		last = now;
		var waited = s.played - waiting.since;
		if (!waiting.slow && waited >= SLOW) {
			waiting.slow = true;
			console.warn("Dorbit: browser storage is slow; still waiting for it to save.");
		}
		if (waited >= STALL) {
			var stalled = waiting;
			waiting = null;
			last = 0;
			stalled.stall();
			return;
		}
		requestAnimationFrame(frame);
	}
	function wait(stall) {
		var start = !waiting;
		waiting = { since: s.played, slow: false, stall: stall };
		if (start) { last = 0; requestAnimationFrame(frame); }
		return waiting;
	}
	var tail = Promise.resolve();
	var pending = null;
	// Set by the first failure a task reports. Copying then stops for the life
	// of the page: a copy that went unanswered may still land, and a later one
	// must not land after the player was told their changes may be lost.
	var failed = "";
	function fail(error) {
		if (!failed) {
			failed = error;
			console.error("Dorbit: browser storage stopped: " + error);
		}
		return failed;
	}
	// Runs storage tasks one at a time, resolving with an error text. A task
	// retries an error after RETRY, 4 x RETRY... and fails after ATTEMPTS tries.
	// A try still unanswered after STALL of play time fails without being
	// abandoned. After a failure every queued and later task fails at once
	// without copying, so copies never overlap or follow a failure. `started`
	// receives the request count as each try begins; `skip` lets a task that
	// has nothing left to copy succeed without copying.
	function enqueue(load, started, skip) {
		var report;
		var task = new Promise(function (resolve) { report = resolve; });
		tail = tail.then(function () {
			if (failed) { report(failed); return; }
			if (skip && skip()) { report(""); return; }
			return new Promise(function (finish) {
				var tries = 0;
				function attempt() {
					tries += 1;
					if (started) { started(s.requested); }
					var stalled = false;
					var watch = wait(function () {
						stalled = true;
						report(fail("browser storage did not answer for " + Math.round(STALL / 1000) + " s"));
						finish();
					});
					copies(load).then(function (error) {
						if (waiting === watch) { waiting = null; }
						if (stalled) { return; }
						if (error && tries < ATTEMPTS) {
							console.warn("Dorbit: browser storage failed (" + error + "); trying again.");
							setTimeout(attempt, RETRY * Math.pow(4, tries - 1));
							return;
						}
						if (error) { report(fail(tries > 1 ? error + " (tried " + tries + " times)" : error)); }
						else { report(""); }
						finish();
					});
				}
				attempt();
			});
		});
		return task;
	}
	// Each request gets a number; `committed` is the highest one whose copy,
	// started after the request, reached IndexedDB.
	s.sync = function () {
		s.requested += 1;
		if (!pending) {
			var covered = 0;
			var task = pending = enqueue(false, function (count) {
				// Retries keep covering newer requests, but a newer task stays pending.
				if (pending === task) { pending = null; }
				covered = count;
			}, function () {
				// An earlier task's retry may already have copied every request.
				if (pending === task) { pending = null; }
				if (s.committed < s.requested) { return false; }
				covered = s.requested;
				return true;
			}).then(function (error) {
				if (error) { if (!s.error) { s.error = error; } }
				else if (covered > s.committed) { s.committed = covered; }
				return error || null;
			});
		}
		return pending;
	};
	s.request = function () { s.sync(); return s.requested; };
	// Godot copies after closing written files; run those copies through the queue.
	GodotFS.sync = s.sync;
	s.claim = function () {
		if (s.lock !== "none") { return s.lock; }
		if (!navigator.locks || !navigator.locks.request) {
			s.lock = "unsupported";
			s.detail = "no Web Locks";
			return s.lock;
		}
		s.lock = "checking";
		function unsupported(reason) {
			if (s.lock === "checking") { s.lock = "unsupported"; s.detail = reason; }
		}
		var timer = setTimeout(function () { unsupported("the lock request did not finish"); }, %d);
		var request;
		try {
			request = navigator.locks.request("%s", { ifAvailable: true }, function (lock) {
				clearTimeout(timer);
				if (s.lock !== "checking") { return null; }
				if (!lock) { s.lock = "busy"; return null; }
				s.lock = "loading";
				var release;
				var held = new Promise(function (resolve) { release = resolve; });
				// Another tab may have saved since this page loaded its files.
				enqueue(true).then(function (error) {
					if (error) {
						s.lock = "failed";
						s.detail = error;
						release();
					} else {
						s.lock = "held";
					}
				});
				// Held until the page closes, unless the reload failed.
				return held;
			});
		} catch (e) {
			request = Promise.reject(e);
		}
		Promise.resolve(request).catch(function (e) {
			clearTimeout(timer);
			unsupported(text(e));
		});
		return s.lock;
	};
	return "installed";
})()"""

static var installed := false


static func install() -> bool:
	if not installed and OS.has_feature("web"):
		var folder := OfflineAuthority.DIRECTORY.trim_prefix("user://")
		installed = str(JavaScriptBridge.eval(SCRIPT % [folder, STALL_MSEC, SLOW_MSEC, FRAME_MSEC, ATTEMPTS, RETRY_MSEC, CLAIM_MSEC, LOCK_NAME], false)) == "installed"
	return installed


## Starts or reads the tab's claim on the offline save: "checking", "loading"
## (reloading the save under the lock), "held", "busy" (another tab has it),
## "unsupported" (tabs cannot be coordinated) or "failed" (the reload failed).
static func claim() -> String:
	if not install():
		return "unsupported"
	return str(JavaScriptBridge.eval("dorbitStorage.claim()", true))


## Why the claim is "unsupported" or "failed".
static func detail() -> String:
	return str(JavaScriptBridge.eval("dorbitStorage.detail", true)) if installed else "storage bridge unavailable"


## Copies `user://` to IndexedDB now. Returns a ticket for committed(), or 0
## when this page has no bridge.
static func request_sync() -> int:
	return int(JavaScriptBridge.eval("dorbitStorage.request()", true)) if installed else 0


## True once a copy started after request_sync() returned `ticket` has reached
## IndexedDB. A failed copy is reported by take_error() instead.
static func committed(ticket: int) -> bool:
	return not installed or int(JavaScriptBridge.eval("dorbitStorage.committed", true)) >= ticket


## The first IndexedDB failure since the last call, or an empty string.
static func take_error() -> String:
	if not installed:
		return ""
	var error := str(JavaScriptBridge.eval("(function () { var e = dorbitStorage.error; dorbitStorage.error = ''; return e; })()", true))
	return "" if error == "<null>" else error
