// Installed by web_audio.mjs before the game loads, only in a fresh headless
// browser. Tap the two-channel graph at destination. Never request a device.
(() => {
	const Native = window.AudioContext;
	const connect = AudioNode.prototype.connect;
	const disconnect = AudioNode.prototype.disconnect;
	const send = MessagePort.prototype.postMessage;
	const data = window.audioProbe = {
		marks: {}, repeated: [], frames: [], errors: [], chunks: {}, pcm: [], states: [], queue: [],
		clockJumps: [], progress: [], clocks: [], callbacks: 0, clips: 0,
	};
	const queued = [];
	// Observe actual WebGL viewport changes on the game canvas only. The
	// loading page also uses a separate shader-compilation context.
	data.viewports = {};
	data.stationViews = {};
	const viewport = WebGL2RenderingContext.prototype.viewport;
	WebGL2RenderingContext.prototype.viewport = function (x, y, width, height) {
		if (this.canvas === window.canvas && window.dorbitGraphics) {
			const counts = dorbitGraphics.game === 'flying' ? data.viewports : data.stationViews;
			const size = width + 'x' + height;
			counts[size] = (counts[size] || 0) + 1;
		}
		return viewport.call(this, x, y, width, height);
	};
	function mark(label) {
		if (data.marks[label]) {
			data.repeated.push(label);
			return;
		}
		data.marks[label] = [performance.now(), window.mixContext?.currentTime || 0];
	}
	window.audioMark = mark;
	// No source, no game nodes, and a distinct silent destination. Count
	// render calls independently of both contexts' reported frame positions.
	async function referenceClock(rate) {
		const ref = new Native({ sampleRate: rate, sinkId: { type: 'none' } });
		if (ref.sinkId?.type !== 'none') {
			await ref.close();
			throw Error('Reference sink is not silent');
		}
		data.reference = [];
		const resume = event => {
			if (event.isTrusted && ref.state === 'suspended') ref.resume().catch(e => data.errors.push(String(e)));
		};
		window.addEventListener('keydown', resume, true);
		window.addEventListener('click', resume, true);
		function installClock() {
			class Clock extends AudioWorkletProcessor {
				process() {
					this.calls = (this.calls || 0) + 1;
					if (this.calls % 16 === 0) this.port.postMessage(this.calls);
					return true;
				}
			}
			registerProcessor('clock', Clock);
		}
		const url = URL.createObjectURL(new Blob(['(' + installClock + ')()'], { type: 'text/javascript' }));
		try {
			await ref.audioWorklet.addModule(url);
			const node = new AudioWorkletNode(ref, 'clock');
			node.port.onmessage = ({ data: calls }) =>
				data.reference.push([performance.now(), ref.currentTime, calls, ref.state]);
			connect.call(node, ref.destination);
		} finally {
			URL.revokeObjectURL(url);
		}
	}
	const playBuffer = AudioBufferSourceNode.prototype.start;
	AudioBufferSourceNode.prototype.start = function (at, ...args) {
		if (this.buffer && this.context === window.mixContext) {
			data.queue.push([this.context.currentTime, at, this.buffer.length]);
			// Snapshot each mixer slab before the browser renders it, independently
			// of the worklet clock, callback count or samples received downstream.
			const left = this.buffer.getChannelData(0);
			const right = this.buffer.getChannelData(1);
			const words = new Int16Array(left.length * 2);
			for (let i = 0; i < left.length; i++) {
				words[2 * i] = Math.round(Math.max(-1, Math.min(1, left[i])) * 32767);
				words[2 * i + 1] = Math.round(Math.max(-1, Math.min(1, right[i])) * 32767);
			}
			queued.push(words);
		}
		return playBuffer.call(this, at, ...args);
	};
	const request = HTMLCanvasElement.prototype.requestFullscreen;
	HTMLCanvasElement.prototype.requestFullscreen = function (...args) {
		data.fullscreen = { active: navigator.userActivation.isActive, focused: document.hasFocus() };
		const promise = request.apply(this, args);
		promise.catch(error => { data.fullscreen.refused = String(error); });
		return promise;
	};
	window.addEventListener('click', event => {
		if (event.isTrusted && event.target.closest('button.play')) mark('play');
	}, true);
	window.addEventListener('pointerdown', event => {
		if (event.isTrusted && window.pointerStart) mark('launch');
	}, true);
	window.addEventListener('keydown', event => {
		if (!event.isTrusted || event.key !== 'Enter' || !data.marks.play) return;
		mark('launch');
		if (window.launchLoad) requestAnimationFrame(() => {
			const until = performance.now() + window.launchLoad;
			mark('pressure');
			while (performance.now() < until) { /* simulate first-draw contention */ }
		});
	}, true);

	// Observe the actual worklet queue and refill granularity, including silent
	// chunks. A scheduling gap on a continuous score exhausts this same queue.
	MessagePort.prototype.postMessage = function (message, ...args) {
		if (message?.cmd === 'start_nothreads') data.capacity = message.data[0].length;
		if (message?.cmd === 'chunk') {
			const n = message.data.length;
			data.chunks[n] = (data.chunks[n] || 0) + 1;
		}
		return send.call(this, message, ...args);
	};

	function installMeter() {
		class Meter extends AudioWorkletProcessor {
			constructor() {
				super();
				this.samples = new Int16Array(16384);
				this.offset = 0;
				this.jumps = [];
				this.calls = 0;
				this.clips = 0;
				this.witness = { samples: 0, errors: 0 };
			}
			process([input, order]) {
				if (order) {
					for (let i = 0; i < 128; i++) {
						const sample = (this.witness.samples++ % 32749 + 1) / 32768;
						if (order[0]?.[i] !== sample) this.witness.errors++;
					}
				}
				if (this.next !== undefined && this.next !== currentFrame) {
					this.jumps.push([this.next, currentFrame]);
				}
				this.next = currentFrame + 128;
				this.calls++;
				if (this.calls % 16 === 0) this.port.postMessage(this.calls);
				if (!this.offset) this.start = currentFrame;
				for (let i = 0; i < 128; i++) {
					for (let c = 0; c < 2; c++) {
						const sample = input[c]?.[i] || 0;
						if (Math.abs(sample) >= 1) this.clips++;
						this.samples[this.offset++] = Math.round(Math.max(-1, Math.min(1, sample)) * 32767);
					}
				}
				if (this.offset === this.samples.length) {
					this.port.postMessage([this.start, this.samples, this.jumps, this.calls, this.clips,
						order ? this.witness : null]);
					this.jumps = [];
					this.offset = 0;
				}
				return true;
			}
		}
		registerProcessor('output-meter', Meter);
	}
	class Silent extends Native {
		resume() {
			if (window.rejectResume) {
				mark('denied');
				return Promise.reject(new DOMException('Test refusal', 'NotAllowedError'));
			}
			return super.resume();
		}
		constructor(options) {
			super({ ...options, ...(window.rate44 ? { sampleRate: 44100 } : {}), sinkId: { type: 'none' } });
			if (this.sinkId?.type !== 'none') {
				this.close();
				throw Error('Expected a sink with no device');
			}
			window.mixContext = this;
			data.rate = this.sampleRate;
			if (window.pairedClock) referenceClock(data.rate).catch(error => data.errors.push(String(error)));
			const track = () => data.clocks.push([performance.now(), this.currentTime, this.state, data.callbacks]);
			const ticker = setInterval(track, 100);
			this.sources = new Set();
			this.addEventListener('statechange', () => {
				track();
				if (this.state === 'closed') clearInterval(ticker);
				data.states.push([this.state, performance.now(), this.currentTime]);
				if (!data.marks[this.state]) mark(this.state);
			});
			const module = new Blob(['(' + installMeter + ')()'], { type: 'text/javascript' });
			const url = URL.createObjectURL(module);
			this.audioWorklet.addModule(url).then(() => {
				const witness = window.muteWitness && this.state === 'suspended' && !this.currentTime;
				const meter = this.meter = new AudioWorkletNode(this, 'output-meter', { numberOfInputs: witness ? 2 : 1 });
				if (witness) {
					// Prime-length ramp on a private meter input only. Never connect
					// it to the game, the tap's PCM channel or an output device.
					const source = this.createBufferSource();
					source.buffer = this.createBuffer(1, 32749, this.sampleRate);
					const samples = source.buffer.getChannelData(0);
					for (let i = 0; i < samples.length; i++) samples[i] = (i + 1) / 32768;
					source.loop = true;
					connect.call(source, meter, 0, 1);
					playBuffer.call(source, 0);
				}
				meter.port.onmessage = ({ data: message }) => {
					if (typeof message === 'number') {
						data.callbacks = message;
						data.progress.push([performance.now(), this.currentTime, message]);
						return;
					}
					const [frame, samples, jumps, calls, clips, order] = message;
					if (order) data.witness = order;
					data.clockJumps.push(...jumps);
					data.clips = clips;
					data.pcm.push([frame, samples, calls]);
				};
				for (const source of this.sources) connect.call(source, meter);
				// The meter writes nothing into its own output.
				connect.call(meter, this.destination);
			}).catch(error => data.errors.push(String(error))).finally(() => URL.revokeObjectURL(url));
		}
	}
	const encode = words => btoa(String.fromCharCode(...new Uint8Array(words.buffer)));
	window.readAudio = (start, end) => data.pcm.slice(start, end).map(([frame, samples, calls]) =>
		[frame, encode(samples), calls]);
	window.readQueued = (start, end) => queued.slice(start, end).map(encode);
	window.AudioContext = window.webkitAudioContext = Silent;
	AudioNode.prototype.disconnect = function (...args) {
		const ctx = this.context;
		const result = disconnect.apply(this, args);
		if (ctx instanceof Silent && (!args.length || args[0] === ctx.destination) && ctx.sources.delete(this)) {
			if (args.length && ctx.meter) disconnect.call(this, ctx.meter);
		}
		return result;
	};
	AudioNode.prototype.connect = function (destination, ...args) {
		const ctx = this.context;
		if (destination === ctx.destination && ctx instanceof Silent && !ctx.sources.has(this)) {
			ctx.sources.add(this);
			if (ctx.meter) connect.call(this, ctx.meter);
		}
		return connect.call(this, destination, ...args);
	};

	// Independently hold animation callbacks or occupy the main thread.
	// Leave every WebGL draw and the worklet clock alone in both cases.
	const raf = window.requestAnimationFrame.bind(window);
	window.requestAnimationFrame = callback => {
		const start = performance.now();
		function due(t) {
			if (window.slowFrames && t - start < 198) raf(due);
			else callback(t);
		}
		return raf(due);
	};
	let last = performance.now();
	function sample() {
		const now = performance.now();
		data.frames.push([now, now - last]);
		last = now;
		if (window.busyMillis) {
			while (performance.now() - now < window.busyMillis) { /* deliberate test load */ }
		}
		requestAnimationFrame(sample);
	}
	raf(sample);
})();
