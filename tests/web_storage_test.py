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
	const plan = [];        // behaviours for the next copies: 'ok', 'error' or 'hold'
	const held = [];        // copies waiting for release()
	const log = { copies: 0, overlap: 0, running: 0, warnings: [], remoteHistory: [] };
	const frames = [];
	const mount = { type: null };
	const IDBFS = {
		getRemoteSet(m, cb) { Promise.resolve().then(() => cb(null, { type: 'remote', entries: entries(remote) })); },
		getLocalSet(m, cb) { Promise.resolve().then(() => cb(null, { type: 'local', entries: entries(local) })); },
		reconcile(src, dst, cb) {
			log.copies += 1;
			log.running += 1;
			if (log.running > 1) log.overlap += 1;
			const from = src.type === 'local' ? local : remote, to = src.type === 'local' ? remote : local;
			// Emscripten reads every file when the copy starts and stores them at the end.
			const contents = {};
			Object.keys(src.entries).forEach((path) => { contents[path] = from[path]; });
			const behaviour = plan.length ? plan.shift() : 'ok';
			const finish = (error) => {
				log.running -= 1;
				if (!error) {
					Object.assign(to, contents);
					if (to === remote) log.remoteHistory.push(remote[SAVE]);
				}
				cb(error ? new Error(error) : null);
			};
			if (behaviour === 'hold') held.push(finish);
			else setImmediate(() => finish(behaviour === 'error' ? 'QuotaExceededError' : null));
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
		navigator: { locks: { request(name, options, cb) { return Promise.resolve(cb({ name })); } } },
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
		played: w.s.played,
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
		return state(w, { ticket });
	},
	// Storage never answers while the page keeps drawing at full speed.
	async never_answers() {
		const w = await claimed();
		w.plan.push('hold');
		w.local[SAVE] = 'one';
		w.s.sync();
		await settle();
		await w.frames(4000, 16);
		const stalled = state(w);
		// A later write must still wait for the unanswered copy.
		w.local[SAVE] = 'two';
		w.s.sync();
		await settle();
		const queued = state(w);
		await w.release();
		await settle();
		return { stalled, queued, after: state(w) };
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
        self.assertLess(result["committed"], result["ticket"])
        self.assertEqual(result["save"], "stored", "a failed copy must not count as stored")

    def test_unanswered_copy_fails_closed_without_overlapping(self):
        result = self.run_scenario("never_answers")
        stalled, queued, after = result["stalled"], result["queued"], result["after"]
        self.assertEqual(stalled["error"], "browser storage did not answer for %d s" % (self.stall_msec // 1000))
        self.assertGreaterEqual(stalled["played"], self.stall_msec)
        self.assertEqual(stalled["frames"], 0, "the stall ends frame watching")
        self.assertEqual(queued["copies"], 1, "no copy may start while one is unanswered")
        self.assertEqual(after["overlap"], 0)
        self.assertEqual(after["history"], ["one", "two"])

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
