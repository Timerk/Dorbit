"""The page shell's shader hook must rewrite only Godot 4.7.2's default scene
colour variant and pass every variant Godot draws through byte for byte.

Fixtures follow ShaderGLES3::_build_variant_code and scene.glsl at 4.7.2; one
header captured from the browser build pins the model to the real output. The
test runs the hook exactly as shipped in web/shell.html with Node.js.
"""

import json
from pathlib import Path
import re
import shutil
import subprocess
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


if __name__ == "__main__":
    unittest.main()
