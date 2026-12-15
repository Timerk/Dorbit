import assert from 'node:assert/strict';
import test from 'node:test';
import { measureOutput } from './web_audio_metrics.mjs';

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
