#!/usr/bin/env node
// Records the shader programs the browser build links before its first flight
// into <dir>/index.shaders.bin, which web/shell.html compiles in the background
// on a visitor's first load (see its shader-prelink script).
//
//   node tools/web_shaders.mjs build/web [--chrome PATH] [--loads N]
//
// Serves the exported build locally, opens it in a headless Chrome with a fresh
// profile and software rendering (SwiftShader, as on CI runners: the engine
// generates the same sources on any WebGL 2 device), waits until the game says
// its warm-up is done, presses Play and START, and records every program the
// engine linked. Which lights reach a ship varies from load to load, and with
// it the variants drawn, so it records several loads (3 by default) and keeps
// every program any of them linked. It also checks that the page enables the
// same WebGL extensions as the engine, because the browser's program cache
// keys on them.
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
	const record = window.__dorbitRecord = { programs: [], extensions: [] };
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
	const candidates = [explicit, process.env.DORBIT_CHROME,
		'C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Google/Chrome/Application/chrome.exe',
		'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', '/usr/bin/google-chrome', '/usr/bin/google-chrome-stable',
		'/usr/bin/chromium', '/usr/bin/chromium-browser', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'];
	const found = candidates.find((candidate) => candidate && fs.existsSync(candidate));
	if (!found) {
		throw new Error('No Chrome or Chromium found; pass --chrome PATH or set DORBIT_CHROME.');
	}
	return found;
}

/** A DevTools protocol session over --remote-debugging-pipe (file descriptors 3 and 4). */
function devtools(child) {
	const writer = child.stdio[3], reader = child.stdio[4];
	let id = 0, buffer = '';
	const pending = new Map();
	reader.on('data', (chunk) => {
		buffer += chunk.toString('utf8');
		let end;
		while ((end = buffer.indexOf('\0')) !== -1) {
			const message = JSON.parse(buffer.slice(0, end));
			buffer = buffer.slice(end + 1);
			const waiter = pending.get(message.id);
			if (waiter) {
				pending.delete(message.id);
				message.error ? waiter.reject(new Error(`${waiter.method}: ${message.error.message}`)) : waiter.resolve(message.result);
			}
		}
	});
	return (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
		const message = { id: ++id, method, params };
		if (sessionId) message.sessionId = sessionId;
		pending.set(message.id, { resolve, reject, method });
		writer.write(JSON.stringify(message) + '\0');
	});
}

const sleep = (msec) => new Promise((resolve) => setTimeout(resolve, msec));

export async function capture(directory, chromePath, loads = 3, timeoutMsec = 600000) {
	const root = path.resolve(directory);
	if (!fs.existsSync(path.join(root, 'index.html'))) {
		throw new Error(`${root} holds no exported index.html`);
	}
	const server = await serve(root);
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'dorbit-shaders-'));
	const args = ['--headless=new', '--remote-debugging-pipe', `--user-data-dir=${profile}`, '--no-first-run',
		// Sources do not depend on the window size, and software rendering a
		// small window is several times faster.
		'--no-default-browser-check', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--window-size=640,360',
		'--mute-audio', 'about:blank'];
	// Ubuntu runners restrict the user namespaces Chrome's sandbox needs; the page is our own build.
	if (process.platform === 'linux') args.unshift('--no-sandbox');
	const child = spawn(chromePath, args, { stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'] });
	let errors = '';
	child.stderr.on('data', (chunk) => { errors = (errors + chunk).slice(-4000); });
	const send = devtools(child);
	try {
		const { targetInfos } = await send('Target.getTargets');
		const page = targetInfos.find((target) => target.type === 'page');
		const { sessionId } = await send('Target.attachToTarget', { targetId: page.targetId, flatten: true });
		const run = (method, params) => send(method, params, sessionId);
		const evaluate = async (expression) => (await run('Runtime.evaluate', { expression, returnByValue: true })).result.value;
		await run('Page.enable');
		await run('Page.addScriptToEvaluateOnNewDocument', { source: INSTRUMENT });
		const visible = (id) => `(() => { const e = document.getElementById('${id}'); return Boolean(e && !e.hidden); })()`;
		const programs = [];
		const known = new Set();
		let warmed = 0;
		let engine_extensions = [];
		for (let load = 0; load < loads; load++) {
			// Each play gets the whole timeout.
			const deadline = Date.now() + timeoutMsec;
			await run('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/index.html` });
			await sleep(1000);
			while (!(await evaluate(visible('ready')))) {
				if (await evaluate(visible('error-notice'))) {
					throw new Error('The page reported: ' + await evaluate("document.getElementById('error-notice').textContent"));
				}
				if (Date.now() > deadline) throw new Error('The game never reported its warm-up done');
				await sleep(500);
			}
			const before_play = await evaluate('window.__dorbitRecord.programs.length');
			// START draws the same view, so it should link almost nothing new.
			await evaluate("document.getElementById('play-window').click()");
			await sleep(1000);
			for (const type of ['keyDown', 'keyUp']) {
				await run('Input.dispatchKeyEvent', { type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined });
			}
			await sleep(8000);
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
		return { programs, warmed, loads, extensions: engine_extensions };
	} catch (err) {
		if (errors) err.message += `\nChrome said:\n${errors}`;
		throw err;
	} finally {
		send('Browser.close').catch(() => {});
		await Promise.race([new Promise((resolve) => child.once('exit', resolve)), sleep(5000)]);
		if (child.exitCode === null) child.kill('SIGKILL');
		server.close();
		await sleep(500);
		fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 500 });
	}
}

async function main() {
	const args = process.argv.slice(2);
	const option = (name) => (args.indexOf(name) === -1 ? null : args[args.indexOf(name) + 1]);
	const chrome = findChrome(option('--chrome'));
	const loads = Number(option('--loads') || 3);
	const directory = args.find((arg, i) => !arg.startsWith('--') && !['--chrome', '--loads'].includes(args[i - 1]));
	if (!directory || !(loads >= 1)) {
		throw new Error('usage: node tools/web_shaders.mjs <exported web directory> [--chrome PATH] [--loads N]');
	}
	const started = Date.now();
	const result = await capture(directory, chrome, loads);
	const data = zlib.gzipSync(JSON.stringify(encode(result.programs)), { level: 9 });
	const out = path.join(path.resolve(directory), RECORD_FILE);
	fs.writeFileSync(out, data);
	const bytes = result.programs.reduce((sum, program) => sum + program.vs.length + program.fs.length, 0);
	console.log(`Recorded ${result.programs.length} shader programs from ${result.loads} loads (${result.warmed} before the first Play, ${(bytes / 1e6).toFixed(1)} MB of source) `
		+ `into ${out}: ${data.length} bytes, in ${((Date.now() - started) / 1000).toFixed(0)} s.`);
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
	main().catch((err) => {
		console.error(`ERROR: ${err.message}`);
		process.exit(1);
	});
}
