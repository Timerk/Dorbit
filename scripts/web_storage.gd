class_name WebStorage
extends RefCounted
## Browser storage for the offline save. Godot keeps `user://` in an in-memory
## filesystem and copies it to IndexedDB at the next frame after a written file
## closes, without reporting failures to the game. This bridge runs those copies
## in order, records failures for OfflineAuthority, and bounds every step.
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
## Each IndexedDB copy or reload must finish within this time.
const TASK_MSEC := 10000

# Runs inside Godot's module scope (JavaScriptBridge.eval without the global
# context), where Emscripten's FS and IDBFS and Godot's GodotFS are visible.
const SCRIPT := """(function () {
	if (window.dorbitStorage) { return "installed"; }
	var FOLDER = /\\/%s(\\/|$)/;
	var s = { error: "", lock: "none", detail: "", requested: 0, committed: 0 };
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
	function copy(mount, load) {
		return new Promise(function (resolve) {
			function done(error) { resolve(error ? text(error) : ""); }
			try {
				IDBFS.getRemoteSet(mount, function (error, remote) {
					if (error) { done(error); return; }
					try {
						IDBFS.getLocalSet(mount, function (localError, local) {
							if (localError) { done(localError); return; }
							try {
								if (load) { IDBFS.reconcile(only(remote, true), stale(only(local, true)), done); }
								else if (s.lock === "held") { IDBFS.reconcile(local, stale(remote), done); }
								else { IDBFS.reconcile(owned(local), owned(remote), done); }
							} catch (e) { done(e); }
						});
					} catch (e) { done(e); }
				});
			} catch (e) { done(e); }
		});
	}
	function bounded(promise) {
		return new Promise(function (resolve) {
			var timer = setTimeout(function () { resolve("browser storage did not answer"); }, %d);
			promise.then(function (error) { clearTimeout(timer); resolve(error); });
		});
	}
	var tail = Promise.resolve("");
	var pending = null;
	// Runs storage tasks one at a time, each bounded, resolving with an error
	// text. `started` receives the request count when the task begins.
	function enqueue(load, started) {
		var task = tail.then(function () {
			if (started) { started(s.requested); }
			var chain = Promise.resolve("");
			mounts().forEach(function (mount) {
				chain = chain.then(function (error) { return error || copy(mount, load); });
			});
			return bounded(chain);
		}).catch(function (e) { return text(e); });
		tail = task;
		return task;
	}
	// Each request gets a number; `committed` is the highest one whose copy,
	// started after the request, reached IndexedDB.
	s.sync = function () {
		s.requested += 1;
		if (!pending) {
			var covered = 0;
			pending = enqueue(false, function (count) { pending = null; covered = count; }).then(function (error) {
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
		installed = str(JavaScriptBridge.eval(SCRIPT % [folder, TASK_MSEC, CLAIM_MSEC, LOCK_NAME], false)) == "installed"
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
