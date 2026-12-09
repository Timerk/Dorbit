"""The page shell's shader hook must rewrite only Godot 4.7.2's default scene
colour variant and pass every variant Godot draws through byte for byte.

Fixtures follow ShaderGLES3::_build_variant_code and scene.glsl at 4.7.2; one
header captured from the browser build pins the model to the real output. The
test runs the hook exactly as shipped in web/shell.html with Node.js.

The page's background shader compile (its shader-prelink script) must hand
WebGL exactly the programs tools/web_shaders.mjs recorded, never wait for a
compile or link, and spread its work over animation frames.

The recorder must give up, with every wait bounded, when the browser fails,
and leave no record behind, because the page works without one.
"""

import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]

# scene.glsl [specializations], in declaration order (the order of the defines).
SPECIALIZATIONS = [
    "DISABLE_LIGHTMAP", "DISABLE_LIGHT_DIRECTIONAL", "DISABLE_LIGHT_OMNI", "DISABLE_LIGHT_SPOT",
    "DISABLE_LIGHT_AREA", "DISABLE_REFLECTION_PROBE", "DISABLE_FOG", "USE_DEPTH_FOG", "USE_SUN_SCATTER",
    "USE_RADIANCE_MAP", "USE_LIGHTMAP", "USE_SH_LIGHTMAP", "USE_LIGHTMAP_CAPTURE", "USE_MULTIVIEW",
    "RENDER_SHADOWS", "RENDER_SHADOWS_LINEAR", "SHADOW_MODE_PCF_5", "SHADOW_MODE_PCF_13", "LIGHT_USE_PSSM2",
    "LIGHT_USE_PSSM4", "LIGHT_USE_PSSM_BLEND", "BASE_PASS", "USE_ADDITIVE_LIGHTING", "APPLY_TONEMAPPING",
    "ADDITIVE_OMNI", "ADDITIVE_SPOT", "RENDER_MATERIAL", "SECOND_REFLECTION_PROBE", "LIGHTMAP_BICUBIC_FILTER",
    "RENDER_MOTION_VECTORS",
]
DEFAULT = {"DISABLE_REFLECTION_PROBE", "USE_RADIANCE_MAP", "BASE_PASS", "APPLY_TONEMAPPING"}
UNLIT = ["DISABLE_LIGHTMAP", "DISABLE_LIGHT_DIRECTIONAL", "DISABLE_LIGHT_OMNI", "DISABLE_LIGHT_SPOT",
         "DISABLE_LIGHT_AREA", "DISABLE_FOG"]
MODES = {
    "color": "",
    "color_instancing": "\n#define USE_INSTANCING",
    "depth": "#define MODE_RENDER_DEPTH",
    "depth_instancing": "#define MODE_RENDER_DEPTH \n#define USE_INSTANCING",
}
GENERAL = ("#define MAX_GLOBAL_SHADER_UNIFORMS 256\n\n#define MAX_LIGHT_DATA_STRUCTS 32\n\n"
           "#define MAX_DIRECTIONAL_LIGHT_DATA_STRUCTS 8\n\n#define MAX_FORWARD_LIGHTS 8u\n\n#define MAX_ROUGHNESS_LOD 7.0\n")
MATERIAL = ["#define DO_SIDE_CHECK\n", "#define DIFFUSE_BURLEY\n", "#define SPECULAR_SCHLICK_GGX\n", "#define UV_USED\n"]
# One template line from each stage of 4.7.2's scene.glsl.
TEMPLATE = {
    "vertex": "#endif // !defined(DISABLE_LIGHT_OMNI) || !defined(DISABLE_LIGHT_SPOT) || (!defined(DISABLE_LIGHT_AREA) || "
              "defined(ADDITIVE_OMNI) || defined(ADDITIVE_SPOT) && defined(USE_ADDITIVE_LIGHTING))",
    "fragment": "// implementation of area lights with Linearly Transformed Cosines (LTC): https://eheitzresearch.wordpress.com/415-2/",
}
# The fragment header of a default colour-instancing variant, captured from the browser build.
CAPTURED = (
    "#version 300 es\n#define DISABLE_REFLECTION_PROBE\n#define USE_RADIANCE_MAP\n#define BASE_PASS\n#define APPLY_TONEMAPPING\n"
    "#define MATERIAL_UNIFORMS_USED\n#define VERTEX_CODE_USED\n#define FRAGMENT_CODE_USED\n\n#define MAX_GLOBAL_SHADER_UNIFORMS 256\n\n"
    "#define MAX_LIGHT_DATA_STRUCTS 32\n\n#define MAX_DIRECTIONAL_LIGHT_DATA_STRUCTS 8\n\n#define MAX_FORWARD_LIGHTS 8u\n\n"
    "#define MAX_ROUGHNESS_LOD 7.0\n\n#define USE_INSTANCING\n#define DO_SIDE_CHECK\n#define DIFFUSE_BURLEY\n"
    "#define SPECULAR_SCHLICK_GGX\n#define UV_USED\n\n#define samplerExternalOES sampler2D\n#ifdef USE_MULTIVIEW\n"
    "#if defined(GL_OVR_multiview2)\n#extension GL_OVR_multiview2 : require\n#elif defined(GL_OVR_multiview)\n"
    "#extension GL_OVR_multiview : require\n#endif\n#define ViewIndex gl_ViewID_OVR\n#define MAX_VIEWS 2\n#else\n"
    "#define ViewIndex uint(0)\n#define MAX_VIEWS 1\n#endif\n"
)


def variant(stage: str, specializations: set[str], mode: str = "color", custom: list[str] = MATERIAL,
            half_float: bool = False, template: bool = True) -> str:
    """A scene shader stage as ShaderGLES3::_build_variant_code writes it."""
    unknown = specializations - set(SPECIALIZATIONS)
    assert not unknown, unknown
    text = "#version 300 es\n" + ("#define USE_HALF2FLOAT\n" if half_float else "")
    text += "".join(f"#define {name}\n" for name in SPECIALIZATIONS if name in specializations)
    text += "#define MATERIAL_UNIFORMS_USED\n#define VERTEX_CODE_USED\n#define FRAGMENT_CODE_USED\n\n"
    text += GENERAL + MODES[mode] + "\n" + "".join(custom) + "\n"
    text += "#define samplerExternalOES sampler2D\n#ifdef USE_MULTIVIEW\n#if defined(GL_OVR_multiview2)\n"
    text += "#extension GL_OVR_multiview2 : require\n#elif defined(GL_OVR_multiview)\n#extension GL_OVR_multiview : require\n#endif\n"
    text += "layout(num_views=2) in;\n" if stage == "vertex" else ""
    text += "#define ViewIndex gl_ViewID_OVR\n#define MAX_VIEWS 2\n#else\n#define ViewIndex uint(0)\n#define MAX_VIEWS 1\n#endif\n"
    text += "precision highp float;\nprecision highp int;\n\n#if !defined(DISABLE_LIGHT_AREA)\nuniform uint area_light_count;\n#endif\n"
    text += (TEMPLATE[stage] + "\n" if template else "") + "void main() {}\n"
    return text


def run_hook(sources: list) -> list:
    """Pass sources through web/shell.html's hook and return what reaches WebGL."""
    node = shutil.which("node")
    if node is None:
        raise AssertionError("Node.js is required to run the page shell's shader hook")
    shell = (ROOT / "web/shell.html").read_text(encoding="utf-8")
    hook = re.search(r'<script id="shader-variant-hook">\n(.*?)</script>', shell, re.S)
    assert hook, "web/shell.html has no shader-variant-hook script"
    harness = """
const fs = require('fs');
const input = JSON.parse(fs.readFileSync(0, 'utf8'));
function Context() {}
Context.prototype.shaderSource = function (shader, source) { this.received = source; };
new Function('window', input.hook)({ WebGL2RenderingContext: Context });
const gl = new Context();
process.stdout.write(JSON.stringify(input.sources.map(function (source) {
	gl.shaderSource(null, source);
	return gl.received;
})));
"""
    result = subprocess.run([node, "-e", harness], input=json.dumps({"hook": hook.group(1), "sources": sources}),
                            capture_output=True, text=True, encoding="utf-8", check=True)
    return json.loads(result.stdout)


def script(name: str) -> str:
    shell = (ROOT / "web/shell.html").read_text(encoding="utf-8")
    found = re.search(r'<script id="%s">\n(.*?)</script>' % name, shell, re.S)
    assert found, f"web/shell.html has no {name} script"
    return found.group(1)


# Runs the shipped prelink script, then the hook as the page does, against a
# fake WebGL 2 context whose links finish after a number of status polls.
PRELINK_HARNESS = r"""
const fs = require('fs');
const zlib = require('zlib');
const { pathToFileURL } = require('url');
const input = JSON.parse(fs.readFileSync(0, 'utf8'));
(async () => {
	const { encode } = await import(pathToFileURL(input.tool).href);
	const log = { sources: [], violations: [], perFrame: [], donePerFrame: [], maxInFlight: 0, changes: [], fetched: 0, programs: [], lost: false,
		frames: 0, aborted: null, framesLeft: 0, sourcesAtCancel: null };
	let now = 0;
	function Context() { this.enabled = []; this.lost = false; this.canvas = { id: 'probe' }; }
	const P = Context.prototype;
	Object.assign(P, { VERTEX_SHADER: 0x8B31, FRAGMENT_SHADER: 0x8B30, LINK_STATUS: 0x8B82, INTERLEAVED_ATTRIBS: 0x8C8C });
	P.getSupportedExtensions = function () { return input.supported; };
	P.getExtension = function (name) {
		if (input.supported.indexOf(name) === -1) return null;
		if (name === 'WEBGL_lose_context') return { loseContext: () => { this.lost = true; log.lost = true; } };
		if (this.enabled.indexOf(name) === -1) this.enabled.push(name);
		return {};
	};
	P.createShader = function (type) { return { type: type }; };
	P.shaderSource = function (shader, source) { shader.source = source; log.sources.push(source); now += input.submitCost; };
	P.compileShader = function () {};
	P.getShaderParameter = function () { log.violations.push('waited for a compile'); return true; };
	P.createProgram = function () { const p = { shaders: [], polls: 0, checked: false, deleted: false, tf: null }; log.programs.push(p); return p; };
	P.attachShader = function (program, shader) { program.shaders.push(shader); };
	P.transformFeedbackVaryings = function (program, names) { program.tf = names; };
	let inFlight = 0;
	P.linkProgram = function (program) { program.linked = true; log.maxInFlight = Math.max(log.maxInFlight, ++inFlight); };
	let polls = 0;
	P.getProgramParameter = function (program, name) {
		now += input.pollCost;
		if (input.throwAfterPolls !== null && ++polls > input.throwAfterPolls) throw new Error('GPU process gone');
		if (name === 0x91B1) return ++program.polls > input.completionPolls;
		if (name === this.LINK_STATUS) {
			if (program.polls <= input.completionPolls) log.violations.push('waited for a link');
			program.checked = true;
			inFlight--;
			return true;
		}
		throw new Error('unexpected parameter ' + name);
	};
	P.deleteShader = function () {};
	P.deleteProgram = function (program) { program.deleted = true; };
	P.isContextLost = function () { return this.lost; };
	const queue = [];
	let frameIds = 0;
	let context = null;
	const window = {
		WebGL2RenderingContext: Context,
		DecompressionStream: DecompressionStream,
		AbortController: AbortController,
		requestAnimationFrame: function (callback) { queue.push({ id: ++frameIds, callback: callback }); return frameIds; },
		cancelAnimationFrame: function (id) { const i = queue.findIndex((entry) => entry.id === id); if (i !== -1) queue.splice(i, 1); },
		document: { createElement: function () { return { getContext: function () { return input.webgl ? (context = new Context()) : null; } }; } },
	};
	const record = zlib.gzipSync(JSON.stringify(input.record || encode(input.programs)));
	let signal = null;
	const fetchStub = function (url, options) {
		log.fetched++;
		log.url = url;
		signal = options && options.signal;
		if (input.hang) {
			// A download that never finishes unless the page abandons it.
			return new Promise((resolve, reject) => { if (signal) signal.addEventListener('abort', () => reject(new Error('aborted'))); });
		}
		return Promise.resolve({ ok: input.status === 200, status: input.status, arrayBuffer: () => Promise.resolve(record.buffer.slice(record.byteOffset, record.byteOffset + record.length)) });
	};
	const quiet = { warn: function () {}, log: function () {} };
	new Function('window', 'fetch', 'performance', 'console', input.prelink)(window, fetchStub, { now: () => now }, quiet);
	new Function('window', input.hook)(window);
	const shaders = window.dorbitShaders;
	shaders.onchange = function (state) { log.changes.push([state.done, state.total, state.settled]); };
	shaders.start('index.shaders.bin');
	if (input.cancelAfterFrames === 0) {
		log.sourcesAtCancel = log.sources.length;
		shaders.cancel('timed out');
	}
	const settle = () => new Promise((resolve) => setImmediate(resolve));
	// Fetching and decompressing the record takes a varying number of turns.
	const deadline = Date.now() + 10000;
	while (!shaders.settled && queue.length === 0 && Date.now() < deadline) {
		await new Promise((resolve) => setTimeout(resolve, 1));
	}
	for (let frame = 0; queue.length !== 0 && frame < 1000; frame++) {
		if (input.cancelAfterFrames !== null && frame === input.cancelAfterFrames && frame > 0) {
			log.sourcesAtCancel = log.sources.length;
			shaders.cancel('timed out');
			continue;
		}
		const before = log.sources.length;
		const finished = window.dorbitShaders.done;
		log.frames++;
		queue.shift().callback();
		log.perFrame.push((log.sources.length - before) / 2);
		log.donePerFrame.push(window.dorbitShaders.done - finished);
		for (let i = 0; i < 5; i++) await settle();
	}
	log.framesLeft = queue.length;
	log.aborted = signal ? signal.aborted : null;
	log.state = { settled: shaders.settled, done: shaders.done, total: shaders.total, reason: shaders.reason, extensions: shaders.extensions };
	log.enabled = context ? context.enabled.slice().sort() : [];
	log.programs = log.programs.map((p) => ({ sources: p.shaders.map((s) => s.source), checked: p.checked, deleted: p.deleted, tf: p.tf }));
	process.stdout.write(JSON.stringify(log));
})().catch((err) => { console.error(err.stack); process.exit(1); });
"""
FAST_EXTENSIONS = ["KHR_parallel_shader_compile", "WEBGL_lose_context", "OVR_multiview2", "EXT_color_buffer_float",
                   "WEBGL_multi_draw", "WEBGL_debug_renderer_info", "EXT_texture_mirror_clamp_to_edge", "WEBGL_clip_cull_distance"]


def run_prelink(programs: list, supported: list = FAST_EXTENSIONS, status: int = 200, completion_polls: int = 2,
                submit_cost: float = 0.0, poll_cost: float = 0.0, webgl: bool = True, record: dict | None = None,
                hang: bool = False, cancel_after_frames: int | None = None, throw_after_polls: int | None = None) -> dict:
    node = shutil.which("node")
    if node is None:
        raise AssertionError("Node.js is required to run the page shell's background shader compile")
    data = {"prelink": script("shader-prelink"), "hook": script("shader-variant-hook"), "programs": programs,
            "supported": supported, "status": status, "completionPolls": completion_polls, "submitCost": submit_cost, "pollCost": poll_cost,
            "webgl": webgl, "tool": str(ROOT / "tools/web_shaders.mjs"), "record": record, "hang": hang,
            "cancelAfterFrames": cancel_after_frames, "throwAfterPolls": throw_after_polls}
    result = subprocess.run([node, "-e", PRELINK_HARNESS], input=json.dumps(data), capture_output=True, text=True,
                            encoding="utf-8")
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def unlit(source: str) -> str:
    version = "#version 300 es\n"
    return version + "".join(f"#define {name}\n" for name in UNLIT) + source[len(version):]


class ShaderHookTest(unittest.TestCase):
    maxDiff = None

    def test_fixtures_match_captured_output(self):
        header = variant("fragment", DEFAULT, "color_instancing")
        self.assertEqual(header[:len(CAPTURED)], CAPTURED)

    def test_default_colour_variants_compile_unlit(self):
        cases = [
            ("color", {}), ("color_instancing", {}), ("color", {"half_float": True}),
            ("color", {"custom": MATERIAL + ["#define MODE_UNSHADED\n"]}),
        ]
        for mode, options in cases:
            for stage in ("vertex", "fragment"):
                with self.subTest(mode=mode, stage=stage, **{k: str(v) for k, v in options.items()}):
                    source = variant(stage, DEFAULT, mode, **options)
                    self.assertEqual(run_hook([source]), [unlit(source)])

    def test_drawn_and_unmatched_variants_pass_unchanged(self):
        lit = DEFAULT | {"DISABLE_LIGHTMAP", "DISABLE_LIGHT_SPOT", "DISABLE_LIGHT_AREA", "DISABLE_FOG"}
        shadow = {"DISABLE_LIGHTMAP", "DISABLE_LIGHT_DIRECTIONAL", "DISABLE_LIGHT_OMNI", "DISABLE_LIGHT_AREA",
                  "DISABLE_LIGHT_SPOT", "DISABLE_FOG", "RENDER_SHADOWS", "USE_RADIANCE_MAP", "DISABLE_REFLECTION_PROBE"}
        motion = {"DISABLE_FOG", "DISABLE_LIGHT_DIRECTIONAL", "DISABLE_LIGHTMAP", "DISABLE_LIGHT_OMNI",
                  "DISABLE_LIGHT_SPOT", "RENDER_MOTION_VECTORS"} | DEFAULT
        cases = {
            "drawn colour with lights": (lit, "color", {}),
            "drawn colour, instanced": (lit, "color_instancing", {}),
            "additive shadowed light": (lit | {"SHADOW_MODE_PCF_5", "LIGHT_USE_PSSM4", "USE_ADDITIVE_LIGHTING"}, "color", {}),
            "area-lit colour": (DEFAULT | {"DISABLE_LIGHTMAP", "DISABLE_FOG"}, "color", {}),
            "area-lit colour without directional light": (DEFAULT | {"DISABLE_LIGHT_DIRECTIONAL"}, "color", {}),
            "area-lit colour with sun scatter": (DEFAULT | {"USE_SUN_SCATTER"}, "color", {}),
            "area-lit colour with a lightmap": (DEFAULT | {"USE_LIGHTMAP", "USE_SH_LIGHTMAP"}, "color", {}),
            "area-lit colour with a second probe": (DEFAULT - {"DISABLE_REFLECTION_PROBE"} | {"SECOND_REFLECTION_PROBE"}, "color", {}),
            "default depth": (DEFAULT, "depth", {}),
            "default depth, instanced": (DEFAULT, "depth_instancing", {}),
            "drawn depth": (shadow - {"RENDER_SHADOWS"}, "depth", {}),
            "shadow": (shadow, "depth", {}),
            "motion vectors": (motion, "color", {}),
            "valued area define": (DEFAULT, "color", {"custom": MATERIAL + ["#define DISABLE_LIGHT_AREA 1\n"]}),
            "valued fog define": (DEFAULT, "color", {"custom": MATERIAL + ["#define DISABLE_FOG 1\n"]}),
            "another engine's scene shader": (DEFAULT, "color", {"template": False}),
        }
        for name, (specializations, mode, options) in cases.items():
            sources = [variant(stage, specializations, mode, **options) for stage in ("vertex", "fragment")]
            with self.subTest(name):
                self.assertEqual(run_hook(sources), sources)

    def test_other_shaders_pass_unchanged(self):
        canvas = "#version 300 es\n#define DISABLE_LIGHTING\n#define USE_NINEPATCH\n\n#define MAX_LIGHTS 256\nvoid main() {}\n"
        sky = "#version 300 es\n#define USE_INVERTED_Y\n#define APPLY_TONEMAPPING\n#define SKY_CODE_USED\n\nvoid main() {}\n"
        self.assertEqual(run_hook([canvas, sky, ""]), [canvas, sky, ""])


class ShaderPrelinkTest(unittest.TestCase):
    maxDiff = None

    def programs(self, count: int = 3) -> list:
        # Recorded sources are what reached WebGL, already past the hook.
        result = [{"vs": unlit(variant("vertex", DEFAULT)), "fs": unlit(variant("fragment", DEFAULT)), "tf": None},
                  {"vs": variant("vertex", DEFAULT, "depth"), "fs": variant("fragment", DEFAULT, "depth"), "tf": None},
                  {"vs": "#version 300 es\nvoid main() {}\n\n", "fs": "#version 300 es\n", "tf": ["out_color", "out_velocity"]}]
        for index in range(len(result), count):
            result.append({"vs": f"#version 300 es\n#define PROGRAM {index}\nvoid main() {{}}\n", "fs": "#version 300 es\nvoid main() {}\n", "tf": None})
        return result[:count]

    def test_compiles_the_recorded_programs_without_waiting(self):
        programs = self.programs()
        log = run_prelink(programs)
        self.assertEqual(log["url"], "index.shaders.bin")
        self.assertEqual(log["violations"], [])
        self.assertEqual([p["sources"] for p in log["programs"]], [[p["vs"], p["fs"]] for p in programs])
        self.assertEqual([p["tf"] for p in log["programs"]], [p["tf"] for p in programs])
        self.assertTrue(all(p["checked"] and p["deleted"] for p in log["programs"]), "every link is read once done, then freed")
        self.assertEqual({k: log["state"][k] for k in ("settled", "done", "total", "reason")},
                         {"settled": True, "done": 3, "total": 3, "reason": "compiled"})
        self.assertTrue(log["lost"], "the background context is released")
        counts = [change[0] for change in log["changes"]]
        self.assertEqual(counts, sorted(counts))
        self.assertEqual(log["changes"][-1], [3, 3, True])

    def test_spreads_submissions_over_frames(self):
        # Each source costs 5 ms to hand over, so a frame fits about two programs.
        log = run_prelink(self.programs(20), submit_cost=5.0, completion_polls=0)
        self.assertEqual(log["state"]["done"], 20)
        self.assertLessEqual(max(log["perFrame"]), 2)
        self.assertGreaterEqual(len([n for n in log["perFrame"] if n > 0]), 10)

    def test_spreads_finished_links_over_frames(self):
        # Every status query costs 3 ms, and all twenty links finish at once.
        log = run_prelink(self.programs(20), poll_cost=3.0, completion_polls=0)
        self.assertEqual(log["state"]["done"], 20)
        self.assertLessEqual(max(log["donePerFrame"]), 2)
        self.assertGreaterEqual(len([n for n in log["donePerFrame"] if n > 0]), 10)

    def test_limits_links_in_flight(self):
        log = run_prelink(self.programs(40), completion_polls=3)
        self.assertEqual(log["state"]["done"], 40)
        self.assertEqual(log["maxInFlight"], 16)

    def test_settles_without_parallel_compilation(self):
        log = run_prelink(self.programs(), supported=["WEBGL_lose_context", "OVR_multiview2"])
        self.assertEqual((log["state"]["settled"], log["fetched"], log["sources"]), (True, 0, []))
        self.assertEqual(log["state"]["reason"], "no parallel shader compilation")
        self.assertTrue(log["lost"], "the unused context is released")

    def test_cancel_stops_the_compile(self):
        # The page's 30 s limit: no frame runs, and nothing is submitted, after it.
        log = run_prelink(self.programs(40), completion_polls=3, cancel_after_frames=3)
        self.assertEqual(log["state"]["reason"], "timed out")
        self.assertTrue(log["state"]["settled"] and log["lost"])
        self.assertEqual((log["frames"], log["framesLeft"]), (3, 0))
        self.assertEqual(len(log["sources"]), log["sourcesAtCancel"])
        self.assertLess(log["state"]["done"], 40)

    def test_cancel_abandons_the_download(self):
        log = run_prelink(self.programs(), hang=True, cancel_after_frames=0)
        self.assertEqual((log["state"]["settled"], log["state"]["reason"]), (True, "timed out"))
        self.assertTrue(log["aborted"], "the record download is aborted")
        self.assertTrue(log["lost"])
        self.assertEqual((log["sources"], log["framesLeft"]), ([], 0))

    def test_rejects_malformed_records(self):
        good = run_prelink(self.programs(1))
        self.assertEqual(good["state"]["reason"], "compiled")
        lines = ["#version 300 es", "void main() {}"]
        for name, programs in {"line out of range": [[[0, 3], [0, 2]]], "odd runs": [[[0], [0, 2]]],
                               "missing stage": [[[0, 2]]], "bad varyings": [[[0, 2], [0, 2], "out_color"]],
                               "negative line": [[[-1, 2], [0, 2]]]}.items():
            with self.subTest(name):
                log = run_prelink([], record={"version": 1, "lines": lines, "programs": programs})
                self.assertEqual((log["state"]["settled"], log["state"]["reason"]), (True, "unavailable"))
                self.assertEqual(log["sources"], [])
                self.assertTrue(log["lost"])

    def test_failure_inside_a_frame_stops_the_compile(self):
        log = run_prelink(self.programs(20), completion_polls=1, throw_after_polls=5)
        self.assertEqual((log["state"]["settled"], log["state"]["reason"]), (True, "failed"))
        self.assertTrue(log["lost"])
        self.assertEqual(log["framesLeft"], 0)

    def test_settles_without_webgl(self):
        log = run_prelink(self.programs(), webgl=False)
        self.assertEqual((log["state"]["settled"], log["fetched"], log["sources"]), (True, 0, []))

    def test_settles_without_a_record(self):
        log = run_prelink(self.programs(), status=404)
        self.assertEqual((log["state"]["settled"], log["state"]["reason"], log["sources"]), (True, "unavailable", []))
        self.assertTrue(log["lost"])

    def test_enables_the_engines_extensions(self):
        log = run_prelink(self.programs(1))
        expected = sorted(["KHR_parallel_shader_compile", "OVR_multiview2", "EXT_color_buffer_float", "WEBGL_multi_draw",
                           "WEBGL_clip_cull_distance"])
        self.assertEqual(log["state"]["extensions"], expected)
        # Debug, context-loss and extensions Emscripten does not enable stay off.
        self.assertEqual(log["enabled"], expected)


# Runs the recorder against a stand-in browser: a Node script that receives
# Chrome's arguments and DevTools pipes but exits or stays silent.
RECORDER_HARNESS = r"""
const fs = require('fs');
const { pathToFileURL } = require('url');
const input = JSON.parse(fs.readFileSync(0, 'utf8'));
(async () => {
	const { record } = await import(pathToFileURL(input.tool).href);
	const started = Date.now();
	let error = null;
	try {
		await record(input.directory, Object.assign({ command: input.command, loads: 1 }, input.options));
	} catch (err) {
		error = err.message;
	}
	process.stdout.write(JSON.stringify({ error, msec: Date.now() - started }));
})().catch((err) => { console.error(err.stack); process.exit(1); });
"""
STAND_INS = {
    # Exits before answering anything, as a browser that fails to start.
    "exits": "process.exit(3);",
    # Keeps running and never answers on the DevTools pipe.
    "silent": "setInterval(() => {}, 1000);",
}


class RecorderFailureTest(unittest.TestCase):
    def setUp(self):
        self.node = shutil.which("node")
        if self.node is None:
            raise AssertionError("Node.js is required to run tools/web_shaders.mjs")
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name) / "web"
        self.directory.mkdir()
        (self.directory / "index.html").write_text("<!doctype html>")
        # A record from an earlier build must not outlive a failed recording.
        self.stale = self.directory / "index.shaders.bin"
        self.stale.write_bytes(b"stale")

    def stand_in(self, name: str) -> list:
        script = Path(self.temp.name) / f"{name}.js"
        script.write_text(STAND_INS[name])
        return [self.node, str(script)]

    def record(self, command: list, **options) -> dict:
        data = {"tool": str(ROOT / "tools/web_shaders.mjs"), "directory": str(self.directory), "command": command,
                "options": options}
        result = subprocess.run([self.node, "-e", RECORDER_HARNESS], input=json.dumps(data), capture_output=True,
                                text=True, encoding="utf-8", timeout=60)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_browser_exiting_before_the_handshake_fails_at_once(self):
        result = self.record(self.stand_in("exits"))
        self.assertRegex(result["error"], "Chrome exited|Chrome closed the DevTools pipe")
        self.assertLess(result["msec"], 15000)
        self.assertFalse(self.stale.exists())

    def test_silent_browser_times_out(self):
        result = self.record(self.stand_in("silent"), requestTimeoutMsec=500)
        self.assertIn("did not answer within 0.5 s", result["error"])
        self.assertLess(result["msec"], 15000)
        self.assertFalse(self.stale.exists())

    def test_overall_limit_ends_every_wait(self):
        result = self.record(self.stand_in("silent"), requestTimeoutMsec=600000, totalTimeoutMsec=800)
        self.assertIn("gave up after 0.8 s", result["error"])
        self.assertLess(result["msec"], 15000)

    def test_missing_browser_fails(self):
        result = self.record([str(Path(self.temp.name) / "no-such-chrome")])
        self.assertIn("did not start", result["error"])
        self.assertFalse(self.stale.exists())

    def run_tool(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run([self.node, str(ROOT / "tools/web_shaders.mjs"), str(self.directory), *args],
                              capture_output=True, text=True, encoding="utf-8", timeout=60)

    def test_optional_recording_warns_and_succeeds(self):
        missing = str(Path(self.temp.name) / "no-such-chrome")
        strict = self.run_tool("--chrome", missing)
        self.assertEqual(strict.returncode, 1)
        self.assertIn("compile them on first use", strict.stderr)
        self.assertIn("No browser at", strict.stderr)
        self.stale.write_bytes(b"stale")
        optional = self.run_tool("--chrome", missing, "--optional")
        self.assertEqual(optional.returncode, 0, optional.stderr)
        self.assertIn("::warning title=No shader record::", optional.stdout)
        self.assertFalse(self.stale.exists())


if __name__ == "__main__":
    unittest.main()
