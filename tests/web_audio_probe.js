// Installed by web_audio.mjs before the game loads, only in a fresh headless
// browser. Tap the two-channel graph at destination. Never request a device.
(() => {
	const Native = window.AudioContext;
	const connect = AudioNode.prototype.connect;
	const send = MessagePort.prototype.postMessage;
	const data = window.audioProbe = { marks: {}, frames: [], errors: [], chunks: {}, pcm: [] };
	function mark(label) {
		data.marks[label] = [performance.now(), window.mixContext?.currentTime || 0];
	}
	window.audioMark = mark;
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
	window.addEventListener('keydown', event => {
		if (event.isTrusted && event.key === 'Enter' && data.marks.play) mark('launch');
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
			}
			process([input]) {
				if (!this.offset) this.start = currentFrame;
				for (let i = 0; i < 128; i++) {
					for (let c = 0; c < 2; c++) {
						const sample = input[c]?.[i] || 0;
						this.samples[this.offset++] = Math.round(Math.max(-1, Math.min(1, sample)) * 32767);
					}
				}
				if (this.offset === this.samples.length) {
					this.port.postMessage([this.start, this.samples]);
					this.offset = 0;
				}
				return true;
			}
		}
		registerProcessor('output-meter', Meter);
	}
	class Silent extends Native {
		constructor(options) {
			super({ ...options, sinkId: { type: 'none' } });
			if (this.sinkId?.type !== 'none') {
				this.close();
				throw Error('Expected a sink with no device');
			}
			window.mixContext = this;
			data.rate = this.sampleRate;
			this.sources = new Set();
			this.addEventListener('statechange', () => mark(this.state));
			const module = new Blob(['(' + installMeter + ')()'], { type: 'text/javascript' });
			const url = URL.createObjectURL(module);
			this.audioWorklet.addModule(url).then(() => {
				const meter = this.meter = new AudioWorkletNode(this, 'output-meter');
				meter.port.onmessage = ({ data: [frame, samples] }) => {
					data.pcm.push([frame, btoa(String.fromCharCode(...new Uint8Array(samples.buffer)))]);
				};
				for (const source of this.sources) connect.call(source, meter);
				// The meter writes nothing into its own output.
				connect.call(meter, this.destination);
			}).catch(error => data.errors.push(String(error))).finally(() => URL.revokeObjectURL(url));
		}
	}
	window.AudioContext = window.webkitAudioContext = Silent;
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
