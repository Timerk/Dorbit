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
	data.onset = first < 0 ? null : first / (rate * 2);
	data.onsetMs = first < 0 ? null : (data.onset - marks.play[1]) * 1000;
	const attempt = marks.retry || marks.play;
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
	const audible = Math.max(marks.play[1], Math.floor(Math.max(first, 0) / 256) * quantum);
	const begin = [attempt[0] + (audible - attempt[1]) * 1000, audible];
	data.total = span(begin, marks.end);
	data.windows = { station: span(begin, marks.launch) };
	const sequence = ['launch', ...phases];
	for (const [index, phase] of sequence.entries()) {
		data.windows[phase] = span(marks[phase], marks[sequence[index + 1] || 'end']);
	}
}
