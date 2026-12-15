// Optional full-draw regression against an exported Web build. Node 22, Chrome
// with silent Web Audio sinks and hardware WebGL. See --software for a diagnostic.
// node tests/web_audio.mjs build/web <fresh-output-directory> --stress
// Repeat with --keyboard, --fullscreen, --mute, --half and/or --autoplay.
// --baseline records a comparison even when continuity and onset checks fail.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { devtools } from '../tools/web_shaders.mjs';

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
		for (let n = 0; n < 650; n++) {
			await wait(200);
			if (await get(test)) return;
		}
		throw Error('Timed out waiting for ' + test);
	}
	async function enter() {
		for (const type of ['keyDown', 'keyUp']) {
			await call('Input.dispatchKeyEvent', {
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
	if (has('keyboard')) await enter();
	else for (const type of ['mousePressed', 'mouseReleased']) {
		await call('Input.dispatchMouseEvent', { type, ...point, button: 'left', clickCount: 1 });
	}
	await wait(4200);
	const played = await get('[mixContext.state, !!document.fullscreenElement, dorbitGraphics.game]');
	console.log('After Play without further input', played);
	await enter();
	await until('dorbitGraphics.game === "flying"');
	await get('audioMark("flight")');
	await wait(4500);
	const phases = has('stress') ? ['control', 'relaxed', 'busy25', 'busy33', 'recovery'] : ['control'];
	for (const phase of phases) {
		const busy = phase.startsWith('busy') ? Number(phase.slice(4)) : 0;
		await get('slowFrames=' + (phase === 'relaxed') + ';busyMillis=' + busy + ';audioMark("' + phase + '")');
		await wait(has('stress') ? 9000 : 5500);
	}
	await get('slowFrames=false;busyMillis=0;audioMark("end")');
	await wait(400);
	const data = await get('(({pcm,...rest})=>({...rest,count:pcm.length,canvas:[canvas.width,canvas.height],sink:mixContext.sinkId.type}))(audioProbe)');
	assert.equal(data.sink, 'none');
	data.options = options;
	data.before = before;
	data.played = played;
	data.renderer = (await send('SystemInfo.getInfo')).gpu.auxAttributes.glRenderer;
	const pcm = Buffer.alloc(Math.ceil(data.marks.end[1] * data.rate) * 4);
	let next = 0;
	for (let n = 0; n < data.count; n += 32) {
		const batch = await get('audioProbe.pcm.slice(' + n + ',' + (n + 32) + ')');
		for (const [frame, encoded] of batch) {
			if (!next) data.firstFrame = frame;
			else assert.equal(frame, next, 'Meter missed a block');
			const chunk = Buffer.from(encoded, 'base64');
			if (frame * 4 < pcm.length) chunk.copy(pcm, frame * 4);
			next = frame + chunk.length / 4;
		}
	}
	assert(next >= pcm.length / 4 && pcm.length > 0, 'Capture ended early');
	fs.writeFileSync(path.join(output, 'mix.s16le'), pcm);
	measure(data, pcm, phases);
}

function measure(data, pcm, phases) {
	const { marks, rate } = data;
	const samples = new Int16Array(pcm.buffer, pcm.byteOffset, pcm.length / 2);
	const active = new Uint8Array(Math.floor(samples.length / 256));
	let first = -1;
	for (let i = 0; i < samples.length; i++) {
		if (!samples[i]) continue;
		if (first < 0) first = i;
		active[Math.floor(i / 256)] = 1;
	}
	data.onset = first < 0 ? null : first / (rate * 2);
	data.onsetMs = first < 0 ? null : (data.onset - marks.play[1]) * 1000;
	if (data.onset !== null && marks.running && data.before[0] === 'suspended') {
		data.wallOnsetMs = marks.running[0] - marks.play[0] + (data.onset - marks.running[1]) * 1000;
	}
	data.windows = {};
	for (const [index, phase] of phases.entries()) {
		const [start, a] = marks[phase];
		const [end, b] = marks[phases[index + 1] || 'end'];
		const slice = active.slice(Math.ceil((a + 1.5) * rate / 128), Math.floor((b - 0.1) * rate / 128));
		const frames = data.frames.filter(([t]) => t >= start + 1500 && t < end - 100).map(row => row[1]).sort((x, y) => x - y);
		const silent = slice.filter(x => !x).length;
		data.windows[phase] = {
			quanta: slice.length, silent, percent: 100 * silent / slice.length,
			frameMs: [0.5, 0.95, 1].map(q => frames[Math.floor((frames.length - 1) * q)]),
		};
	}
	console.log(data.renderer, data.canvas, 'ring', data.capacity, data.chunks, 'onset ms', data.onsetMs, data.windows);
	fs.writeFileSync(path.join(output, 'result.json'), JSON.stringify(data));
	assert.deepEqual(data.errors, []);
	assert(data.capacity > 0 && Object.keys(data.chunks).length, 'Missing game worklet');
	assert(marks.launch && marks.play);
	if (has('baseline')) return;
	assert.equal(data.played[0], 'running', 'Play did not unlock the game graph');
	if (has('fullscreen')) {
		assert(data.fullscreen?.active, 'Fullscreen request lost user activation');
		assert(data.played[1] || data.fullscreen.refused, 'Missing fullscreen response');
	} else assert(!data.fullscreen && !data.played[1]);
	assert.equal(data.played[2], 'start');
	if (has('autoplay')) assert(data.firstFrame / rate < marks.play[1] - 0.5, 'Loading was not metered');
	if (has('mute')) return assert.equal(first, -1, 'Saved mute leaked audio');
	assert(data.onsetMs !== null && data.onsetMs >= 0 && data.onsetMs < 350, 'Audio during loading or late onset');
	for (const [name, result] of Object.entries(data.windows)) {
		assert(result.quanta > 800 && Number.isFinite(result.frameMs[0]));
		assert(result.percent < (name.startsWith('busy') ? 2 : 0.5), name + ' starving');
	}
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
