// Execute the actual page adapter against a deterministic clock and driver.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const shell = readFileSync(new URL('../web/shell.html', import.meta.url), 'utf8');
const adapter = shell.slice(shell.indexOf('let audioContext = null;'), shell.indexOf('// Engine start-up competes'));

function page() {
	const timers = new Set(), frames = new Set(), tasks = [];
	const context = {
		window: {}, document: { hidden: false }, console: { warn() {} },
		playing: true, graphicsReady: true, engineStarted: false,
		performance: { now: () => context.time }, time: 1,
		queueMicrotask: f => tasks.push(f),
		setInterval: f => { timers.add(f); return f; },
		clearInterval: f => timers.delete(f),
		requestAnimationFrame: f => { frames.add(f); return f; },
		cancelAnimationFrame: f => frames.delete(f),
	};
	vm.runInNewContext(adapter, context);
	return { bridge: context.window.dorbitGraphics, timers, frames, tasks, advance: ms => context.time += ms };
}

function audio() {
	const starts = [];
	const output = { connect() {}, disconnect() { this.closed = true; } };
	const context = {
		sampleRate: 48000, currentTime: 0, state: 'running', destination: { channelCount: 2 },
		createGain: () => output,
		createBuffer: () => ({ getChannelData: () => new Float32Array(512) }),
		createBufferSource: () => ({ connect() {}, start(at) { starts.push(at); } }),
	};
	const receive = () => {};
	const node = { context, port: { onmessage: receive }, disconnect() { this.detached = true; } };
	const driver = { worklet: node, ring_buffer: {
		consumed(size, port) { port.postMessage({ data: new Float32Array(size) }); },
	} };
	return { context, driver, node, receive, starts, output };
}

test('unsupported channels, absent driver, late setup and disconnect failure retain stock credits', () => {
	for (const scenario of ['mono', 'absent', 'late', 'disconnect']) {
		const { bridge, timers, frames } = page();
		const { context, driver, node, receive, output } = audio();
		if (scenario === 'mono') context.destination.channelCount = 1;
		if (scenario === 'late') driver.worklet = null;
		if (scenario === 'disconnect') node.disconnect = () => { throw Error('refused'); };
		bridge.bindAudio(context, scenario === 'absent' ? null : driver);
		assert(bridge.audible);
		driver.worklet = node;
		assert(bridge.audible);
		assert.equal(node.port.onmessage, receive);
		assert(!node.detached && !timers.size && !frames.size);
		if (scenario === 'disconnect') assert(output.closed);
	}
});

test('replacing a context cancels its pending launch and restores the handler', () => {
	const { bridge, tasks, timers, frames } = page();
	const first = audio(), second = audio();
	bridge.bindAudio(first.context, first.driver);
	assert(bridge.audible);
	bridge.state('flying');
	bridge.bindAudio(second.context, second.driver);
	assert(first.output.closed);
	assert.equal(first.node.port.onmessage, first.receive);
	second.context.state = 'suspended';
	assert(!bridge.audible);
	second.context.state = 'running';
	assert(bridge.audible);
	tasks.forEach(f => f());
	assert.equal(first.starts.length, 0);
	assert(second.starts.length > 0);
	assert.equal(timers.size, 1);
	assert.equal(frames.size, 1);
	second.context.state = 'closed';
	timers.forEach(f => f());
	assert(!timers.size && !frames.size);
});

test('only sustained visible underruns trigger help and mixing remains bounded', () => {
	const { bridge, tasks, timers } = page();
	const { context, driver, starts } = audio();
	bridge.bindAudio(context, driver);
	assert(bridge.audible);
	tasks.forEach(f => f());
	for (let i = 1; i <= 5; i++) {
		const previous = starts.length;
		context.currentTime += 0.18;
		timers.forEach(f => f());
		assert.equal(bridge.audioOverload, i === 5);
		assert(starts.length - previous <= 9);
	}
});

test('slow first decode cannot schedule the first slab in the past', () => {
	const { bridge, tasks } = page();
	const { context, driver, starts } = audio();
	const consume = driver.ring_buffer.consumed;
	driver.ring_buffer.consumed = (size, port) => {
		if (!starts.length) context.currentTime += 0.024;
		consume(size, port);
	};
	bridge.bindAudio(context, driver);
	assert(bridge.audible);
	tasks.forEach(f => f());
	assert.equal(Math.round(starts[0] * 48000), 1152 + 256);
	assert.equal(Math.round((starts[1] - starts[0]) * 48000), 512);
});

test('slow draws get a bounded rolling flight reserve that drains on timer recovery', () => {
	for (const gap of [0.15, 0.25, 0.3]) {
		const { bridge, tasks, timers, advance } = page();
		const { context, driver, starts } = audio();
		for (let n = 0; n <= 8; n++) {
			advance(gap * 1000);
			bridge.progress(n, 8);
		}
		bridge.bindAudio(context, driver);
		assert(bridge.audible);
		tasks.shift()();
		const horizon = () => starts.at(-1) + 512 / context.sampleRate - context.currentTime;
		assert(horizon() < 0.075, 'station remains responsive');
		bridge.state('flying');
		tasks.shift()();
		const tick = dt => {
			context.currentTime += dt;
			timers.forEach(f => f());
		};
		assert(horizon() > gap * 1.2 && horizon() < 0.411);
		tick(gap * 1.2);
		for (let draw = 0; draw < 12; draw++) {
			assert(horizon() >= gap && horizon() < 0.331);
			tick(gap);
			tick(0.002);
		}
		assert(!bridge.audioOverload);
		for (let i = 1; i < starts.length; i++) {
			assert.equal(Math.round((starts[i] - starts[i - 1]) * context.sampleRate), 512);
		}
		for (let n = 0; n < 180; n++) tick(0.008);
		assert(horizon() < 0.075, 'timer recovery drains reserve even at low frame rates');
	}
});

test('one compilation outlier and 33 ms busy frames retain the ordinary flight budget', () => {
	const { bridge, tasks, timers, advance } = page();
	const { context, driver, starts } = audio();
	for (let n = 0; n <= 8; n++) {
		advance(n === 6 ? 500 : 17);
		bridge.progress(n, 8);
	}
	bridge.bindAudio(context, driver);
	assert(bridge.audible);
	bridge.state('flying');
	tasks.forEach(f => f());
	assert(starts.at(-1) < 0.145);
	for (let i = 1; i <= 20; i++) {
		context.currentTime += 0.033;
		timers.forEach(f => f());
	}
	assert(starts.at(-1) - context.currentTime < 0.094);
});

test('release and cached preview cover a blocking draw before the next timer or microtask', () => {
	for (const kind of ['release', 'preview']) {
		const { bridge, tasks, timers } = page();
		const { context, driver, starts } = audio();
		bridge.state('start');
		bridge.bindAudio(context, driver);
		assert(bridge.audible);
		tasks.shift()();
		const horizon = () => starts.at(-1) + 512 / context.sampleRate - context.currentTime;
		assert(horizon() < 0.075);
		if (kind === 'release') {
			bridge.releaseAudio();
			assert(horizon() >= 0.175 && horizon() < 0.186);
			context.currentTime += 0.150;
			bridge.state('flying');
			tasks.shift()();
			const end = starts.at(-1);
			bridge.previewAudio(300);
			assert.equal(starts.at(-1), end);
		} else {
			bridge.previewAudio(240, true);
			assert.equal(Math.round(horizon() * context.sampleRate), 19200);
			context.currentTime += 0.35;
			for (let n = 0; n < 6; n++) {
				bridge.previewAudio(180);
				assert(horizon() >= 0.26 && horizon() < 0.291);
				context.currentTime += 0.2;
			}
		}
		for (let n = 0; n < 155; n++) {
			context.currentTime += 0.008;
			timers.forEach(f => f());
		}
		assert(horizon() < 0.075);
		for (let i = 1; i < starts.length; i++) {
			assert.equal(Math.round((starts[i] - starts[i - 1]) * context.sampleRate), 512);
		}
	}
});
