// Optional full-draw regression against an exported Web build. Node 22, Chrome
// with silent Web Audio sinks and hardware WebGL. See --software for a diagnostic.
// node tests/web_audio.mjs build/web <fresh-output-directory> --stress
// Repeat with --keyboard, --fullscreen, --mute, --half and/or --autoplay.
// --pressure adds one 45 ms launch stall. --recovery tests denied Play and
// a subsequent suspension. --missing-ready waits for the real 120 s fallback.
// --late-ready delays the normal ready notification by 1.2 s.
// --baseline records a comparison even when continuity and onset checks fail.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { devtools } from '../tools/web_shaders.mjs';
import { measureOutput } from './web_audio_metrics.mjs';

const [root, output, ...options] = process.argv.slice(2);
const has = flag => options.includes('--' + flag);
const chrome = process.env.DORBIT_CHROME || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
assert(fs.existsSync(chrome) && fs.existsSync(path.join(root, 'index.wasm')), 'Missing Chrome or Web export');
fs.mkdirSync(output);
const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'dorbit-web-audio-'));
const server = http.createServer((request, response) => {
	const url = request.url.split('?')[0];
	if (url === '/empty') return response.end('<!doctype html><title>Preflight</title>');
	const file = path.join(root, url.slice(1));
	if (!/^\/index\.[a-z.0-9_-]+$/i.test(url) || !fs.existsSync(file)) {
		response.writeHead(404);
		return response.end();
	}
	const types = { '.html': 'text/html', '.js': 'application/javascript', '.wasm': 'application/wasm' };
	response.writeHead(200, { 'Content-Type': types[path.extname(file)] || 'application/octet-stream' });
	fs.createReadStream(file).pipe(response);
});
await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
const origin = 'http://127.0.0.1:' + server.address().port;
const browser = spawn(chrome, [
	'--headless=new', '--remote-debugging-pipe', '--user-data-dir=' + profile, '--no-first-run',
	'--no-default-browser-check', '--disable-background-networking', '--mute-audio', '--disable-audio-output',
	'--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1', '--disable-renderer-backgrounding',
	'--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows',
	...(has('autoplay') ? ['--autoplay-policy=no-user-gesture-required'] : []),
	...(has('software') ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--window-size=320,180']
		: ['--disable-software-rasterizer', '--window-size=1936,1231']),
	'about:blank',
], { windowsHide: true, stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
const exited = new Promise(resolve => browser.once('close', resolve));
const timeout = setTimeout(() => browser.kill(), 240000);
const send = devtools(browser, 45000);

// Seed just the audio file on this disposable origin, using the IDBFS schema
// of the pinned Godot build. No existing browser profile or saves are opened.
function seed(mute) {
	return new Promise((resolve, reject) => {
		const request = indexedDB.open('/userfs', 21);
		request.onupgradeneeded = () => {
			request.result.createObjectStore('FILE_DATA').createIndex('timestamp', 'timestamp');
		};
		request.onerror = () => reject(request.error);
		request.onsuccess = () => {
			const db = request.result;
			const tx = db.transaction('FILE_DATA', 'readwrite');
			const store = tx.objectStore('FILE_DATA');
			const timestamp = new Date();
			for (const dir of ['/userfs/godot', '/userfs/godot/app_userdata', '/userfs/godot/app_userdata/Dorbit']) {
				store.put({ mode: 0o40777, timestamp }, dir);
			}
			const text = '[audio]\nmaster=0.35\nmuted=' + mute + '\n';
			store.put({ mode: 0o100666, timestamp, contents: new TextEncoder().encode(text) },
				'/userfs/godot/app_userdata/Dorbit/audio.cfg');
			tx.oncomplete = () => { db.close(); resolve(true); };
			tx.onabort = () => reject(tx.error);
		};
	});
}

async function run() {
	const page = (await send('Target.getTargets')).targetInfos.find(t => t.type === 'page');
	const { sessionId } = await send('Target.attachToTarget', { targetId: page.targetId, flatten: true });
	const call = (method, params) => send(method, params, sessionId);
	async function get(expression) {
		const reply = await call('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true, userGesture: false });
		if (reply.exceptionDetails) throw Error(reply.exceptionDetails.exception?.description);
		return reply.result.value;
	}
	async function until(test) {
		for (let n = 0; n < 800; n++) {
			await wait(200);
			if (await get(test)) return;
		}
		throw Error('Timed out waiting for ' + test);
	}
	async function key(shift = false) {
		for (const type of ['keyDown', 'keyUp']) {
			await call('Input.dispatchKeyEvent', shift ? {
				type, key: 'Shift', code: 'ShiftLeft', windowsVirtualKeyCode: 16,
			} : {
				type, key: 'Enter', code: 'Enter', windowsVirtualKeyCode: 13, text: type === 'keyDown' ? '\r' : undefined,
			});
		}
	}
	await call('Page.enable');
	const source = fs.readFileSync(new URL('web_audio_probe.js', import.meta.url), 'utf8');
	await call('Page.addScriptToEvaluateOnNewDocument', { source });
	await call('Page.navigate', { url: origin + '/empty' });
	await until('document.title === "Preflight"');
	assert(await get('isSecureContext && "sinkId" in AudioContext.prototype && !!window.audioProbe && AudioContext.name === "Silent"'), 'Silent sink unavailable');
	if (has('mute') || has('half')) await get('(' + seed + ')(' + has('mute') + ')');
	if (has('missing-ready') || has('late-ready')) {
		await call('Page.addScriptToEvaluateOnNewDocument', { source: `
			Object.defineProperty(window, 'dorbitGraphics', { configurable: true, set(page) {
				Object.defineProperty(window, 'dorbitGraphics', { value: page, configurable: true });
				const ready = page.ready;
				page.ready = () => {
					audioMark('warm');
					if (${has('late-ready')}) setTimeout(() => { audioMark('delivery'); ready(); }, 1200);
				};
			}});` });
	}
	await call('Page.navigate', { url: origin + '/index.html' });
	await until('document.querySelector("#ready")?.hidden === false');
	await wait(550);
	const before = await get('[mixContext.state, mixContext.sinkId.type, !!mixContext.meter, audioProbe.errors]');
	console.log('Ready', before);
	assert.deepEqual(before.slice(1), ['none', true, []]);
	if (has('autoplay')) assert.equal(before[0], 'running');
	await call('Page.bringToFront');
	const button = has('fullscreen') ? 'play-fullscreen' : 'play-window';
	const point = await get('(() => {const b=document.getElementById("' + button + '"); b.focus();' +
		'const r=b.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2}})()');
	if (has('recovery')) await get('window.rejectResume=true');
	if (has('keyboard')) await key();
	else for (const type of ['mousePressed', 'mouseReleased']) {
		await call('Input.dispatchMouseEvent', { type, ...point, button: 'left', clickCount: 1 });
	}
	if (has('recovery')) {
		await wait(450);
		assert.equal(await get('mixContext.state'), 'suspended');
		await get('window.rejectResume=false;audioMark("retry")');
		await key(true);
	}
	await wait(4200);
	const played = await get('[mixContext.state, !!document.fullscreenElement, dorbitGraphics.game]');
	console.log('After Play without further input', played);
	if (has('pressure')) await get('window.launchLoad=45');
	await key();
	await until('dorbitGraphics.game === "flying"');
	await get('audioMark("flight")');
	await wait(4500);
	const phases = has('stress') ? ['control', 'relaxed', 'busy25', 'busy33', 'recovery'] : ['control'];
	for (const phase of phases) {
		const busy = phase.startsWith('busy') ? Number(phase.slice(4)) : 0;
		await get('slowFrames=' + (phase === 'relaxed') + ';busyMillis=' + busy + ';audioMark("' + phase + '")');
		await wait(has('stress') ? 9000 : 5500);
	}
	if (has('recovery')) {
		// Record the deliberate clock stop separately, with uninterrupted
		// graph samples on either side included in the total dropout scan.
		await get('mixContext.suspend()');
		await get('audioMark("held")');
		await wait(450);
		await get('audioMark("restored")');
		await key(true);
		await wait(3500);
		assert.equal(await get('mixContext.state'), 'running');
		phases.push('held', 'restored');
	}
	await get('slowFrames=false;busyMillis=0;audioMark("end")');
	await wait(400);
	const data = await get('(({pcm,...rest})=>({...rest,count:pcm.length,canvas:[canvas.width,canvas.height],sink:mixContext.sinkId.type}))(audioProbe)');
	assert.equal(data.sink, 'none');
	data.options = options;
	data.before = before;
	data.played = played;
	data.renderer = (await send('SystemInfo.getInfo')).gpu.auxAttributes.glRenderer;
	// Retain every delivered sample even when Chrome repeats a render
	// timestamp. Never repair, overwrite or pad a gap between deliveries.
	data.deliveries = [];
	const pcm = Buffer.alloc(Math.ceil(data.marks.end[1] * data.rate) * 4);
	let next = 0;
	for (let n = 0; n < data.count; n += 32) {
		const batch = await get('readAudio(' + n + ',' + (n + 32) + ')');
		for (const [frame, encoded] of batch) {
			if (!next) next = data.firstFrame = frame;
			data.deliveries.push(frame);
			const chunk = Buffer.from(encoded, 'base64');
			if (next * 4 < pcm.length) chunk.copy(pcm, next * 4);
			next += chunk.length / 4;
		}
	}
	assert(next >= pcm.length / 4 && pcm.length > 0, 'Capture ended early');
	assert(data.firstFrame <= Math.round(data.marks.play[1] * data.rate), 'Meter missed Play');
	fs.writeFileSync(path.join(output, 'mix.s16le'), pcm);
	measure(data, pcm, phases);
}

function measure(data, pcm, phases) {
	const { marks } = data;
	measureOutput(data, pcm, phases);
	console.log(data.renderer, data.canvas, 'ring', data.capacity, data.chunks, 'onset ms', data.onsetMs);
	for (const [phase, w] of Object.entries({ ...data.windows, total: data.total })) {
		console.log(phase, w.silent, '/', w.quanta, 'longest ms', w.longestMs, 'lag ms', w.lagMs);
	}
	fs.writeFileSync(path.join(output, 'result.json'), JSON.stringify(data));
	assert.deepEqual(data.clockJumps, [], 'Nonconsecutive worklet frames');
	assert(data.deliveries.every((frame, i) => frame === data.firstFrame + i * 8192), 'Meter missed a block');
	assert.deepEqual(data.errors, []);
	assert(data.capacity > 0 && (Object.keys(data.chunks).length || data.queue.length), 'Missing game mixer');
	assert(marks.launch && marks.play);
	if (has('baseline')) return;
	assert.equal(data.played[0], 'running', 'Play did not unlock the game graph');
	if (has('fullscreen')) {
		assert(data.fullscreen?.active, 'Fullscreen request lost user activation');
		assert(data.played[1] || data.fullscreen.refused, 'Missing fullscreen response');
	} else assert(!data.fullscreen && !data.played[1]);
	assert.equal(data.played[2], 'start');
	if (has('autoplay')) assert(data.firstFrame / data.rate < marks.play[1] - 0.5, 'Loading was not metered');
	if (has('missing-ready')) assert(marks.warm && marks.play[0] - marks.warm[0] > 90000 && !marks.delivery);
	if (has('late-ready')) assert(marks.delivery[0] - marks.warm[0] >= 1199 && marks.play[0] >= marks.delivery[0]);
	if (has('pressure')) assert(marks.pressure);
	if (has('recovery')) assert(marks.denied && marks.retry && marks.running[0] >= marks.retry[0]);
	if (has('mute')) return assert.equal(data.onset, null, 'Saved mute leaked audio');
	assert(data.onsetMs !== null && data.onsetMs >= 0 && data.onsetMs < 350, 'Audio during loading or late onset');
	if (data.wallOnsetMs !== undefined) assert(data.wallOnsetMs < 350, 'Late wall-clock onset');
	for (const [name, result] of Object.entries(data.windows)) {
		if (name === 'held') {
			assert(result.graphMs === 0 && result.wallMs >= 440);
			continue;
		}
		assert(result.quanta > 800 && Number.isFinite(result.frameMs[0]));
		assert(result.percent < (name.startsWith('busy') ? 2 : 0.5), name + ' starving');
		assert(result.longestMs <= 10, name + ' audible gap');
		assert(Math.abs(result.lagMs) < Math.max(50, result.wallMs * 0.01), name + ' graph clock stalled');
	}
	assert(data.total.longestMs <= 10, 'Dropout across phase boundary');
}

try {
	await run();
} finally {
	clearTimeout(timeout);
	browser.kill();
	await exited;
	server.closeAllConnections();
	server.close();
	fs.rmSync(profile, { recursive: true, force: true, maxRetries: 12, retryDelay: 200 });
}
