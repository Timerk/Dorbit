class_name WebStorage
extends RefCounted
## Browser storage for the offline save. Godot keeps `user://` in an in-memory
## filesystem and copies it to IndexedDB only after a file closes, without
## reporting failures to the game. This bridge schedules those copies itself,
## including for the combat journal, which stays open, and records failures.
##
## It also claims an origin-wide Web Lock: browser tabs share IndexedDB but not
## their in-memory files, so only one tab may run the offline save at a time.

## Combat journal appends reach IndexedDB within this many milliseconds.
const JOURNAL_SYNC_MSEC := 1000
const LOCK_NAME := "dorbit-offline-pilot"

# Runs inside Godot's module scope (JavaScriptBridge.eval without the global
# context), where Emscripten's FS and IDBFS and Godot's GodotFS are visible.
const SCRIPT := """(function () {
	if (window.dorbitStorage) { return "installed"; }
	var s = { requested: 0, durable: 0, error: "", lock: "none" };
	window.dorbitStorage = s;
	var running = false;
	var waiters = [];
	var timer = null;
	function mounts() {
		return FS.getMounts(FS.root.mount).filter(function (mount) { return mount.type === IDBFS; });
	}
	// A tab waiting for the lock still saves its settings, but its copy of the
	// offline save is stale: IndexedDB would take it over the owner's newer save.
	function owned(set) {
		if (s.lock === "held" || s.lock === "unsupported") { return set; }
		var entries = {};
		Object.keys(set.entries).forEach(function (path) {
			if (!/\\/%s(\\/|$)/.test(path)) { entries[path] = set.entries[path]; }
		});
		set.entries = entries;
		return set;
	}
	// Emscripten lists changed files before reading the database and reads them
	// after. Listing and reading in one task stores a single moment of the save.
	function syncMount(mount) {
		return new Promise(function (resolve) {
			IDBFS.getRemoteSet(mount, function (error, remote) {
				if (error) { resolve(error); return; }
				IDBFS.getLocalSet(mount, function (localError, local) {
					if (localError) { resolve(localError); return; }
					IDBFS.reconcile(owned(local), owned(remote), function (saveError) { resolve(saveError || null); });
				});
			});
		});
	}
	function run() {
		running = true;
		var target = s.requested;
		var batch = waiters;
		waiters = [];
		var chain = Promise.resolve(null);
		mounts().forEach(function (mount) {
			chain = chain.then(function (error) { return error ? error : syncMount(mount); });
		});
		chain.then(function (error) {
			if (error) { s.error = String(error.message || error.name || error); }
			else if (target > s.durable) { s.durable = target; }
			running = false;
			batch.forEach(function (resolve) { resolve(error); });
			if (waiters.length) { run(); }
		});
	}
	s.sync = function () {
		return new Promise(function (resolve) {
			waiters.push(resolve);
			if (!running) { run(); }
		});
	};
	// Godot syncs after closing files; queue those with the save's own syncs.
	GodotFS.sync = s.sync;
	s.mark = function (checkpoint) {
		s.requested += 1;
		if (timer !== null) {
			if (!checkpoint) { return; }
			clearTimeout(timer);
		}
		timer = setTimeout(function () { timer = null; s.sync(); }, checkpoint ? 0 : %d);
	};
	function flush() {
		if (s.requested > s.durable) { s.sync(); }
	}
	document.addEventListener("visibilitychange", function () {
		if (document.visibilityState === "hidden") { flush(); }
	});
	window.addEventListener("pagehide", flush);
	s.claim = function () {
		if (s.lock !== "none") { return s.lock; }
		if (!navigator.locks) { s.lock = "unsupported"; return s.lock; }
		s.lock = "checking";
		navigator.locks.request("%s", { ifAvailable: true }, function (lock) {
			if (lock) {
				s.lock = "held";
				return new Promise(function () {});
			}
			s.lock = "busy";
			navigator.locks.request("%s", function () {
				s.lock = "loading";
				// The other tab saved while this one waited: load its save first.
				FS.syncfs(true, function (error) {
					if (error) { console.error("Dorbit could not reload the offline save: " + error); }
					s.lock = "held";
				});
				return new Promise(function () {});
			});
			return null;
		});
		return s.lock;
	};
	return "installed";
})()"""

static var installed := false


## True when this page stores `user://` in IndexedDB.
static func persistent() -> bool:
	return OS.has_feature("web") and OS.is_userfs_persistent()


static func install() -> bool:
	if not installed and OS.has_feature("web"):
		installed = str(JavaScriptBridge.eval(SCRIPT % [OfflineAuthority.DIRECTORY.trim_prefix("user://"), JOURNAL_SYNC_MSEC, LOCK_NAME, LOCK_NAME], false)) == "installed"
	return installed


## Starts or reads the tab's claim on the offline save: "checking", "held",
## "busy" (another tab has it; this one waits for it), "loading" or
## "unsupported" (no Web Locks, so tabs are not coordinated).
static func claim() -> String:
	return str(JavaScriptBridge.eval("dorbitStorage.claim()", true)) if install() else "unsupported"


## Schedules an IndexedDB copy: now after a checkpoint, soon after a journal append.
static func mark(checkpoint: bool) -> void:
	if persistent() and install():
		JavaScriptBridge.eval("dorbitStorage.mark(%s)" % ("true" if checkpoint else "false"), true)


## The first IndexedDB failure since the last call, or an empty string.
static func take_error() -> String:
	if not installed:
		return ""
	var error := str(JavaScriptBridge.eval("(function () { var e = dorbitStorage.error; dorbitStorage.error = ''; return e; })()", true))
	return "" if error == "<null>" else error


## True when every scheduled copy has reached IndexedDB.
static func synced() -> bool:
	return not installed or bool(JavaScriptBridge.eval("dorbitStorage.durable >= dorbitStorage.requested", true))
