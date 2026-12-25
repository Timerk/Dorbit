#!/usr/bin/env node
// Records the shader programs the browser build links before its first flight
// into <dir>/index.shaders.bin, which web/shell.html compiles in the background
// on a visitor's first load (see its shader-prelink script).
//
//   node tools/web_shaders.mjs build/web [--chrome PATH] [--loads N] [--optional]
//
// Serves the exported build locally, opens it in a headless Chrome with a fresh
// profile and software rendering (SwiftShader, as on CI runners: the engine
// generates the same sources on any WebGL 2 device), waits until the game says
// its warm-up is done, presses Play and START, waits until the game is in
// flight, and records every program the engine linked. Which lights reach a
// ship varies from load to load, and with it the variants drawn, so it records
// several loads (3 by default) and keeps every program any of them linked. It
// also checks that the page enables the same WebGL extensions as the engine,
// because the browser's program cache keys on them.
//
// Every wait is bounded. On any failure it removes the record, because the page
// works without one and only skips its background compile. --optional then
// warns and exits successfully, so a deployment never depends on recording.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import zlib from 'node:zlib';

export const RECORD_VERSION = 1;

/** Encodes program sources as a shared line table and per-stage line runs. */
export function encode(programs) {
	const index = new Map();
	const lines = [];
	function runs(source) {
		const out = [];
		for (const line of source.split('\n')) {
			let id = index.get(line);
			if (id === undefined) {
				id = lines.length;
				index.set(line, id);
				lines.push(line);
			}
			const last = out.length - 2;
			if (last >= 0 && out[last] + out[last + 1] === id) {
				out[last + 1]++;
			} else {
				out.push(id, 1);
			}
		}
		return out;
	}
	const encoded = programs.map((program) => {
		const entry = [runs(program.vs), runs(program.fs)];
		if (program.tf) {
			entry.push(program.tf);
		}
		return entry;
	});
	return { version: RECORD_VERSION, lines, programs: encoded };
}

// Runs in the page before any of its scripts.
const INSTRUMENT = `(() => {
	const P = WebGL2RenderingContext.prototype;
	const record = window.__dorbitRecord = { programs: [], extensions: [], console: [] };
	// The page's last console lines, for the error when a play goes wrong.
	for (const level of ['log', 'warn', 'error']) {
		const original = console[level];
		console[level] = function () {
			record.console.push(level + ': ' + Array.from(arguments).join(' ').slice(0, 300));
			if (record.console.length > 40) record.console.shift();
			return original.apply(console, arguments);
		};
	}
	const sources = new WeakMap(), feedback = new WeakMap();
	const shaderSource = P.shaderSource, varyings = P.transformFeedbackVaryings, link = P.linkProgram;
	const attached = P.getAttachedShaders, parameter = P.getShaderParameter, extension = P.getExtension;
	const godot = (gl) => gl.canvas && gl.canvas.id === 'canvas';
	P.shaderSource = function (shader, source) { sources.set(shader, source); return shaderSource.call(this, shader, source); };
	P.transformFeedbackVaryings = function (program, names, mode) { feedback.set(program, Array.from(names)); return varyings.call(this, program, names, mode); };
	P.getExtension = function (name) {
		const result = extension.call(this, name);
		if (result && godot(this) && record.extensions.indexOf(name) === -1) record.extensions.push(name);
		return result;
	};
	P.linkProgram = function (program) {
		if (godot(this)) {
			const entry = { vs: null, fs: null, tf: feedback.get(program) || null };
			for (const shader of attached.call(this, program)) {
				entry[parameter.call(this, shader, this.SHADER_TYPE) === this.VERTEX_SHADER ? 'vs' : 'fs'] = sources.get(shader);
			}
			record.programs.push(entry);
		}
		return link.call(this, program);
	};
})();`;

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.png': 'image/png', '.txt': 'text/plain' };

export const RECORD_FILE = 'index.shaders.bin';

function serve(root) {
	const server = http.createServer((request, response) => {
		const name = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
		const file = path.join(root, name === '/' ? 'index.html' : name);
		// Without a record the page skips its background compile, which would
		// only slow the software renderer down, and the engine starts at once.
		if (path.basename(file) === RECORD_FILE || !file.startsWith(root) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404).end();
			return;
		}
		response.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream' });
		fs.createReadStream(file).pipe(response);
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

function findChrome(explicit) {
	// A browser named on purpose must exist; never fall back to another one.
	const named = explicit || process.env.DORBIT_CHROME;
	if (named) {
		if (!fs.existsSync(named)) throw new Error(`No browser at ${named}.`);
		return named;
	}
	const candidates = ['C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
		'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable',
		'/usr/bin/chromium', '/usr/bin/chromium-browser', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'];
	const found = candidates.find((candidate) => candidate && fs.existsSync(candidate));
	if (!found) {
		throw new Error('No Chrome or Chromium found; pass --chrome PATH or set DORBIT_CHROME.');
	}
	return found;
}

/**
 * A DevTools protocol session over --remote-debugging-pipe (file descriptors 3
 * and 4). Requests fail when Chrome does not answer in time, exits, or closes
 * the pipe, so no wait outlives the browser.
 */
export function devtools(child, requestTimeoutMsec = 60000) {
	const writer = child.stdio && child.stdio[3], reader = child.stdio && child.stdio[4];
	let id = 0, buffer = '', closed = null;
	const pending = new Map();
	function close(reason) {
		if (closed) return;
		closed = reason;
		for (const waiter of pending.values()) {
			clearTimeout(waiter.timer);
			waiter.reject(new Error(`${waiter.method}: ${reason}`));
		}
		pending.clear();
	}
	child.once('error', (err) => close(`Chrome did not start (${err.message})`));
	child.once('exit', (code, signal) => close(`Chrome exited (${signal || `code ${code}`})`));
	if (!writer || !reader) {
		close('Chrome has no DevTools pipe');
	} else {
		writer.on('error', (err) => close(`Chrome closed the DevTools pipe (${err.message})`));
		reader.on('error', (err) => close(`Chrome closed the DevTools pipe (${err.message})`));
		reader.on('close', () => close('Chrome closed the DevTools pipe'));
		reader.on('data', (chunk) => {
			buffer += chunk.toString('utf8');
			let end;
			while ((end = buffer.indexOf('\0')) !== -1) {
				let message;
				try {
					message = JSON.parse(buffer.slice(0, end));
				} catch (err) {
					close(`Chrome sent an unreadable message (${err.message})`);
					return;
				}
				buffer = buffer.slice(end + 1);
				const waiter = pending.get(message.id);
				if (waiter) {
					pending.delete(message.id);
					clearTimeout(waiter.timer);
					message.error ? waiter.reject(new Error(`${waiter.method}: ${message.error.message}`)) : waiter.resolve(message.result);
				}
			}
		});
	}
	const send = (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
		if (closed) {
			reject(new Error(`${method}: ${closed}`));
			return;
		}
		const message = { id: ++id, method, params };
		if (sessionId) message.sessionId = sessionId;
		const timer = setTimeout(() => {
			pending.delete(message.id);
			reject(new Error(`${method}: Chrome did not answer within ${requestTimeoutMsec / 1000} s`));
		}, requestTimeoutMsec);
		pending.set(message.id, { resolve, reject, method, timer });
		writer.write(JSON.stringify(message) + '\0');
	});
	send.close = close;
	return send;
}

const sleep = (msec) => new Promise((resolve) => setTimeout(resolve, msec));

/** Waits for a promise for at most `msec`, without keeping the process alive after it settles. */
function within(promise, msec) {
	let timer;
	return Promise.race([promise, new Promise((resolve) => { timer = setTimeout(resolve, msec); })]).finally(() => clearTimeout(timer));
}

export const DEFAULTS = {
	loads: 3,
	// One play takes under a minute locally and a few on a CI runner.
	loadTimeoutMsec: 300000,
	totalTimeoutMsec: 900000,
	requestTimeoutMsec: 60000,
	// From Play to flight; normally a few seconds.
	flightTimeoutMsec: 90000,
	// Loads per play that may fail to reach flight before recording fails.
	attempts: 3,
};

/**
 * Plays the build and returns the programs it linked. `command` replaces the
 * browser executable (tests pass a stand-in): [executable, ...leading args].
 */
export async function capture(directory, options = {}) {
	const settings = Object.assign({}, DEFAULTS, options);
	const root = path.resolve(directory);
	if (!fs.existsSync(path.join(root, 'index.html'))) {
		throw new Error(`${root} holds no exported index.html`);
	}
	const command = settings.command || [settings.chrome];
	const server = await serve(root);
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'dorbit-shaders-'));
	// Chromium's recipe for SwiftShader WebGL in headless mode.
	const args = ['--headless=new', '--remote-debugging-pipe', `--user-data-dir=${profile}`, '--no-first-run',
		'--no-default-browser-check', '--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader',
		// Sources do not depend on the window size, and software rendering a
		// small window is much faster: at 640 x 360 its frames took about 0.5 s.
		'--window-size=320,180', '--mute-audio',
		// A headless page counts as hidden to some of Chrome's power savings.
		// Keep its timers and frames at full rate, so browser storage answers
		// and the offline save's frame-timed limits advance as for a visitor.
		'--disable-renderer-backgrounding', '--disable-background-timer-throttling',
		'--disable-backgrounding-occluded-windows', 'about:blank'];
	// Ubuntu runners restrict the user namespaces Chrome's sandbox needs; the page is our own build.
	if (process.platform === 'linux') args.unshift('--no-sandbox');
	const child = spawn(command[0], command.slice(1).concat(args), { stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'] });
	let errors = '';
	if (child.stderr) child.stderr.on('data', (chunk) => { errors = (errors + chunk).slice(-4000); });
	const exited = new Promise((resolve) => { child.once('exit', resolve); child.once('error', resolve); });
	const send = devtools(child, settings.requestTimeoutMsec);
	let timedOut = false, failed = false;
	// Ends every wait at once: killing Chrome fails all pending requests.
	const overall = setTimeout(() => {
		timedOut = true;
		send.close(`gave up after ${settings.totalTimeoutMsec / 1000} s`);
		child.kill('SIGKILL');
	}, settings.totalTimeoutMsec);
	try {
		const { targetInfos } = await send('Target.getTargets');
		const page = targetInfos.find((target) => target.type === 'page');
		if (!page) throw new Error('Chrome opened no page');
		const { sessionId } = await send('Target.attachToTarget', { targetId: page.targetId, flatten: true });
		const run = (method, params) => send(method, params, sessionId);
		const evaluate = async (expression) => {
			const answer = await run('Runtime.evaluate', { expression, returnByValue: true });
			if (answer.exceptionDetails) throw new Error(`The page failed to evaluate ${expression}: ${answer.exceptionDetails.text}`);
			return answer.result.value;
		};
		await run('Page.enable');
		await run('Page.addScriptToEvaluateOnNewDocument', { source: INSTRUMENT });
		const visible = (id) => `(() => { const e = document.getElementById('${id}'); return Boolean(e && !e.hidden); })()`;
		const gameState = "(window.dorbitGraphics && window.dorbitGraphics.game) || ''";
		const programs = [];
		const known = new Set();
		let warmed = 0;
		let engine_extensions = [];
		// One page load up to the first seconds of flight. Throws an error marked
		// `retry` when the game never reached flight.
		async function play(label) {
			const deadline = Date.now() + settings.loadTimeoutMsec;
			const check = (what) => {
				if (Date.now() > deadline) throw new Error(`${label}: ${what} within ${settings.loadTimeoutMsec / 1000} s`);
			};
			// Each play is a first visit, as most of the record's users are, and
			// does not wait for a stored save to reload from IndexedDB under the
			// save lock. Leaving the page first releases that lock and the database.
			const origin = `http://127.0.0.1:${server.address().port}`;
			await run('Page.navigate', { url: 'about:blank' });
			await sleep(500);
			await run('Storage.clearDataForOrigin', { origin, storageTypes: 'indexeddb,local_storage,cache_storage,service_workers' });
			await run('Page.navigate', { url: `${origin}/index.html` });
			await sleep(1000);
			while (!(await evaluate(visible('ready')))) {
				if (await evaluate(visible('error-notice'))) {
					throw new Error('The page reported: ' + await evaluate("document.getElementById('error-notice').textContent"));
				}
				check('the game did not report its warm-up done');
				await sleep(500);
			}
			const before_play = await evaluate('window.__dorbitRecord.programs.length');
			await evaluate("document.getElementById('play-window').click()");
			// START stays disabled until the offline session is up, so press it
			// only once the game says it can launch, and until it is in flight.
			const flight = Math.min(deadline, Date.now() + settings.flightTimeoutMsec);
			let state = '';
			while ((state = await evaluate(gameState)) !== 'flying') {
				if (Date.now() > flight) {
					const lines = await evaluate("window.__dorbitRecord.console.join('\\n')");
					const err = new Error(`${label}: the game did not reach flight (last state "${state || 'unknown'}"). The page's last console lines:\n${lines}`);
					err.retry = true;
					throw err;
				}
				if (state === 'start') {
					for (const type of ['keyDown', 'keyUp']) {
						await run('Input.dispatchKeyEvent', { type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined });
					}
					await sleep(2000);
				} else {
					await sleep(500);
				}
			}
			// Let the first seconds of flight draw everything in view.
			await sleep(8000);
			if ((state = await evaluate(gameState)) !== 'flying') {
				const err = new Error(`${label}: the game left flight (state "${state}")`);
				err.retry = true;
				throw err;
			}
			return before_play;
		}
		for (let load = 0; load < settings.loads; load++) {
			let before_play = 0;
			for (let attempt = 1; ; attempt++) {
				const started = Date.now();
				try {
					before_play = await play(`Play ${load + 1}`);
					break;
				} catch (err) {
					// Offline play can stall on a slow software renderer, for example
					// if browser storage stops answering and the offline server stops.
					// A fresh load usually flies.
					if (!err.retry || attempt >= settings.attempts) throw err;
					console.error(`${err.message}\nReloading (attempt ${attempt + 1} of ${settings.attempts}).`);
				} finally {
					console.error(`TIMING: shader load ${load + 1}, attempt ${attempt}: ${((Date.now() - started) / 1000).toFixed(2)}s`);
				}
			}
			const record = JSON.parse(await evaluate('JSON.stringify(window.__dorbitRecord)'));
			const page_extensions = await evaluate("window.dorbitShaders.extensionsFor(document.createElement('canvas').getContext('webgl2'))");
			engine_extensions = record.extensions.slice().sort();
			if (JSON.stringify(page_extensions) !== JSON.stringify(engine_extensions)) {
				throw new Error(`web/shell.html enables WebGL extensions ${page_extensions.join(', ')} but the engine enabled ${engine_extensions.join(', ')}; update its extension lists`);
			}
			if (load === 0) warmed = before_play;
			for (const program of record.programs) {
				const key = JSON.stringify([program.vs, program.fs, program.tf]);
				if (typeof program.vs === 'string' && typeof program.fs === 'string' && !known.has(key)) {
					known.add(key);
					programs.push(program);
				}
			}
		}
		if (programs.length === 0) throw new Error('The engine linked no programs');
		return { programs, warmed, loads: settings.loads, extensions: engine_extensions };
	} catch (err) {
		failed = true;
		if (timedOut) err.message = `Recording gave up after ${settings.totalTimeoutMsec / 1000} s (${err.message})`;
		if (errors) err.message += `\nChrome said:\n${errors}`;
		throw err;
	} finally {
		clearTimeout(overall);
		// A browser that failed may not answer; close a working one politely.
		if (failed) child.kill('SIGKILL');
		else send('Browser.close').catch(() => {});
		await within(exited, 5000);
		if (child.exitCode === null && child.signalCode === null) child.kill('SIGKILL');
		server.close();
		await sleep(500);
		fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 500 });
	}
}

/**
 * Records into <directory>/index.shaders.bin. The file appears only complete,
 * and any earlier record is removed when recording fails.
 */
export async function record(directory, options = {}) {
	const out = path.join(path.resolve(directory), RECORD_FILE);
	try {
		const result = await capture(directory, options);
		const data = zlib.gzipSync(JSON.stringify(encode(result.programs)), { level: 9 });
		fs.writeFileSync(out + '.tmp', data);
		fs.renameSync(out + '.tmp', out);
		return Object.assign(result, { out, bytes: data.length });
	} catch (err) {
		fs.rmSync(out, { force: true });
		fs.rmSync(out + '.tmp', { force: true });
		throw err;
	}
}

async function main() {
	const args = process.argv.slice(2);
	const valued = ['--chrome', '--loads'];
	const option = (name) => (args.indexOf(name) === -1 ? null : args[args.indexOf(name) + 1]);
	const optional = args.includes('--optional');
	const loads = Number(option('--loads') || DEFAULTS.loads);
	const directory = args.find((arg, i) => !arg.startsWith('--') && !valued.includes(args[i - 1]));
	if (!directory || !(loads >= 1)) {
		console.error('usage: node tools/web_shaders.mjs <exported web directory> [--chrome PATH] [--loads N] [--optional]');
		return 2;
	}
	const started = Date.now();
	try {
		const result = await record(directory, { chrome: findChrome(option('--chrome')), loads });
		const bytes = result.programs.reduce((sum, program) => sum + program.vs.length + program.fs.length, 0);
		console.log(`Recorded ${result.programs.length} shader programs from ${result.loads} loads (${result.warmed} before the first Play, ${(bytes / 1e6).toFixed(1)} MB of source) `
			+ `into ${result.out}: ${result.bytes} bytes, in ${((Date.now() - started) / 1000).toFixed(0)} s.`);
		return 0;
	} catch (err) {
		fs.rmSync(path.join(path.resolve(directory), RECORD_FILE), { force: true });
		const message = `Recording the browser build's shader programs failed; the page will compile them on first use. ${err.message}`;
		if (!optional) {
			console.error(`ERROR: ${message}`);
			return 1;
		}
		// A GitHub Actions annotation, and readable anywhere else.
		console.log(`::warning title=No shader record::${message.split('\n')[0]}`);
		console.error(message);
		return 0;
	}
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
	main().then((code) => { process.exitCode = code; }, (err) => {
		console.error(`ERROR: ${err.stack || err.message}`);
		process.exitCode = 1;
	});
}
