"""The browser storage bridge in scripts/web_storage.gd must keep the offline
session alive through slow or briefly failing IndexedDB copies, without losing,
overlapping or reordering them, and must still fail closed when storage keeps
failing or never answers.

The test runs the bridge script exactly as shipped, with Node.js, against a
stand-in for Emscripten's IDBFS whose copies can fail, or wait until released.
Animation frames and their timestamps are driven by the test.
"""

import json
from pathlib import Path
import re
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "scripts/web_storage.gd").read_text(encoding="utf-8")


def constant(name: str) -> str:
    match = re.search(r"^const %s := (.+)$" % name, SOURCE, re.M)
    if match is None:
        raise AssertionError(f"scripts/web_storage.gd has no {name}")
    return match.group(1).strip().strip('"')


def bridge_script(retry_msec: int) -> str:
    """The SCRIPT constant with its format arguments filled in as install() does.
    Retries wait `retry_msec` instead, so the test does not sleep for seconds."""
    script = re.search(r'const SCRIPT := """(.*?)"""', SOURCE, re.S).group(1)
    # GDScript string escapes: the source holds \\/ for a regex's \/.
    script = script.replace("\\\\", "\\")
    arguments = re.search(r"SCRIPT % \[(.*?)\]", SOURCE).group(1).split(",")
    values = {
        "folder": "offline-pilot",
        "RETRY_MSEC": str(retry_msec),
    }
    for argument in [a.strip() for a in arguments]:
        value = values.get(argument) or constant(argument)
        script = re.sub(r"%[sd]", lambda _: value, script, count=1)
    if re.search(r"%[sd]", script):
        raise AssertionError("SCRIPT has more placeholders than install() fills")
    return script


HARNESS = r"""
const vm = require('vm');
const config = JSON.parse(require('fs').readFileSync(0, 'utf8'));
const SAVE = '/userfs/offline-pilot/pilots.json';
const SETTINGS = '/userfs/settings.cfg';

function world() {
	const local = {}, remote = {};
	// Behaviours for the next copies: 'ok'; 'error' (nothing stored); 'hold'
	// (answers when released); 'partial' (like IDBFS when one write fails: the
	// error is reported at once, and the transaction stays open until released,
	// then commits the save file only).
	const plan = [];
	const held = [];        // copies waiting for release()
	const open = [];        // copy transactions that are not over yet
	const barriers = [];    // later read transactions, waiting for earlier copies
	const log = { copies: 0, overlap: 0, warnings: [], remoteHistory: [], lockReleased: false };
	const frames = [];
	const mount = { type: null };
	// IndexedDB starts a transaction only once every earlier one on its store is over.
	function startBarriers() {
		setImmediate(() => {
			for (const barrier of barriers.splice(0)) {
				if (barrier.after.some((tx) => open.includes(tx))) barriers.push(barrier);
				else if (barrier.tx.oncomplete) barrier.tx.oncomplete({});
			}
		});
	}
	const db = {
		transaction(names, mode) {
			if (mode !== 'readonly') throw new Error('the bridge only reads');
			const tx = { objectStore: () => ({ count() {} }) };
			barriers.push({ tx, after: open.slice() });
			startBarriers();
			return tx;
		},
	};
	const IDBFS = {
		DB_STORE_NAME: 'FILE_DATA',
		getRemoteSet(m, cb) { Promise.resolve().then(() => cb(null, { type: 'remote', db, entries: entries(remote) })); },
		getLocalSet(m, cb) { Promise.resolve().then(() => cb(null, { type: 'local', entries: entries(local) })); },
		reconcile(src, dst, cb) {
			log.copies += 1;
			if (open.length) log.overlap += 1;
			const from = src.type === 'local' ? local : remote, to = src.type === 'local' ? remote : local;
			// Emscripten reads every file when the copy starts and stores them at the end.
			const contents = {};
			Object.keys(src.entries).forEach((path) => { contents[path] = from[path]; });
			const behaviour = plan.length ? plan.shift() : 'ok';
			const tx = {};
			open.push(tx);
			const close = (paths) => {
				open.splice(open.indexOf(tx), 1);
				paths.forEach((path) => { to[path] = contents[path]; });
				if (to === remote && paths.length) log.remoteHistory.push(remote[SAVE]);
				startBarriers();
			};
			const all = Object.keys(contents);
			const error = () => new Error('QuotaExceededError');
			if (behaviour === 'hold') held.push(() => { close(all); cb(null); });
			else if (behaviour === 'partial') {
				setImmediate(() => cb(error()));
				held.push(() => close(all.filter((path) => path === SAVE)));
			} else setImmediate(() => { close(behaviour === 'error' ? [] : all); cb(behaviour === 'error' ? error() : null); });
		},
	};
	mount.type = IDBFS;
	function entries(files) {
		const out = {};
		Object.keys(files).forEach((path) => { out[path] = { timestamp: new Date(1) }; });
		return out;
	}
	const context = {
		FS: { root: { mount: {} }, getMounts: () => [mount] },
		IDBFS,
		GodotFS: {},
		navigator: { locks: { request(name, options, cb) {
			const held = Promise.resolve(cb({ name }));
			held.then(() => { log.lockReleased = true; });
			return held;
		} } },
		requestAnimationFrame: (cb) => { frames.push(cb); },
		setTimeout, clearTimeout, Promise, Object, Math, String, Date,
		console: { warn: (text) => log.warnings.push(text), log() {}, error() {} },
	};
	context.window = context;
	vm.createContext(context);
	vm.runInContext(config.script, context);
	const s = context.dorbitStorage;
	let now = 1000;
	return {
		s, local, remote, plan, log,
		// Draws `count` frames `gap` ms apart, letting storage answer between them.
		async frames(count, gap) {
			for (let i = 0; i < count; i++) {
				now += gap;
				const due = frames.splice(0);
				due.forEach((cb) => cb(now));
				await settle(3);
			}
		},
		async release() { while (held.length) { held.shift()(null); await settle(); } },
		pendingFrames: () => frames.length,
		held: () => held.length,
	};
}

// Lets promise callbacks and pending storage answers run.
async function settle(rounds = 20) {
	for (let i = 0; i < rounds; i++) await new Promise((resolve) => setImmediate(resolve));
}

// Waits, in real time, for retries that are timed with setTimeout.
async function until(done, msec = 5000) {
	const end = Date.now() + msec;
	while (!done() && Date.now() < end) await new Promise((resolve) => setTimeout(resolve, 5));
	await settle();
}

async function claimed() {
	const w = world();
	w.remote[SAVE] = 'stored';
	w.local[SAVE] = 'stored';
	w.s.claim();
	await settle();
	if (w.s.lock !== 'held') throw new Error('claim did not hold the lock: ' + w.s.lock);
	w.log.copies = 0;
	w.log.remoteHistory = [];
	return w;
}

function state(w, extra = {}) {
	return Object.assign({
		error: w.s.error, requested: w.s.requested, committed: w.s.committed, lock: w.s.lock,
		save: w.remote[SAVE], settings: w.remote[SETTINGS], copies: w.log.copies, overlap: w.log.overlap,
		history: w.log.remoteHistory, warnings: w.log.warnings, held: w.held(), frames: w.pendingFrames(),
		played: w.s.played, lockReleased: w.log.lockReleased,
	}, extra);
}

const scenarios = {
	// A copy that takes far longer than one second of slow frames, then answers.
	async slow_copy() {
		const w = await claimed();
		w.plan.push('hold');
		w.local[SAVE] = 'one';
		w.s.sync();
		await settle();
		// Five minutes of half-second frames, and writes queued behind the copy.
		await w.frames(300, 500);
		w.local[SAVE] = 'two';
		w.local[SETTINGS] = 'volume';
		const ticket = w.s.request();
		w.s.sync();
		await w.frames(300, 500);
		const waiting = state(w, { ticket });
		await w.release();
		await w.frames(5, 16);
		return { waiting, done: state(w, { ticket }) };
	},
	// One copy fails, and its retry succeeds.
	async error_once() {
		const w = await claimed();
		w.plan.push('error');
		w.local[SAVE] = 'one';
		const ticket = w.s.request();
		await until(() => w.s.error || w.s.committed >= ticket);
		return state(w, { ticket });
	},
	// Every try fails.
	async error_always() {
		const w = await claimed();
		w.plan.push('error', 'error', 'error', 'error', 'error', 'error');
		w.local[SAVE] = 'one';
		const ticket = w.s.request();
		await until(() => w.s.error || w.s.committed >= ticket);
		const failed = state(w, { ticket });
		w.local[SAVE] = 'two';
		const later = await w.s.sync();
		return Object.assign(failed, { later, copiesAfter: w.log.copies });
	},
	// Storage never answers while the page keeps drawing at full speed.
	async never_answers() {
		const w = await claimed();
		w.plan.push('hold');
		w.local[SAVE] = 'one';
		w.s.sync();
		await settle();
		w.local[SAVE] = 'two';
		const ticket = w.s.request();
		await w.frames(4000, 16);
		const stalled = state(w, { ticket });
		// The unanswered copy lands late; the write queued behind it must not.
		await w.release();
		await settle();
		const late = state(w, { ticket });
		w.local[SAVE] = 'three';
		const later = await w.s.sync();
		await settle();
		return { stalled, late, after: state(w, { later }) };
	},
	// A settings copy that never answers blocks the save reload under the lock.
	async stalled_claim() {
		const w = world();
		w.remote[SAVE] = 'stored';
		w.plan.push('hold');
		w.local[SETTINGS] = 'volume';
		w.s.sync();
		await settle();
		w.s.claim();
		await settle();
		const loading = state(w);
		await w.frames(4000, 16);
		return { loading, after: state(w, { detail: w.s.detail, local: w.local[SAVE] }) };
	},
	// One write of a copy fails while its transaction stores another later.
	async partial_once() {
		const w = await claimed();
		w.plan.push('partial');
		w.local[SAVE] = 'one';
		w.local[SETTINGS] = 'volume';
		const ticket = w.s.request();
		await until(() => w.held() > 0);
		await settle(50);
		const reported = state(w, { ticket });
		await w.release();
		await until(() => w.s.error || w.s.committed >= ticket);
		return { reported, after: state(w, { ticket }) };
	},
	// A retry copies writes queued behind it; their own task has nothing left to copy.
	async retry_covers_queue() {
		const w = await claimed();
		w.plan.push('error');
		w.local[SAVE] = 'one';
		w.s.sync();
		for (let i = 0; i < 5; i++) await Promise.resolve();
		w.local[SAVE] = 'two';
		const ticket = w.s.request();
		await until(() => w.s.error || w.s.committed >= ticket);
		await settle(50);
		return state(w, { ticket });
	},
	// A tab in the background draws no frames: waiting there is not a failure.
	async background() {
		const w = await claimed();
		w.plan.push('hold');
		w.local[SAVE] = 'one';
		w.s.sync();
		await settle(50);
		const hidden = state(w);
		// Frames resume after twenty minutes away.
		await w.frames(1, 1200000);
		await w.frames(10, 16);
		const shown = state(w);
		await w.release();
		await settle();
		return { hidden, shown, after: state(w) };
	},
	// The save reload under the lock retries a failure too.
	async claim_retry() {
		const w = world();
		w.remote[SAVE] = 'stored';
		w.plan.push('error');
		w.s.claim();
		await until(() => w.s.lock !== 'loading');
		return state(w, { local: w.local[SAVE] });
	},
};

scenarios[config.scenario]().then((result) => {
	process.stdout.write(JSON.stringify(result));
}, (err) => {
	console.error(err.stack || err.message);
	process.exitCode = 1;
});
"""


class WebStorageTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.node = shutil.which("node")
        if cls.node is None:
            raise AssertionError("Node.js is required to check the browser storage bridge")
        cls.script = bridge_script(retry_msec=1)
        cls.stall_msec = int(constant("STALL_MSEC"))
        cls.attempts = int(constant("ATTEMPTS"))

    def run_scenario(self, name: str):
        result = subprocess.run([self.node, "-e", HARNESS], input=json.dumps({"script": self.script, "scenario": name}),
                                capture_output=True, text=True, encoding="utf-8", timeout=120)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_slow_copy_keeps_the_session_and_its_writes(self):
        result = self.run_scenario("slow_copy")
        waiting, done = result["waiting"], result["done"]
        # Five minutes of slow frames passed the old ten-second limit many times over.
        self.assertEqual(waiting["error"], "")
        self.assertLess(waiting["committed"], waiting["ticket"])
        self.assertEqual(waiting["copies"], 1, "a later write must wait for the unanswered copy")
        self.assertGreaterEqual(len(waiting["warnings"]), 1, "a slow copy should be logged")
        self.assertEqual(done["error"], "")
        self.assertEqual(done["overlap"], 0)
        self.assertGreaterEqual(done["committed"], done["ticket"])
        self.assertEqual(done["save"], "two")
        self.assertEqual(done["settings"], "volume")
        self.assertEqual(done["history"], ["one", "two"], "copies must land in order")
        self.assertEqual(done["frames"], 0, "frames are no longer watched once storage answered")

    def test_one_failure_is_retried(self):
        result = self.run_scenario("error_once")
        self.assertEqual(result["error"], "")
        self.assertEqual(result["copies"], 2)
        self.assertGreaterEqual(result["committed"], result["ticket"])
        self.assertEqual(result["save"], "one")
        self.assertTrue(any("trying again" in warning for warning in result["warnings"]))

    def test_repeated_failure_fails_closed(self):
        result = self.run_scenario("error_always")
        self.assertIn("QuotaExceededError", result["error"])
        self.assertIn("tried %d times" % self.attempts, result["error"])
        self.assertEqual(result["copies"], self.attempts)
        self.assertEqual(result["later"], result["error"], "nothing is copied after a final failure")
        self.assertEqual(result["copiesAfter"], self.attempts)
        self.assertLess(result["committed"], result["ticket"])
        self.assertEqual(result["save"], "stored", "a failed copy must not count as stored")

    def test_unanswered_copy_fails_closed_and_stops_copying(self):
        result = self.run_scenario("never_answers")
        stalled, late, after = result["stalled"], result["late"], result["after"]
        stall = "browser storage did not answer for %d s" % (self.stall_msec // 1000)
        self.assertEqual(stalled["error"], stall)
        self.assertGreaterEqual(stalled["played"], self.stall_msec)
        self.assertEqual(stalled["frames"], 0, "the stall ends frame watching")
        self.assertEqual(stalled["copies"], 1)
        self.assertLess(stalled["committed"], stalled["ticket"])
        # The unanswered copy may still land, but nothing queued or later follows it.
        self.assertEqual(late["history"], ["one"])
        self.assertEqual(late["copies"], 1)
        self.assertLess(late["committed"], late["ticket"])
        self.assertEqual(after["later"], stall)
        self.assertEqual(after["copies"], 1)
        self.assertEqual(after["overlap"], 0)
        self.assertEqual(after["save"], "one")

    def test_stalled_copy_fails_the_save_reload_queued_behind_it(self):
        result = self.run_scenario("stalled_claim")
        self.assertEqual(result["loading"]["lock"], "loading")
        after = result["after"]
        self.assertEqual(after["lock"], "failed", "the tab must fall back to playing without saving")
        self.assertIn("did not answer", after["detail"])
        self.assertTrue(after["lockReleased"], "another tab must be able to take the save")
        self.assertEqual(after["copies"], 1, "the reload never copied behind the unanswered copy")
        self.assertIsNone(after.get("local"), "nothing was reloaded")

    def test_partly_failed_copy_settles_when_its_transaction_ends(self):
        result = self.run_scenario("partial_once")
        reported = result["reported"]
        self.assertEqual(reported["copies"], 1, "no retry while the failed copy's transaction is open")
        self.assertEqual(reported["error"], "")
        after = result["after"]
        self.assertEqual(after["error"], "")
        self.assertEqual(after["copies"], 2)
        self.assertEqual(after["overlap"], 0)
        self.assertGreaterEqual(after["committed"], after["ticket"])
        self.assertEqual(after["history"], ["one", "one"])
        self.assertEqual(after["settings"], "volume")

    def test_retry_makes_a_queued_copy_unnecessary(self):
        result = self.run_scenario("retry_covers_queue")
        self.assertEqual(result["error"], "")
        self.assertGreaterEqual(result["committed"], result["ticket"])
        self.assertEqual(result["copies"], 2, "one failed try and one retry, without a repeat copy")
        self.assertEqual(result["history"], ["two"])

    def test_background_tab_waits_without_failing(self):
        result = self.run_scenario("background")
        self.assertEqual(result["hidden"]["error"], "")
        self.assertEqual(result["shown"]["error"], "")
        self.assertLess(result["shown"]["played"], 1000, "one long gap between frames adds one frame's time")
        self.assertEqual(result["after"]["error"], "")
        self.assertEqual(result["after"]["save"], "one")

    def test_save_reload_under_the_lock_retries(self):
        result = self.run_scenario("claim_retry")
        self.assertEqual(result["lock"], "held")
        self.assertEqual(result["local"], "stored")


if __name__ == "__main__":
    unittest.main()
