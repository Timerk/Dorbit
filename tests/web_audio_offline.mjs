// Executed inside the disposable page after the live take. Render the same
// scheduled PCM16 a second way, with no realtime sink, worklet or refill.
export async function renderOffline(frames, submitted) {
	const { rate, states } = window.audioProbe;
	// The live game keeps submitting buffers while each offline render awaits.
	// Pin the queue to exactly the same take for all three comparisons.
	const queue = window.audioProbe.queue.slice(0, submitted);
	const slabs = window.readQueued(0, queue.length).map(raw => {
		const bytes = Uint8Array.from(atob(raw), c => c.charCodeAt(0));
		return new Int16Array(bytes.buffer);
	});
	const expected = new Int16Array(frames * 2);
	for (const [index, [, at, size]] of queue.entries()) {
		const start = Math.round(at * rate);
		if (start >= frames) continue;
		expected.set(slabs[index].subarray(0, Math.min(size, frames - start) * 2), start * 2);
	}
	const stops = states.filter(([state]) => state === 'suspended')
		.map(([, , seconds]) => Math.round(seconds * rate / 128) * 128)
		.filter(frame => frame > 0 && frame < frames);
	const results = [];
	for (const requested of [[], stops, stops]) {
		const ctx = new OfflineAudioContext(2, frames, rate);
		for (const [index, [, at, size]] of queue.entries()) {
			const source = ctx.createBufferSource();
			source.buffer = ctx.createBuffer(2, size, rate);
			for (let c = 0; c < 2; c++) {
				const channel = source.buffer.getChannelData(c);
				for (let i = 0; i < size; i++) channel[i] = slabs[index][2 * i + c] / 32767;
			}
			source.connect(ctx.destination);
			source.start(at);
		}
		const reached = [];
		// Half a sample into the target block avoids rounding into the
		// previous one when Chrome floors suspend times to a render quantum.
		const pauses = requested.map(frame => ctx.suspend((frame + 0.5) / rate).then(() => {
			reached.push(Math.round(ctx.currentTime * rate));
			return ctx.resume();
		}));
		const [render] = await Promise.all([ctx.startRendering(), ...pauses]);
		const left = render.getChannelData(0), right = render.getChannelData(1);
		let different = 0, firstDifference = null;
		for (let i = 0; i < frames; i++) {
			if (Math.round(left[i] * 32767) === expected[2 * i] &&
				Math.round(right[i] * 32767) === expected[2 * i + 1]) continue;
			if (!different++) firstDifference = i;
		}
		results.push({ frames, requested, reached, different, firstDifference });
	}
	return results;
}
