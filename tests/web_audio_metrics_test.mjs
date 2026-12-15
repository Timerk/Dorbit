import assert from 'node:assert/strict';
import test from 'node:test';
import vm from 'node:vm';
import { renderOffline } from './web_audio_offline.mjs';
import { measureOutput, auditDelivery, checkTimeline, quantumFrame, readPackets } from './web_audio_metrics.mjs';

test('a late 87th packet cannot outgrow the frozen 86-packet mute witness', async () => {
	const packets = Array.from({ length: 86 }, (_, i) => i);
	const received = [];
	for await (const packet of readPackets(packets.length, async (start, end) => {
		if (!start) packets.push(86);
		return packets.slice(start, end);
	})) received.push(packet);
	assert.deepEqual(received, packets.slice(0, 86));
	assert.equal(packets.length, 87);
});

test('all offline repetitions use the frozen submission list while the game keeps mixing', async () => {
	const queue = [[0, 0, 128], [0, 1, 128]];
	const starts = [];
	const context = {
		atob, window: { audioProbe: { queue, rate: 48000, states: [] },
			readQueued: (_, end) => Array(end).fill(Buffer.alloc(512).toString('base64')) },
		OfflineAudioContext: class {
			createBufferSource() { return { connect() {}, start(at) { starts.push(at); } }; }
			createBuffer() { return { getChannelData: () => new Float32Array(128) }; }
			async startRendering() {
				queue.push([0, 2, 128]);
				return this.createBuffer();
			}
		},
	};
	const results = await vm.runInNewContext('(' + renderOffline + ')(128, 1)', context);
	assert.equal(results.length, 3);
	assert.deepEqual(starts, [0, 0, 0]);
});

test('44.1 kHz endpoints land on whole quanta and a second Play invalidates the run', () => {
	assert.equal(quantumFrame(791680 / 44100, 44100), 791680);
	for (const rate of [44100, 48000]) {
		for (let i = 0; i < 22000; i++) assert.equal(quantumFrame(i * 128 / rate, rate), i * 128);
	}
	const marks = { play: [0, 0], denied: [1, 0], retry: [450, 0], launch: [4657, 4], flight: [4900, 4.2], end: [9500, 9] };
	const failures = [];
	const verify = repeated => checkTimeline({ marks, repeated }, [], (ok, text) => { if (!ok) failures.push(text); });
	verify([]);
	assert.deepEqual(failures, []);
	verify(['play']);
	verify(['retry']);
	marks.play = marks.launch;
	verify([]);
	assert.deepEqual(failures, ['Overwritten timeline marker', 'Overwritten timeline marker', 'Invalid chronology at denied']);
});

test('a clock jump under mute needs a complete correct independent sample sequence', () => {
	const pcm = Buffer.alloc(8192 * 4);
	const data = { firstFrame: 0, deliveries: [0], calls: [64], clockJumps: [[256, 128]],
		witness: { samples: 8192, errors: 0 } };
	assert(auditDelivery(data, pcm, pcm).verified);
	data.witness.samples--;
	assert(!auditDelivery(data, pcm, pcm).verified);
	data.witness = { samples: 8192, errors: 1 };
	assert(!auditDelivery(data, pcm, pcm).verified);
});

function capture(silence, early = false) {
	const rate = 48000;
	const marker = (q, lag = 0) => [q * 128000 / rate + lag, q * 128 / rate];
	const data = {
		rate, frames: [], before: ['running'],
		marks: { play: marker(10), launch: marker(30), control: marker(40), busy33: marker(60), end: marker(90, 137) },
	};
	const pcm = Buffer.alloc(90 * 512);
	for (let block = early ? 8 : 13; block < 90; block++) {
		if (!silence.includes(block)) pcm.writeInt16LE(1, block * 512 + 2);
	}
	measureOutput(data, pcm, ['control', 'busy33']);
	return data;
}

test('startup silence is reported separately, including premature playback', () => {
	const data = capture([]);
	assert.equal(data.startup.silent, 3);
	assert.equal(data.total.silent, 0);
	assert.equal(data.total.quanta, 77);
	assert(capture([], true).onsetMs < 0);
});

test('intentional silence ends at unmute and the launch is still fully metered', () => {
	const data = capture([]);
	data.marks.unmute = [20 * 128000 / data.rate, 20 * 128 / data.rate];
	const pcm = Buffer.alloc(90 * 512, 1);
	pcm.fill(0, 0, 24 * 512);
	pcm.fill(0, 30 * 512, 33 * 512);
	measureOutput(data, pcm, ['control', 'busy33']);
	assert(Math.abs(data.activation.graphMs - 4 * 128000 / data.rate) < 0.001);
	assert.equal(data.windows.launch.silent, 3);
	assert.equal(data.total.silent, 3);
	pcm.writeInt16LE(1, 18 * 512);
	measureOutput(data, pcm, ['control', 'busy33']);
	assert(data.onset < data.marks.unmute[1]);
});

test('count launch, final block, clock drift and a dropout across a pressure boundary', () => {
	const data = capture([30, 58, 59, 60, 61, 62, 63, 89]);
	assert.equal(data.windows.launch.silent, 1);
	assert.equal(data.windows.control.silent, 2);
	assert.equal(data.windows.busy33.silent, 5);
	assert.equal(data.total.silent, 8);
	assert.equal(data.total.longestMs, 16);
	assert.equal(data.total.gaps[1].quanta, 6);
	assert(Math.abs(data.windows.busy33.lagMs - 137) < 0.001);
	assert.equal(Object.values(data.windows).reduce((n, win) => n + win.quanta, 0), data.total.quanta);
});

test('only an exact stereo and callback match establishes a stale timestamp', () => {
	const scheduled = Buffer.alloc(8192 * 4 * 3);
	for (let i = 0; i < scheduled.length; i += 4) scheduled.writeUInt32LE(i + 1, i);
	const data = { firstFrame: 0, deliveries: [0, 8064, 16384], calls: [64, 128, 192],
		clockJumps: [[8192, 8064], [8192, 8320]] };
	const audit = (bytes, meta = data) => auditDelivery(meta, bytes, scheduled);
	assert.equal(audit(scheduled).clock, 'stale timestamp, PCM verified');
	assert.equal(auditDelivery(data, scheduled, null).clock, 'unverified');
	assert.equal(audit(scheduled, { ...data, calls: [64, 64, 192] }).sequence, false);
	assert.equal(audit(scheduled, { ...data, calls: [64, 192] }).verified, false);
	const silence = Buffer.alloc(scheduled.length);
	assert.equal(auditDelivery(data, silence, silence).clock, 'unverified');
	for (const source of [8192 - 128, 8192 + 128]) {
		const edited = Buffer.from(scheduled);
		scheduled.copy(edited, 8192 * 4, source * 4, (source + 128) * 4);
		const result = audit(edited);
		assert.equal(result.verified, false);
		assert.equal(result.different, 128);
		assert.equal(result.firstDifference, 8192);
	}
	const oneChannel = Buffer.from(scheduled);
	oneChannel[2] ^= 1;
	assert.equal(audit(oneChannel).different, 1);
});

test('Enter can unlock audio and launch without a negative station phase', () => {
	const data = capture([]);
	data.marks.retry = data.marks.launch = [450, 0];
	data.marks.play = [0, 0];
	data.marks.control = [1450, 1];
	data.marks.end = [2450, 2];
	data.before = ['suspended'];
	data.marks.running = [456, 0];
	const pcm = Buffer.alloc(96000 * 4, 1);
	pcm.fill(0, 0, 40 * 512);
	measureOutput(data, pcm, ['control']);
	assert.equal(data.windows.station.quanta, 0);
	assert.equal(data.rawLaunch.silent, 40);
	assert.equal(data.windows.launch.quanta, 335);
	assert.equal(data.total.silent, 0);
	assert.equal(data.activation.waitMs, 450);
	assert(Math.abs(data.activation.wallMs - 112.667) < 0.001);
});
