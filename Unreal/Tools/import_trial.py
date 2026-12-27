"""Build the disposable /Game/Trial assets with Unreal Editor 5.9's Python commandlet."""
from pathlib import Path
import json
import shutil

import unreal as ue

ROOT = Path(__file__).resolve().parents[2]
SCENE = ROOT / "build/ue59/scene"
SECTOR = ROOT / "assets/sector"
DEST = "/Game/Trial"
TOOLS = ue.AssetToolsHelpers.get_asset_tools()
LIB = ue.EditorAssetLibrary
MAT = ue.MaterialEditingLibrary
TEXTURES = {}


def save(asset):
    if not LIB.save_loaded_asset(asset, only_if_is_dirty=False):
        raise RuntimeError(f"Unable to save {asset.get_path_name()}")
    return asset


def texture(path):
    if path in TEXTURES:
        return TEXTURES[path]
    task = ue.AssetImportTask()
    task.set_editor_property("filename", str(path))
    task.set_editor_property("destination_path", DEST)
    task.set_editor_property("automated", True)
    task.set_editor_property("replace_existing", True)
    task.set_editor_property("replace_existing_settings", True)
    TOOLS.import_asset_tasks([task])
    textures = [obj for obj in task.get_objects() if isinstance(obj, ue.Texture2D)]
    if len(textures) != 1:
        raise RuntimeError(f"Expected a single texture from {path}")
    tex = textures[0]
    normal = path.stem.endswith("-normal")
    packed = path.stem.endswith("-orm")
    mode = "TC_NORMALMAP" if normal else "TC_MASKS" if packed else "TC_DEFAULT"
    tex.set_editor_property("compression_settings", getattr(ue.TextureCompressionSettings, mode))
    tex.set_editor_property("srgb", not (normal or packed))
    tex.set_editor_property("flip_green_channel", normal)  # glTF uses +Y, UE uses -Y
    if path.parent == SECTOR:
        tex.set_editor_property("power_of_two_mode", ue.TexturePowerOfTwoSetting.STRETCH_TO_POWER_OF_TWO)
    TEXTURES[path] = save(tex)
    return tex


def material(name, unlit=False, additive=False):
    path = f"{DEST}/{name}"
    if LIB.does_asset_exist(path):
        result = LIB.load_asset(path)
        MAT.delete_all_material_expressions(result)
    else:
        result = TOOLS.create_asset(name, DEST, ue.Material, ue.MaterialFactoryNew())
    result.set_editor_property("two_sided", not additive)
    if unlit:
        result.set_editor_property("shading_model", ue.MaterialShadingModel.MSM_UNLIT)
    if additive:
        result.set_editor_property("blend_mode", ue.BlendMode.BLEND_ADDITIVE)
    return result


def node(mat, kind, x, y, **properties):
    cls = getattr(ue, "MaterialExpression" + kind)
    result = MAT.create_material_expression(mat, cls, x, y)
    for name, value in properties.items():
        result.set_editor_property(name, value)
    return result


def connect(source, target, pin, output=""):
    if not MAT.connect_material_expressions(source, output, target, pin):
        raise RuntimeError(f"Could not wire {source} {output} to {target} {pin}")


def finish(mat, **channels):
    for name, source in channels.items():
        expr, output = source if isinstance(source, tuple) else (source, "")
        if not MAT.connect_material_property(expr, output, getattr(ue.MaterialProperty, "MP_" + name)):
            raise RuntimeError(f"Failed to connect {name} on {mat}")
    errors = MAT.recompile_material(mat)
    if errors:
        raise RuntimeError(f"Failed to compile {mat}: {errors}")
    return save(mat)


def custom(mat, y, code, dims=3, **inputs):
    result = node(mat, "Custom", -420, y, code=code,
                  output_type=getattr(ue.CustomMaterialOutputType, f"CMOT_FLOAT{dims}"))
    for name, source in inputs.items():
        MAT.add_custom_input(result, name)
        expr, output = source if isinstance(source, tuple) else (source, "")
        connect(expr, result, name, output)
    return result


def surface(name, data):
    mat = material(name)
    def sample(field, y, sampler="COLOR"):
        return node(mat, "TextureSample", -1000, y, texture=texture(SCENE / data[field]),
                    sampler_type=getattr(ue.MaterialSamplerType, "SAMPLERTYPE_" + sampler))

    def scale(source, amount, y, output=""):
        if isinstance(amount, list):
            factor = node(mat, "Constant3Vector", -740, y+125, constant=ue.LinearColor(*amount, 1))
        else:
            factor = node(mat, "Constant", -740, y+125, r=amount)
        mul = node(mat, "Multiply", -340, y)
        connect(source, mul, "A", output)
        connect(factor, mul, "B")
        return mul

    paint = sample("albedo", -560)
    orm = sample("orm", 0, "MASKS")
    channels = dict(BASE_COLOR=scale(paint, data["color"], -520),
                    AMBIENT_OCCLUSION=(orm, "R"), METALLIC=scale(orm, data["metal"], -210, "B"),
                    ROUGHNESS=scale(orm, data["rough"], 40, "G"),
                    NORMAL=sample("normal", 400, "NORMAL"))
    glow = data["glow"]
    if any(glow):
        if "emissive" in data:
            channels["EMISSIVE_COLOR"] = scale(paint, glow, 390)
        else:
            channels["EMISSIVE_COLOR"] = node(mat, "Constant3Vector", -380, 420,
                                              constant=ue.LinearColor(*glow, 1))
    return finish(mat, **channels)


def rock(name, data):
    # The stationary field shares a world-space texture scale. Triplanar
    # mapping avoids polar seams even on the large, elongated silhouettes.
    mat = material(name)
    mat.set_editor_property("tangent_space_normal", False)
    MAT.set_base_material_usage(mat, ue.MaterialUsage.MATUSAGE_NANITE)
    MAT.set_base_material_usage(mat, ue.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES)
    pos = node(mat, "WorldPosition", -1250, 0)
    normal = node(mat, "VertexInterpolator", -1200, 320)
    connect(node(mat, "VertexNormalWS", -1550, 320), normal, "")
    project = """
        float3 p = PositionCM * .00185;
        float3 n = normalize(SmoothN);
        float3 w = pow(abs(n),4.);
        w /= dot(w,float3(1.,1.,1.));
        float3 x = Texture2DSample(Map,MapSampler,p.yz).rgb;
        float3 y = Texture2DSample(Map,MapSampler,p.xz).rgb;
        float3 z = Texture2DSample(Map,MapSampler,p.xy).rgb;
    """
    def layer(field, sampler, y, code):
        tex = node(mat, "TextureObject", -1150, y, texture=texture(SCENE / data[field]),
                   sampler_type=getattr(ue.MaterialSamplerType, "SAMPLERTYPE_" + sampler))
        return custom(mat, y, project + code, PositionCM=pos, SmoothN=normal, Map=tex)

    r, g, b = data["color"]
    albedo = layer("albedo", "COLOR", -520,
                   f"return (w.x*x+w.y*y+w.z*z)*float3({r},{g},{b});")
    packed = layer("orm", "MASKS", -200,
                   f"return (w.x*x+w.y*y+w.z*z)*float3(1.,{data['rough']},{data['metal']});")
    detail = layer("normal", "NORMAL", 570, """
        float3 bump = w.x * float3(0.,2.*x.xy-1.) +
                      w.y * float3(2.*y.x-1.,0.,2.*y.y-1.) +
                      w.z * float3(2.*z.xy-1.,0.);
        return normalize(n + 1.55 * (bump - n * dot(n,bump)));
    """)
    def channel(index):
        return custom(mat, index*130, f"return Values[{index}];", 1, Values=packed)
    return finish(mat, BASE_COLOR=albedo, AMBIENT_OCCLUSION=channel(0),
                  ROUGHNESS=channel(1), METALLIC=channel(2), NORMAL=detail)


def docks():
    mat = material("M_Docks")
    MAT.set_base_material_usage(mat, ue.MaterialUsage.MATUSAGE_NANITE)
    color = node(mat, "VertexColor", -1000, -180)
    uv = node(mat, "TextureCoordinate", -1000, 130)
    # The docks pack a material tag above the fractional metallic channel.
    metal = custom(mat, 0, "return saturate(Panel.x-2.*floor(.5*Panel.x+.01));", 1, Panel=uv)
    rough = custom(mat, 200, "return clamp(Panel.y,.16,.96);", 1, Panel=uv)
    paint = custom(mat, -460, "return Paint.rgb * Paint.rgb;", Paint=color)
    glow = custom(mat, -230, "return Paint.rgb * Lamp * 12.6;", Paint=paint, Lamp=(color, "A"))
    return finish(mat, BASE_COLOR=paint, METALLIC=metal, ROUGHNESS=rough, EMISSIVE_COLOR=glow)


def skies():
    mat = material("M_Orbit", unlit=True)
    mat.set_editor_property("is_sky", True)
    def image(file, y):
        return node(mat, "TextureObject", -930, y, texture=texture(SECTOR / file))
    code = Path(__file__).with_name("sky.hlsl").read_text(encoding="utf-8")
    sky = custom(mat, 0, code, ViewDir=node(mat, "CameraVectorWS", -930, -390),
                 PlanetOffset=node(mat, "VectorParameter", -930, -180, parameter_name="PlanetOffset",
                                   default_value=ue.LinearColor(3400, -1900, 1050, 0)),
                 Surface=image("colony-surface-war.png", 65), Nebula=image("nebula-panorama.png", 350))
    finish(mat, EMISSIVE_COLOR=sky)


def light_material(name, shield=False):
    mat = material(name, unlit=True, additive=True)
    tint = node(mat, "VectorParameter", -950, -240, parameter_name="Tint",
                default_value=ue.LinearColor(.1, .6, 1, 1))
    age = node(mat, "ScalarParameter", -950, 0, parameter_name="Age")
    if shield:
        # A travelling ring starts at the strike, followed by a grazing-angle flare.
        code = """
        float3 n = normalize(N);
        float3 v = normalize(Eye);
        float rim = pow(1.-saturate(dot(n,v)),3.);
        float d = length(n-normalize(Hit.rgb));
        float wave = exp(-40.*abs(d-Age*1.6));
        return Tint.rgb * (rim*.46 + wave + exp(-5.*d)) * (1.-Age);
        """
        glow = custom(mat, 0, code, Tint=tint, Age=age, N=node(mat, "PixelNormalWS", -950, 180),
                      Eye=node(mat, "CameraVectorWS", -950, 335),
                      Hit=node(mat, "VectorParameter", -950, 490, parameter_name="Hit",
                               default_value=ue.LinearColor(-1, 0, 0, 0)))
    else:
        glow = custom(mat, 0, "return Tint.rgb * (1.-Age);", Tint=tint, Age=age)
    finish(mat, EMISSIVE_COLOR=glow)


def detonation():
    mat = material("M_Detonation", unlit=True, additive=True)
    # A hot expanding shell behind the Niagara debris, with an irregular cooling rim.
    code = """
        float3 n = normalize(N);
        float facing = saturate(dot(n,normalize(Eye)));
        float radius = sqrt(saturate(1.-facing*facing));
        float3 p = n*12. - Age*4.;
        float turbulence = sin(p.x+sin(2.6*p.z))*sin(p.y+sin(2.3*p.x))*cos(p.z+sin(3.1*p.y));
        float r = radius + .28*turbulence + .05*sin(3.*p.y+sin(p.x));
        float core = exp2(-12.*r*r);
        float fire = exp2(-36.*(r-.37)*(r-.37)) * (.64+.6*turbulence);
        float3 color = float3(13.,6.5,2.)*core + float3(4.,.78,.05)*fire;
        return color * saturate(4.*facing) * pow(1.-Age,2.);
    """
    glow = custom(mat, 0, code, N=node(mat, "PixelNormalWS", -950, -240),
                  Eye=node(mat, "CameraVectorWS", -950, 0),
                  Age=node(mat, "ScalarParameter", -950, 230, parameter_name="Age", default_value=1.))
    finish(mat, EMISSIVE_COLOR=glow)


def exhaust():
    mat = material("M_Exhaust", unlit=True, additive=True)
    # Integrate the bright core along the view ray inside a soft engine plume.
    # This keeps the fade visible on both rear and side views of the ship.
    code = """
        float3 v = normalize(Eye);
        float3 axis = normalize(Axis.rgb);
        float3 p = Pos - Center + axis * (Extent * .5);
        float a = dot(axis,v);
        float t = saturate((dot(p,axis)-a*dot(p,v)) / (Extent*max(.001,1.-a*a)));
        float3 d = p - axis * (t*Extent);
        float r = length(d - v*dot(v,d));
        float w = lerp(12.,3.,t);
        float core = exp2(-3.*r*r/(w*w));
        float haze = exp2(-1.3*r*r/(w*w));
        float fade = (1.-t)*(1.-t);
        float3 light = float3(.035,.72,3.8)*haze + float3(1.7,5.2,7.)*core*fade;
        // A persistent glow on the grille anchors long plumes at steep angles.
        float3 nozzle = p - v * dot(v,p);
        float base = exp2(-dot(nozzle,nozzle)/85.);
        return (light * fade + float3(.72,2.4,5.)*base) * smoothstep(0.,.22,dot(N,v));
    """
    glow = custom(mat, 0, code, Pos=node(mat, "WorldPosition", -950, -570),
                  Center=node(mat, "ObjectPositionWS", -950, -360),
                  Eye=node(mat, "CameraVectorWS", -950, -180),
                  N=node(mat, "PixelNormalWS", -950, 10),
                  Axis=node(mat, "VectorParameter", -950, 220, parameter_name="Axis",
                            default_value=ue.LinearColor(-1, 0, 0, 0)),
                  Extent=node(mat, "ScalarParameter", -950, 460, parameter_name="Extent", default_value=55.))
    finish(mat, EMISSIVE_COLOR=glow)


def build():
    if not ue.SystemLibrary.get_engine_version().startswith("5.9."):
        raise RuntimeError("The flight trial requires UE 5.9")
    LIB.make_directory(DEST)
    # Python commandlets can run before the editor has indexed project assets.
    ue.AssetRegistryHelpers.get_asset_registry().scan_paths_synchronous([DEST])
    catalog = json.loads((SCENE / "materials.json").read_text(encoding="utf-8"))
    cache = {}
    station = docks()
    for name, sections in catalog.items():
        slots = []
        for i, data in enumerate(sections):
            if name == "Outpost":
                slots.append(station)
                continue
            key = json.dumps(data, sort_keys=True)
            if key not in cache:
                factory = rock if name.startswith("Rock") else surface
                cache[key] = factory(f"M_{name}_{i}", data)
            slots.append(cache[key])
        mesh = ue.DorbitMeshLibrary.import_trial_mesh(
            str(SCENE / f"{name}.mesh"), name, slots, name == "Outpost" or name.startswith("Rock"))
        if not mesh:
            raise RuntimeError(f"Failed to build {name}")
    skies()
    light_material("M_Pulse")
    light_material("M_Shield", shield=True)
    exhaust()
    detonation()
    for system in ("SimpleExplosion", "DirectionalBurst"):
        target = f"{DEST}/{system}"
        if not LIB.does_asset_exist(target):
            source = f"/Niagara/DefaultAssets/Templates/Systems/{system}.{system}"
            template = ue.load_object(None, source)
            if not isinstance(template, ue.NiagaraSystem):
                raise RuntimeError(f"Missing Niagara system {source}")
            effect = TOOLS.duplicate_asset(system, DEST, template)
            if not effect:
                raise RuntimeError(f"Unable to create {target}")
            save(effect)
    dest = ROOT / "Unreal/Content/Trial/Data"
    dest.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SECTOR / "outpost-01-collision.json", dest / "collision.json")
    ue.log("DORBIT_TRIAL_IMPORT_OK")


if __name__ == "__main__":
    build()
