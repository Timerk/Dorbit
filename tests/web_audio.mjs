// Optional full-draw regression against an exported Web build. Node 22, Chrome
// with silent Web Audio sinks and hardware WebGL. See --software for a diagnostic.
// node tests/web_audio.mjs build/web <fresh-output-directory> --stress
// Repeat with --keyboard, --fullscreen, --mute, --half and/or --autoplay.
// --pressure adds one 45 ms launch stall. --recovery tests denied Play and
// a subsequent suspension. --missing-ready waits for the real 120 s fallback.
// --late-ready delays the normal ready notification by 1.2 s.
// --stock leaves the stock driver connected. --minimal renders a silent
// worklet alone to measure clock progress without Godot. --rate44 uses 44.1 kHz.
// --enter retries a refused Play with the launch key. --reference adds a
// second, isolated silent clock for paired observations within the same tab.
// --low seeds the existing Low preset in the disposable browser profile.
// --scale50 uses Low with 50% 3D render scale. --desktop uses 960 x 600.
// --hangar takes separate interaction screenshots before launch. Keep
// screenshot runs separate from the uninterrupted performance controls.
// Add --noshot to exercise identical drag, zoom and Settings input without
// screenshots. --click-start uses the actual Start button instead of Enter.
// --narrow --unmute starts muted and uses the Audio tab before launch.
// --hint deliberately starves the mixer and captures the real overload hint.
// Expect a nonzero continuity result. --narrow uses a small desktop surface.
// --offline repeats the submitted program at the recorded suspension points.
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { devtools } from '../tools/web_shaders.mjs';
import { measureOutput, auditDelivery, checkTimeline, quantumFrame, readPackets } from './web_audio_metrics.mjs';
import { renderOffline } from './web_audio_offline.mjs';

const [root, output, ...options] = process.argv.slice(2);
const has = flag => options.includes('--' + flag);
const chrome = process.env.DORBIT_CHROME || 'C:/Program Files/Google/Chrome/Application/chrome.exe';
assert(fs.existsSync(chrome) && (has('minimal') || fs.existsSync(path.join(root, 'index.wasm'))), 'Missing Chrome or Web export');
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
	...(has('software') ? ['--use-angle=swiftshader', '--enable-unsafe-swiftshader'] : ['--disable-software-rasterizer']),
	'--window-size=' + (has('narrow') ? '576,555' : has('desktop') || has('software') ? '976,751' : '1936,1231'),
	'about:blank',
], { windowsHide: true, stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
const exited = new Promise(resolve => browser.once('close', resolve));
const timeout = setTimeout(() => browser.kill(), 240000);
const send = devtools(browser, 45000);

// Seed requested settings on this disposable origin, using the IDBFS schema
// of the pinned Godot build. No existing browser profile or saves are opened.
function seed(mute, half, low, scale50) {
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
			function save(file, text) {
				store.put({ mode: 0o100666, timestamp, contents: new TextEncoder().encode(text) },
					'/userfs/godot/app_userdata/Dorbit/' + file);
			}
			if (half || mute) save('audio.cfg', '[audio]\nmaster=0.35\nmuted=' + mute + '\n');
			if (low || scale50) save('settings.cfg', '[graphics]\nrender_scale=' + (scale50 ? 0.5 : 0.75) + '\nmsaa_3d=0\nanisotropic_filtering=1\n' +
				'shadow_quality=0\neffects_quality=1\ntemporal_aa=0\nbloom=false\nssao=false\nssil=false\n' +
				'ssr=false\nvolumetric_fog=false\ncolor_grade=true\nfilm_effects=false\n');
			tx.oncomplete = () => { db.close(); resolve(true); };
			tx.onabort = () => reject(tx.error);
		};
	});
}

function savedFile(name) {
	return new Promise((resolve, reject) => {
		const request = indexedDB.open('/userfs');
		request.onerror = () => reject(request.error);
		request.onsuccess = () => {
			const db = request.result;
			const read = db.transaction('FILE_DATA').objectStore('FILE_DATA')
				.get('/userfs/godot/app_userdata/Dorbit/' + name);
			read.onsuccess = () => resolve(read.result ? new TextDecoder().decode(read.result.contents) : '');
			read.onerror = () => reject(read.error);
			db.close();
		};
	});
}

async function run() {
	const failures = [];
	const check = (condition, message) => { if (!condition) failures.push(message); };
	const page = (await send('Target.getTargets')).targetInfos.find(t => t.type === 'page');
	const { sessionId } = await send('Target.attachToTarget', { targetId: page.targetId, flatten: true });
	const call = (method, params) => send(method, params, sessionId);
	async function get(expression) {
		const reply = await call('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true, userGesture: false });
		if (reply.exceptionDetails) throw Error(reply.exceptionDetails.exception?.description);
		return reply.result.value;
	}
	async function until(test, attempts = 800) {
		for (let n = 0; n < attempts; n++) {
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
	assert(await get('(async()=>{const c=new AudioContext(); const silent=c.sinkId.type==="none"; await c.close(); return silent})()'));
	await call('Page.addScriptToEvaluateOnNewDocument', { source: `
		window.rate44 = ${has('rate44')};
		window.muteWitness = ${has('mute') || has('unmute')};
		window.pairedClock = ${has('reference')};` });
	const settings = ['mute', 'half', 'low', 'scale50'].map(has);
	if (has('unmute')) settings[0] = true;
	if (settings.some(Boolean)) await get('(' + seed + ')(' + settings.join(',') + ')');
	if (has('missing-ready') || has('late-ready') || has('stock') || has('disconnect-error')) {
		await call('Page.addScriptToEvaluateOnNewDocument', { source: `
			Object.defineProperty(window, 'dorbitGraphics', { configurable: true, set(page) {
				Object.defineProperty(window, 'dorbitGraphics', { value: page, configurable: true });
				if (${has('stock')}) {
					const bind = page.bindAudio;
					page.bindAudio = context => bind(context, null);
				}
				if (${has('disconnect-error')}) {
					const disconnect = AudioNode.prototype.disconnect;
					AudioNode.prototype.disconnect = function (...args) {
						if (this instanceof AudioWorkletNode && args[0] === this.context.destination) {
							audioMark('disconnectError');
							throw Error('Injected disconnect failure');
						}
						return disconnect.apply(this, args);
					};
				}
				if (!${has('missing-ready') || has('late-ready')}) return;
				const ready = page.ready;
				page.ready = () => {
					audioMark('warm');
					if (${has('late-ready')}) setTimeout(() => { audioMark('delivery'); ready(); }, 1200);
				};
			}});` });
	}
	if (has('minimal')) {
		await call('Page.navigate', { url: origin + '/empty?clock' });
		await until('location.search === "?clock" && !!document.body');
		await get(`(() => {
			document.body.innerHTML='<button id="play-window" class="play">Play</button><div id="ready"></div>';
			window.dorbitGraphics = { game: 'start' };
			const ctx = new AudioContext();
			document.querySelector('button').onclick = event => {
				event.currentTarget.blur();
				ctx.resume().catch(() => {});
			};
			window.addEventListener('keydown', e => {
				if (ctx.state === 'suspended') ctx.resume().catch(() => {});
				if (e.key === 'Enter') dorbitGraphics.game = 'flying';
			});
		})()`);
	} else await call('Page.navigate', { url: origin + '/index.html' });
	await until('document.querySelector("#ready")?.hidden === false');
	await wait(550);
	const before = await get('[mixContext.state, mixContext.sinkId.type, !!mixContext.meter, audioProbe.errors]');
	console.log('Ready', before);
	assert.deepEqual(before.slice(1), ['none', true, []]);
	if (has('autoplay')) check(before[0] === 'running', 'Autoplay control did not start');
	await call('Page.bringToFront');
	const button = has('fullscreen') ? 'play-fullscreen' : 'play-window';
	const point = await get('(() => {const b=document.getElementById("' + button + '"); b.focus();' +
		'const r=b.getBoundingClientRect();return {' +
		'x:(Math.max(0,r.left)+Math.min(innerWidth,r.right))/2,' +
		'y:(Math.max(0,r.top)+Math.min(innerHeight,r.bottom))/2}})()');
	const refused = has('recovery') || has('enter');
	if (refused) await get('window.rejectResume=true');
	if (has('keyboard')) await key();
	else for (const type of ['mousePressed', 'mouseReleased']) {
		await call('Input.dispatchMouseEvent', { type, ...point, button: 'left', clickCount: 1 });
	}
	if (refused) {
		await wait(450);
		check(await get('mixContext.state') === 'suspended', 'Refusal did not suspend');
		await get('window.rejectResume=false;audioMark("retry")');
		await key(!has('enter'));
	}
	if (has('hint')) {
		await wait(500);
		await get(`(async () => {
			for (let i = 0; i < 7; i++) {
				await new Promise(resolve => setTimeout(resolve, 120));
				const end = performance.now() + 170;
				while (performance.now() < end) { /* deliberate mixer starvation */ }
			}
		})()`);
		await wait(1650);
		const shot = await call('Page.captureScreenshot', { format: 'png' });
		fs.writeFileSync(path.join(output, 'hint.png'), Buffer.from(shot.data, 'base64'));
	} else if (!has('enter')) await wait(4200);
	const preview = {};
	const readFile = name => get('(' + savedFile + ')(' + JSON.stringify(name) + ')');
	const click = async (x, y) => {
		const [width, height] = await get('[innerWidth, innerHeight]');
		for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased']) {
			await call('Input.dispatchMouseEvent', { type, x: x * width, y: y * height,
				button: 'left', clickCount: 1 });
		}
	};
	const press = async (key, code, windowsVirtualKeyCode) => {
		for (const type of ['keyDown', 'keyUp']) {
			await call('Input.dispatchKeyEvent', { type, key, code, windowsVirtualKeyCode });
		}
		await wait(135);
	};
	if (has('unmute') || has('settings')) {
		await click(0.074, 0.9);
		await wait(460);
		check(await get('dorbitGraphics.game === "menu"'), 'Settings did not open');
		if (has('unmute')) {
			// Hit the actual tab and switch in the 560 x 404 layout. The initial
			// keyboard focus depends on how the player entered the game.
			await click(170 / 560, 88 / 404);
			await wait(460);
			await get('audioMark("unmute")');
			await click(511 / 560, 228 / 404);
			// Leave at least 800 audible quanta before launch even at 44.1 kHz.
			await wait(1800);
		}
		await press('Escape', 'Escape', 27);
		await wait(1000);
		check(await get('dorbitGraphics.game === "start"'), 'Settings did not return to Start');
	}
	if (has('hangar')) {
		const [width, height] = await get('[innerWidth, innerHeight]');
		const mouse = (type, x, y, extra = {}) => call('Input.dispatchMouseEvent',
			{ type, x: x * width, y: y * height, ...extra });
		const shot = async name => {
			await wait(1200);
			preview[name] = await get('audioProbe.stationViews');
			await get('audioMark("' + name + '")');
			if (has('noshot')) return;
			const png = await call('Page.captureScreenshot', { format: 'png' });
			fs.writeFileSync(path.join(output, name + '.png'), Buffer.from(png.data, 'base64'));
		};
		await shot('idle');
		await shot('cache');
		const left = { button: 'left', clickCount: 1 };
		await mouse('mouseMoved', 0.57, 0.5);
		await mouse('mousePressed', 0.57, 0.5, left);
		for (let i = 1; i <= 5; i++) {
			await mouse('mouseMoved', 0.57 + i * 0.024, 0.5, { button: 'left', buttons: 1 });
			await wait(100);
		}
		await mouse('mouseReleased', 0.69, 0.5, left);
		await shot('rotate');
		for (let i = 0; i < 3; i++) await mouse('mouseWheel', 0.57, 0.5, { deltaX: 0, deltaY: 120 });
		await shot('zoom');
		for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased']) await mouse(type, 0.074, 0.9, left);
		await shot('settings');
		for (const type of ['keyDown', 'keyUp']) {
			await call('Input.dispatchKeyEvent', { type, key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 });
		}
		await shot('return');
		// In the slow-preview fixture, identify the offscreen ship viewport
		// by its draw history. Exclude the main canvas and square shadow maps.
		const cached = Object.keys(preview.idle).find(size => {
			const [w, h] = size.split('x').map(Number);
			const counts = Object.values(preview).map(view => view[size]);
			const [idle, cache, rotate, zoom, settings, back] = counts;
			return w !== h && (w !== width || h !== height) &&
				idle === cache && rotate > cache && zoom > rotate && settings === zoom && back > settings;
		});
		if (has('software')) check(cached, 'Expected idle cache and redraw on orbit, zoom and return');
		else check(Object.keys(preview.idle).some(size => {
			const [w, h] = size.split('x').map(Number);
			return w !== h && (w !== width || h !== height) && preview.rotate[size] > preview.cache[size]
				&& preview.zoom[size] > preview.rotate[size] && preview.return[size] > preview.settings[size];
		}), 'Missing active orbit, zoom or return draws');
	}
	const played = await get('[mixContext.state, !!document.fullscreenElement, dorbitGraphics.game]');
	console.log('After Play without further input', played);
	if (has('pressure')) await get('window.launchLoad=45');
	if (has('click-start')) {
		await get('window.pointerStart=true');
		await click(0.85, 0.9);
	} else if (!has('enter')) await key();
	await until('dorbitGraphics.game === "flying"', 60);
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
		check(await get('mixContext.state') === 'running', 'Failed to recover');
		phases.push('held', 'restored');
	}
	await get('slowFrames=false;busyMillis=0;audioMark("end")');
	await wait(400);
	const data = await get('(({pcm,...rest})=>({...rest,count:pcm.length,canvas:window.canvas?[canvas.width,canvas.height]:[],overload:!!dorbitGraphics.audioOverload,sink:mixContext.sinkId.type}))(audioProbe)');
	assert.equal(data.sink, 'none');
	data.options = options;
	if (!has('minimal')) {
		data.preview = preview;
		data.surface = await get(`(() => {
			const gl = canvas.getContext("webgl2");
			return {page: [innerWidth, innerHeight], game: [gl.drawingBufferWidth, gl.drawingBufferHeight],
				css: [canvas.clientWidth, canvas.clientHeight], pixelRatio: devicePixelRatio};
		})()`);
		const scale = has('scale50') ? 0.5 : has('low') ? 0.75 : 1;
		const size = data.surface.game.map(n => Math.floor(n * scale));
		data.surface.scene = data.viewports[size.join('x')] ? size : null;
		check(data.surface.scene, 'Expected flight render dimensions missing');
		if (scale !== 1) {
			data.saved = await readFile('settings.cfg');
			check(data.saved.includes('render_scale=' + scale), 'Saved render scale changed');
		}
		if (has('unmute') || has('mute')) {
			data.audioSettings = await readFile('audio.cfg');
			check(data.audioSettings.includes('muted=' + !has('unmute')) &&
				data.audioSettings.includes('master=0.35'), 'Saved mute or gain changed unexpectedly');
			check(data.witness, 'Missing mute ordering witness');
		}
		console.log('Surface', data.surface, 'flight viewports', data.viewports);
	}
	data.before = before;
	data.played = played;
	data.renderer = (await send('SystemInfo.getInfo')).gpu.auxAttributes.glRenderer;
	// Retain every delivered sample even when Chrome repeats a render
	// timestamp. Never repair, overwrite or pad a gap between deliveries.
	data.deliveries = [];
	data.calls = [];
	checkTimeline(data, phases, check);
	const pcm = Buffer.alloc(quantumFrame(data.marks.end[1], data.rate) * 4);
	let next = 0;
	const packets = readPackets(data.count, (start, end) => get('readAudio(' + start + ',' + end + ')'));
	for await (const [frame, encoded, calls] of packets) {
		if (!next) next = data.firstFrame = frame;
		data.deliveries.push(frame);
		data.calls.push(calls);
		const chunk = Buffer.from(encoded, 'base64');
		if (next * 4 < pcm.length) chunk.copy(pcm, next * 4);
		next += chunk.length / 4;
	}
	check(data.deliveries.length === data.count, 'Packet count changed during transfer');
	check(next >= pcm.length / 4 && pcm.length > 0, 'Capture ended early');
	check(data.firstFrame <= Math.round(data.marks.play[1] * data.rate), 'Meter missed Play');
	fs.writeFileSync(path.join(output, 'mix.s16le'), pcm);
	const expected = data.queue.length ? Buffer.alloc(pcm.length) : null;
	let edge = 0;
	data.queueBreaks = [];
	for (let n = 0; n < data.queue.length; n += 128) {
		const batch = await get('readQueued(' + n + ',' + Math.min(n + 128, data.queue.length) + ')');
		for (const [i, encoded] of batch.entries()) {
			const [, at, size] = data.queue[n + i];
			const frame = Math.round(at * data.rate);
			if (edge && frame !== edge && edge < pcm.length / 4) data.queueBreaks.push([edge, frame]);
			edge = frame + size;
			const bytes = Buffer.from(encoded, 'base64');
			check(bytes.length === 4 * size, 'Invalid queued stereo buffer');
			if (4 * frame < pcm.length) bytes.copy(expected, 4 * frame);
		}
	}
	if (expected) fs.writeFileSync(path.join(output, 'expected.s16le'), expected);
	data.delivery = auditDelivery(data, pcm, expected);
	measure(data, pcm, phases, check);
	if (has('offline')) {
		try {
			data.offline = await get('(' + renderOffline + ')(' + pcm.length / 4 + ',' + data.queue.length + ')');
			check(data.queue.length && data.offline[1].requested.length, 'Missing offline program or stops');
			for (const render of data.offline) {
				check(!render.different, 'Offline sample mismatch');
				check(render.requested.join() === render.reached.join(), 'Offline stop missed');
			}
		} catch (error) {
			failures.push('Offline render failed ' + error);
		}
	}
	data.failures = failures;
	fs.writeFileSync(path.join(output, 'result.json'), JSON.stringify(data));
	if (failures.length) throw Error(failures.join('\n'));
}

function measure(data, pcm, phases, check) {
	const { marks } = data;
	measureOutput(data, pcm, phases);
	console.log(data.renderer, data.canvas, 'ring', data.capacity, data.chunks, 'onset ms', data.onsetMs);
	for (const [phase, w] of Object.entries({ ...data.windows, total: data.total })) {
		console.log(phase, w.silent, '/', w.quanta, 'longest ms', w.longestMs, 'lag ms', w.lagMs);
	}
	console.log('Delivery', data.delivery, 'clock jumps', data.clockJumps.length, 'running lag', data.runningLagMs);
	const silent = (has('mute') && !has('unmute')) || has('minimal');
	const stock = has('stock') || has('disconnect-error');
	check(!data.errors.length, 'Probe errors ' + JSON.stringify(data.errors));
	check(data.delivery.sequence, 'Missing or repeated worklet callbacks');
	if (data.witness) check(data.delivery.ordered, 'Mute ordering witness failed');
	check(data.delivery.clock !== 'unverified', 'Clock anomaly without positive sample proof');
	check(data.clips === 0, 'Clipped output');
	if (has('hint')) check(data.overload, 'Overload not detected');
	if (!has('minimal')) {
		check(data.capacity > 0 && (Object.keys(data.chunks).length || data.queue.length), 'Missing game mixer');
		check(stock ? !data.queue.length : !!data.queue.length, 'Unexpected driver path');
		if (has('disconnect-error')) check(marks.disconnectError, 'Missing disconnect failure');
		if (!stock) {
			check(!data.delivery.different, 'Scheduled and received PCM differ');
			check(!data.queueBreaks.length, 'Nonconsecutive scheduled chunks');
			if (!silent) check(data.delivery.verified, 'Missing queued PCM evidence');
			if (has('settings') || has('unmute') || has('hangar')) {
				// Exclude the launch gesture itself, which can share a timestamp
				// with a submission. A busy station holds 94 ms plus one slab.
				const launch = marks.launch[1];
				const slab = data.queue.findLast(([at]) => at < launch);
				data.prelaunchMs = slab && (slab[1] + slab[2] / data.rate - launch) * 1000;
				check(data.prelaunchMs >= 0 && data.prelaunchMs < 110, 'Preview reserve persisted until launch');
			}
		}
	}
	if (has('reference')) check(data.reference?.length > 20, 'Silent reference did not run');
	if (has('rate44')) check(data.rate === 44100, 'Did not run at 44.1 kHz');
	check(data.played[0] === 'running' || (has('enter') && marks.running), 'Play did not unlock the game graph');
	if (has('fullscreen')) {
		check(data.fullscreen?.active, 'Fullscreen request lost user activation');
		check(data.played[1] || data.fullscreen?.refused, 'Missing fullscreen response');
	} else check(!data.fullscreen && !data.played[1], 'Unexpected fullscreen');
	check(data.played[2] === 'start' || has('enter'), 'Unexpected game state');
	if (has('autoplay')) check(data.firstFrame / data.rate < marks.play[1] - 0.5, 'Loading was not metered');
	if (has('missing-ready')) check(marks.warm && marks.play[0] - marks.warm[0] > 90000 && !marks.delivery, 'Warmup timeout');
	if (has('late-ready')) check(marks.delivery && marks.delivery[0] - marks.warm[0] >= 1199 && marks.play[0] >= marks.delivery[0], 'Delayed ready');
	if (has('pressure')) check(marks.pressure, 'Missing pressure');
	if (has('recovery') || has('enter')) check(marks.denied && marks.retry && marks.running?.[0] >= marks.retry[0], 'Missing recovery');
	if (silent) check(data.onset === null, 'Unexpected audio');
	else {
		if (has('unmute')) {
			check(marks.unmute && data.onset !== null && data.onset >= marks.unmute[1] &&
				data.activation.graphMs < 350, 'Sound before unmute or late unmute onset');
		} else {
			check(data.onsetMs !== null && data.onsetMs >= 0 && data.onsetMs < 350, 'Audio during loading or late onset');
		}
		if (data.wallOnsetMs !== undefined) check(data.wallOnsetMs < 350, 'Late wall-clock onset');
		check(data.total.longestMs <= 10, 'Dropout across phase boundary');
	}
	for (const [name, result] of Object.entries(data.windows)) {
		if (name === 'held') {
			check(result.graphMs === 0 && result.wallMs >= 440, 'Suspension did not stop graph');
			continue;
		}
		if (name === 'station' && has('enter') && !result.quanta) continue;
		check(result.quanta > 800 && Number.isFinite(result.frameMs[0]), name + ' incomplete');
		check(Math.abs(result.lagMs) < Math.max(50, result.wallMs * 0.01), name + ' graph clock stalled');
		if (silent) continue;
		check(result.percent < (name.startsWith('busy') ? 2 : 0.5), name + ' starving');
		check(result.longestMs <= 10, name + ' audible gap');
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
