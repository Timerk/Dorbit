export function quantumFrame(seconds, rate) {
	return Math.round(seconds * rate / 128) * 128;
}

// Freeze the packet range with the meter's ordering witness. New packets
// keep arriving while the DevTools pipe transfers the earlier batches.
export async function* readPackets(count, read) {
	for (let n = 0; n < count; n += 32) {
		yield* await read(n, Math.min(n + 32, count));
	}
}

export function checkTimeline(data, phases, check) {
	const { marks, repeated = [] } = data;
	const order = ['play'];
	if (marks.retry || marks.denied) order.push('denied', 'retry');
	if (marks.unmute) order.push('unmute');
	order.push('launch', 'flight', ...phases, 'end');
	check(!repeated.some(label => order.includes(label)), 'Overwritten timeline marker');
	let previous = [-Infinity, -Infinity];
	for (const label of order) {
		const mark = marks[label];
		check(mark?.length === 2 && mark.every(Number.isFinite) &&
			mark[0] >= previous[0] && mark[1] >= previous[1], 'Invalid chronology at ' + label);
		if (mark) previous = mark;
	}
}

// Markers are [wall milliseconds, AudioContext seconds]. Assign each complete
// render quantum once. Keep a second uninterrupted pass for boundary-spanning gaps.
export function measureOutput(data, pcm, phases) {
	const { marks, rate } = data;
	const samples = new Int16Array(pcm.buffer, pcm.byteOffset, pcm.length / 2);
	const active = new Uint8Array(Math.floor(samples.length / 256));
	let first = -1;
	for (let i = 0; i < samples.length; i++) {
		if (!samples[i]) continue;
		if (first < 0) first = i;
		active[Math.floor(i / 256)] = 1;
	}
	data.onset = first < 0 ? null : Math.floor(first / 2) / rate;
	data.onsetMs = first < 0 ? null : (data.onset - marks.play[1]) * 1000;
	const attempt = marks.unmute || marks.retry || marks.play;
	if (data.onset !== null && marks.running && data.before[0] === 'suspended') {
		data.wallOnsetMs = marks.running[0] - attempt[0] + (data.onset - marks.running[1]) * 1000;
	}
	const quantum = 128 / rate;
	function span([start, a], [end, b]) {
		const from = Math.round(a / quantum);
		const to = Math.round(b / quantum);
		let silent = 0, longest = 0, run = 0;
		const gaps = [];
		for (let q = from; q < to; q++) {
			if (active[q]) {
				run = 0;
				continue;
			}
			if (!run) gaps.push({ time: q * quantum, quanta: 0 });
			gaps.at(-1).quanta++;
			longest = Math.max(longest, ++run);
			silent++;
		}
		const frames = data.frames.filter(([t]) => t >= start && t < end).map(row => row[1]).sort((x, y) => x - y);
		return {
			quanta: to - from, silent, percent: to > from ? 100 * silent / (to - from) : null,
			silentMs: silent * quantum * 1000, longestMs: longest * quantum * 1000,
			wallMs: end - start, graphMs: (b - a) * 1000, lagMs: end - start - (b - a) * 1000,
			frameMs: [0.5, 0.95, 1].map(q => frames[Math.floor((frames.length - 1) * q)]), gaps,
		};
	}
	// Report the complete Play window separately so the startup latency and
	// any pre-Play leakage are visible without calling initial silence a dropout.
	data.startup = span(marks.play, marks.launch);
	const audible = Math.max(attempt[1], Math.floor(Math.max(first, 0) / 256) * quantum);
	const begin = audible >= marks.launch[1] ? marks.launch :
		[Math.min(marks.launch[0], attempt[0] + (audible - attempt[1]) * 1000), audible];
	data.activation = { waitMs: attempt[0] - marks.play[0], graphMs: data.onset === null ? null :
		(data.onset - attempt[1]) * 1000, wallMs: data.wallOnsetMs };
	data.total = span(begin, marks.end);
	data.windows = { station: span(begin, marks.launch) };
	const sequence = ['launch', ...phases];
	for (const [index, phase] of sequence.entries()) {
		const end = marks[sequence[index + 1] || 'end'];
		data.windows[phase] = span(marks[phase], end);
		// If Enter is also the first successful activation, retain the raw
		// launch and account for its initial silence as activation latency.
		if (phase === 'launch' && marks.retry && audible > marks.launch[1]) {
			data.rawLaunch = data.windows.launch;
			const start = [attempt[0] + (audible - attempt[1]) * 1000, audible];
			data.windows.launch = span(start, end);
			data.total = span(start, marks.end);
		}
	}
	data.runningLagMs = data.total.lagMs - (data.windows.held?.lagMs || 0);
}

// Compare the entire recorded interval to the exact stereo PCM submitted to
// Web Audio. Never align by searching, discarding a prefix or shifting a block.
export function auditDelivery(data, pcm, expected) {
	const frames = pcm.length / 4;
	const n = data.deliveries.length;
	const sequence = n > 0 && data.calls.length === n && data.calls.every((v, i) => v === (i + 1) * 64)
		&& data.firstFrame + data.calls.at(-1) * 128 >= frames;
	const stale = data.deliveries.filter((v, i) => v !== data.firstFrame + i * 8192).length;
	const exactClock = !stale && !data.clockJumps.length;
	const proof = { sequence, stale, exactClock, frames: frames - data.firstFrame, different: 0, firstDifference: null };
	if (expected && expected.length === pcm.length) {
		for (let i = data.firstFrame * 4; i < pcm.length; i += 4) {
			if (pcm.readUInt32LE(i) === expected.readUInt32LE(i)) continue;
			if (!proof.different) proof.firstDifference = i / 4;
			proof.different++;
		}
	}
	// A muted graph needs a separately routed, sample-checked ordering witness.
	const witness = data.witness;
	proof.ordered = !!witness && witness.errors === 0 && witness.samples >= frames &&
		witness.samples === data.calls.at(-1) * 128 && data.firstFrame === 0;
	proof.verified = !!expected && expected.length === pcm.length && proof.frames > 0 &&
		sequence && !proof.different && (expected.some(v => v !== 0) || proof.ordered);
	proof.clock = exactClock ? 'consecutive' : proof.verified ? 'stale timestamp, PCM verified' : 'unverified';
	return proof;
}
