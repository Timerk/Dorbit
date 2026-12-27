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
    packed = path.stem.endswith(("-orm", "-mask", "-roughness")) or path.stem in {
        "vapour", "markings", "plates_masks", "plates_normal", "weather"}
    mode = "TC_NORMALMAP" if normal else "TC_MASKS" if packed else "TC_DEFAULT"
    tex.set_editor_property("compression_settings", getattr(ue.TextureCompressionSettings, mode))
    tex.set_editor_property("srgb", not (normal or packed))
    tex.set_editor_property("flip_green_channel", normal)  # glTF uses +Y, UE uses -Y
    if path.parent == SECTOR or path.stem.startswith("plates_"):
        tex.set_editor_property("power_of_two_mode", ue.TexturePowerOfTwoSetting.STRETCH_TO_POWER_OF_TWO)
    if path.stem.startswith("plates_"):
        tex.set_editor_property("max_texture_size", 4096)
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


def usage(mat):
    for feature in ("NANITE", "INSTANCED_STATIC_MESHES"):
        MAT.set_base_material_usage(mat, getattr(ue.MaterialUsage, "MATUSAGE_" + feature))


def map_texture(mat, file, y, sampler="COLOR", sample=False):
    return node(mat, "TextureSample" if sample else "TextureObject", -1260, y, texture=texture(file),
                sampler_type=getattr(ue.MaterialSamplerType, "SAMPLERTYPE_" + sampler))


def number(mat, value, y):
    return node(mat, "Constant", -750, y, r=float(value))


def local_position(mat, scaled=True):
    # LocalPosition is instance relative on UE 5.9, also for instanced meshes.
    pos = node(mat, "LocalPosition", -1840, -850)
    if not scaled:
        return pos
    metric = custom(mat, -855, """
        float3x3 basis = DFToFloat3x3(GetInstanceToWorldDF(Parameters));
        return LocalCM * float3(length(basis[0]),length(basis[1]),length(basis[2]));
    """, LocalCM=pos)
    projected = node(mat, "VertexInterpolator", -1330, -855)
    connect(metric, projected, "")
    return projected


def world_inputs(mat):
    normal = node(mat, "VertexInterpolator", -1220, -690)
    connect(node(mat, "VertexNormalWS", -1550, -690), normal, "")
    return dict(SmoothN=normal, PositionCM=local_position(mat))


def dressing(name, data):
    mat = material(name)
    usage(mat)
    style = data["style"]
    paint = node(mat, "VertexColor", -1210, -435)
    color = node(mat, "Constant3Vector", -1020, -220, constant=ue.LinearColor(*data["color"], 1))
    inputs = dict(Paint=paint, Albedo=color)
    code = "float3 p = Paint.rgb * Albedo.rgb;"
    if style in ("panel", "wreck"):
        inputs.update(PositionCM=local_position(mat, scaled=False), Map=map_texture(mat, SCENE / data["albedo"], 0))
        code += f"float3 pos = PositionCM * {0.01 / data['tile']};" + """
            float3 w = pow(abs(normalize(cross(ddx(pos),ddy(pos)))), 5.);
            w /= max(.001, w.x+w.y+w.z);
            float3 face = Texture2DSample(Map,MapSampler,pos.yz).rgb * w.x
                        + Texture2DSample(Map,MapSampler,pos.xz).rgb * w.y
                        + Texture2DSample(Map,MapSampler,pos.xy).rgb * w.z;
            p *= .13 + face * .94;
        """
    elif "albedo" in data and style != "markings":
        inputs.update(Map=map_texture(mat, SCENE / data["albedo"], 0, sample=True))
        code += "p *= Map.rgb;"
    channels = dict(BASE_COLOR=custom(mat, -450, code + "return p;", **inputs),
                    METALLIC=number(mat, data["metal"], 275), ROUGHNESS=number(mat, data["rough"], 390))
    if "normal" in data:
        channels["NORMAL"] = map_texture(mat, SCENE / data["normal"], 580, "NORMAL", True)
    if style == "panel" and data["albedo"] == "gantry-panel-albedo.png":
        channels["ROUGHNESS"] = custom(mat, 350, """
            float3 p = PositionCM*.00014;
            float3 w = abs(normalize(cross(ddx(p),ddy(p))));
            w *= w;
            return dot(w, float3(Texture2DSample(Map,MapSampler,p.yz).r,
                Texture2DSample(Map,MapSampler,p.xz).r,Texture2DSample(Map,MapSampler,p.xy).r));
        """, 1, PositionCM=inputs["PositionCM"],
            Map=map_texture(mat, SECTOR / "gantry-roughness.png", 740, "MASKS"))
    if style == "kit":
        # Pick the projection plane in the part's own frame. A world-space
        # normal would collapse the coordinates on rotated trusses and caps.
        face = custom(mat, -310, """
            float3 q = PositionCM*.01;
            float3 n = abs(cross(ddx(q),ddy(q)));
            float2 p = n.z>max(n.x,n.y) ? q.xy : (n.y>n.x ? q.xz : q.yz);
            float2 course = p / float2(12.,8.);
            course.x += .37*floor(course.y);
            float2 edge = abs(frac(course)-.5);
            float joint = max(edge.x,edge.y);
            float reach = max(length(ddx(p)),length(ddy(p)));
            float seam = smoothstep(.454,.499,joint) * (1.-smoothstep(.95,3.8,reach));
            float lip = exp(-abs(joint-.458)*93.) * (1.-smoothstep(.7,1.9,reach));
            float plate = Texture2DSample(PanelMap,PanelMapSampler,p/35.).r;
            float4 broad = Texture2DSample(Grain,GrainSampler,p/109.+.23);
            float4 grain = Texture2DSample(Grain,GrainSampler,p/float2(21.,43.));
            float run = smoothstep(.29,.72,grain.g*.58+broad.g*.42);
            float chips = grain.a * (1.-smoothstep(.42,1.3,reach));
            float wear = saturate(.58*run + .42*smoothstep(.35,.8,broad.r) +
                                  .25*grain.g + .32*chips + .28*seam);
            float variation = frac(52.982*frac(dot(floor(course),float2(.06711,.005837))));
            float tone = (.37+.8*plate+.26*variation+.15*grain.r)*(1.-seam*.58)+.17*lip;
            float rib = 1.-.67*smoothstep(.22,.5,abs(frac(p.x*.38+p.y*.47)-.5))*(1.-smoothstep(.3,1.6,reach));
            return float4(tone, saturate(.51-.25*plate+.21*seam+.32*wear+.12*grain.b), rib, wear);
        """, 4, PositionCM=local_position(mat), PanelMap=map_texture(mat, SCENE / "station-panels.png", 210),
             Grain=map_texture(mat, SECTOR / "surfaces/weather.png", 575, "MASKS"))
        channels["BASE_COLOR"] = custom(mat, -470, """
            return Paint.rgb * Detail.x * (1.-float3(.56,.64,.72)*Detail.w);
        """, Paint=paint, Detail=face)
        channels["METALLIC"] = number(mat, .48, 710)
        channels["ROUGHNESS"] = custom(mat, 340, "return Detail.y;", 1, Detail=face)
        channels["EMISSIVE_COLOR"] = custom(mat, 65,
            "return Paint.rgb * (1.-smoothstep(.59,.7,Tag)) * 2.8 * Detail.z;", Paint=paint, Tag=(paint,"A"), Detail=face)
    elif any(data["glow"]):
        channels["EMISSIVE_COLOR"] = node(mat, "Constant3Vector", -680, 0,
                                         constant=ue.LinearColor(*(v * 2.4 for v in data["glow"]), 1))
    if style == "markings":
        mat.set_editor_property("blend_mode", ue.BlendMode.BLEND_MASKED)
        # Fade the stencils at two scales using the original station paint mask.
        stencil = custom(mat, 50, """
            float3 q = PositionCM*.01;
            float3 n = abs(cross(ddx(q),ddy(q)));
            float2 p = n.z>max(n.x,n.y) ? q.xy : (n.y>n.x ? q.xz : q.yz);
            float4 patina = Texture2DSample(Weather,WeatherSampler,p/float2(5.3,7.1));
            float4 grit = Texture2DSample(Weather,WeatherSampler,p/float2(1.7,2.3));
            float worn = .55*patina.a + .45*smoothstep(.60,.80,.5*(grit.r+patina.g)) + .25*grit.a;
            return float3(saturate(.90-worn),.82+.36*patina.r,.46+.25*patina.r);
        """, PositionCM=local_position(mat),
             Weather=map_texture(mat, SECTOR / "surfaces/weather.png", 500, "MASKS"))
        channels["BASE_COLOR"] = custom(mat, -390, "return Paint.rgb * Detail.x * Detail.y;",
                                        Paint=paint, Detail=stencil)
        channels["EMISSIVE_COLOR"] = custom(mat, -160, "return PaintColor * .12;",
                                            PaintColor=channels["BASE_COLOR"])
        channels["ROUGHNESS"] = custom(mat, 380, "return Detail.z;", 1, Detail=stencil)
        channels["OPACITY_MASK"] = custom(mat, 665, "return Sheet * Detail.x;", 1, Detail=stencil,
            Sheet=(map_texture(mat, SCENE / data["albedo"], 760, "MASKS", True), "R"))
    if style == "wreck":
        clearance(mat, channels)
    return finish(mat, **channels)


def clearance(mat, channels):
    # The source lane is fly-through scenery. Let its faces break up near
    # the camera and around the pilot, leaving the 24 solid rocks untouched.
    mat.set_editor_property("blend_mode", ue.BlendMode.BLEND_MASKED)
    code = """
        float3 v = Pos - Eye;
        float3 segment = EndPoint.rgb - Hull.rgb;
        float along = saturate(dot(Pos - Hull.rgb, segment) / max(1.,dot(segment,segment)));
        float gap = length(Pos - Hull.rgb - along * segment);
        float grit = frac(52.982 * frac(dot(floor(Pos*.017),float3(.06711,.005837,.08171))));
        return smoothstep(410., 1480., min(length(v),gap)) - grit + .333;
    """
    channels["OPACITY_MASK"] = custom(mat, 810, code, 1, Pos=node(mat, "WorldPosition", -1540, 900),
        Eye=node(mat, "CameraPositionWS", -1540, 1110),
        Hull=node(mat, "VectorParameter", -1450, 1350, parameter_name="Hull"),
        EndPoint=node(mat, "VectorParameter", -1450, 1530, parameter_name="EndPoint"))


def basalt(name, data, solid=False):
    mat = material(name)
    usage(mat)
    # Derive the projection weights in the same rotating frame as the grain.
    inputs = dict(PositionCM=local_position(mat), WorldCM=node(mat,"WorldPosition",-1530,-1190))
    inputs.update(Stone=map_texture(mat, SCENE / data["albedo"], -410),
                  Mask=map_texture(mat, SCENE / data["orm"], -95, "MASKS"),
                  Eye=node(mat, "CameraPositionWS", -1320, -1020))
    code = """
        float3 p = PositionCM * .00115;
        float3 w = pow(abs(normalize(cross(ddx(p),ddy(p)))),4.);
        w /= max(.001,w.x+w.y+w.z);
        float3 grain = Texture2DSample(Stone,StoneSampler,p.yz).rgb*w.x
                     + Texture2DSample(Stone,StoneSampler,p.xz).rgb*w.y
                     + Texture2DSample(Stone,StoneSampler,p.xy).rgb*w.z;
        float3 finish = Texture2DSample(Mask,MaskSampler,p.yz).rgb*w.x
                      + Texture2DSample(Mask,MaskSampler,p.xz).rgb*w.y
                      + Texture2DSample(Mask,MaskSampler,p.xy).rgb*w.z;
        // A second, much larger stratum survives when metre-scale noise
        // reaches its last mip on the far side of the belt.
        float3 q = p*.078;
        float strata = Texture2DSample(Stone,StoneSampler,q.yz).r*w.x
                     + Texture2DSample(Stone,StoneSampler,q.xz).r*w.y
                     + Texture2DSample(Stone,StoneSampler,q.xy).r*w.z;
        float3 stone = grain * float3(.34,.35,.40) * (.39+1.85*strata);
        float reach = length(WorldCM-Eye)*.00001;
    """
    channels = {}
    if "wear" in data:
        inputs["Wear"] = map_texture(mat, SCENE / data["wear"], 150, "MASKS", True)
        code += """
            stone *= (.43+.57*Wear.r) * (1.+Wear.g*1.25);
            stone = lerp(stone, float3(.068,.063,.071), Wear.b*.34);
            stone += float3(.085,.062,.047) * finish.b * smoothstep(.44,.62,grain.r + .6*Wear.g);
        """
        channels["AMBIENT_OCCLUSION"] = (inputs["Wear"], "R")
        relief = map_texture(mat, SCENE / data["relief"], 410, "NORMAL", True)
        uv = node(mat, "TextureCoordinate", -1680, 665, u_tiling=14., v_tiling=14.)
        detail = map_texture(mat, SCENE / data["normal"], 675, "NORMAL", True)
        connect(uv, detail, "UVs")
        channels["NORMAL"] = custom(mat, 475,
            "return normalize(float3(Base.xy + .39*Fine.xy, max(.2,Base.z)));", Base=relief, Fine=detail)
    else:
        shade = node(mat, "PerInstanceCustomData", -1540, 430, const_default_value=1.)
        inputs["Shade"] = node(mat, "VertexInterpolator", -1210, 430)
        connect(shade, inputs["Shade"], "")
        code += "stone *= max(Shade,.18);"
    channels["BASE_COLOR"] = custom(mat, -520, code + """
        return stone * (.68 + .32*finish.r) * lerp(1.,.51,smoothstep(.35,2.4,reach));
    """, **inputs)
    channels["ROUGHNESS"] = number(mat, .81, 110)
    channels["EMISSIVE_COLOR"] = custom(mat, -160, """
        float d = distance(PositionCM,Eye) * .00001;
        return float3(.002,.006,.017)*smoothstep(.28,2.8,d);
    """, PositionCM=inputs["WorldCM"], Eye=inputs["Eye"])
    if not solid:
        clearance(mat, channels)
    return finish(mat, **channels)


def docks():
    mat = material("M_Docks")
    usage(mat)
    mat.set_editor_property("tangent_space_normal", False)
    inputs = world_inputs(mat)
    color = node(mat, "VertexColor", -1300, -430)
    uv = node(mat, "TextureCoordinate", -1300, -250)
    plate = custom(mat, -550, Path(__file__).with_name("plate.hlsl").read_text(encoding="utf-8"), 4,
                   **inputs, Panel=uv, Atlas=map_texture(mat, SECTOR / "surfaces/plates_masks.png", -45, "MASKS"),
                   Relief=map_texture(mat, SECTOR / "surfaces/plates_normal.png", 270, "MASKS"),
                   Weather=map_texture(mat, SECTOR / "surfaces/weather.png", 610, "MASKS"))
    metal = custom(mat, 80, "return saturate(Panel.x-2.*floor(.5*Panel.x+.01)+Detail.w*.4);",
                   1, Panel=uv, Detail=plate)
    rough = custom(mat, 215, "return clamp(Panel.y+.13*(1.-Detail.z)-.11*Detail.w,.18,.91);",
                   1, Panel=uv, Detail=plate)
    paint = custom(mat, -240, """
        float3 p = Paint.rgb * Paint.rgb;
        return lerp(p * Detail.z,float3(.22,.23,.27),Detail.w*.46);
    """, Paint=color, Detail=plate)
    glow = custom(mat, -45, """
        float3 spill = Baked.x * float3(2.6,1.08,.36) + Baked.y * float3(.6,1.1,1.6);
        return Paint.rgb * (Paint.rgb * Lamp * 12.6 + spill*.82);
    """, Paint=color, Lamp=(color, "A"), Baked=node(mat, "TextureCoordinate", -1320, 900, coordinate_index=1))
    # Unreal only flips tangent-space normals automatically. The mirrored
    # chevrons on the apron need the same correction in world space.
    normal = custom(mat, 360, """
        float3 n = normalize(SmoothN);
        float3 u = abs(n.z)>.92 ? float3(0,1,0) : normalize(cross(float3(0,0,1),n));
        float3 v = cross(n,u);
        return Side * normalize(n + u*Detail.x + v*Detail.y);
    """, Detail=plate, SmoothN=inputs["SmoothN"], Side=node(mat, "TwoSidedSign", -970, 1140))
    return finish(mat, BASE_COLOR=paint, METALLIC=metal, ROUGHNESS=rough, EMISSIVE_COLOR=glow, NORMAL=normal)


def skies():
    mat = material("M_Orbit", unlit=True)
    mat.set_editor_property("is_sky", True)
    code = Path(__file__).with_name("sky.hlsl").read_text(encoding="utf-8")
    sky = custom(mat, 0, code, ViewDir=node(mat, "CameraVectorWS", -930, -550),
                 PlanetOffset=node(mat, "VectorParameter", -930, -350, parameter_name="PlanetOffset",
                                   default_value=ue.LinearColor(3400, -1900, 1050, 0)),
                 MoonOffset=node(mat, "VectorParameter", -930, -160, parameter_name="MoonOffset",
                                 default_value=ue.LinearColor(4600, 855, 1250, 0)),
                 Surface=map_texture(mat, SECTOR / "colony-surface-war.png", 65),
                 Nebula=map_texture(mat, SECTOR / "nebula-panorama.png", 350),
                 Moon=map_texture(mat, SECTOR / "mineral-surface.png", 690),
                 NoiseMap=map_texture(mat, SCENE / "vapour.png", 990, "MASKS"))
    finish(mat, EMISSIVE_COLOR=sky)

    mat = material("M_Beacon", unlit=True, additive=True)
    beacon = custom(mat, 0, """
        float t = saturate(dot(N,Eye));
        return float3(1.,.049,.008) * (.32*pow(t,6.)+14.*pow(t,95.))*(.91+.09*sin(Clock*3.4));
    """, N=node(mat, "PixelNormalWS", -1150, -205), Eye=node(mat, "CameraVectorWS", -1150, 50),
        Clock=node(mat, "Time", -1150, 240))
    finish(mat, EMISSIVE_COLOR=beacon)
    mat = material("M_Aperture", unlit=True, additive=True)
    mat.set_editor_property("two_sided", True)
    code = """
        float2 p = UV * 2. - 1.;
        float r = length(p);
        float a = atan2(p.y,p.x) * .159155;
        float2 polar = float2(a*3.-Clock*.063, r*1.61 - Clock*.075);
        float grain = Texture2DSampleLevel(Vapour,VapourSampler,polar,0.).r;
        float churn = Texture2DSampleLevel(Vapour,VapourSampler,polar*.66+float2(Clock*.16,0),1.).r;
        float filament = pow(abs(cos(r*32. - Clock*2.7 + 4.*grain + 2.*churn)),16.);
        float arc = exp(-65.*abs(r-.913+.035*(grain-.5)));
        float3 plasma = float3(.014,.59,1.3)*(.12+grain*churn*1.42+filament*.53)*smoothstep(1.,.88,r);
        return (plasma + float3(.24,2.85,4.4)*arc + float3(1.,3.,3.8)*exp(-r*r*39.)) * saturate(16.*(1.-r));
    """
    flash = custom(mat, 0, code, UV=node(mat, "TextureCoordinate", -1130,-300),
                   Clock=node(mat, "Time", -1130,-100),
                   Vapour=map_texture(mat, SCENE / "vapour.png", 220, "MASKS"))
    finish(mat, EMISSIVE_COLOR=flash)

    # A soft ellipsoid per dust bank. Integrate along the ray up to the
    # nearest opaque fragment, so the dust never shines through the rocks.
    mat = material("M_Dust", unlit=True, additive=True)
    code = """
        float3 o = (Eye-Centre.rgb)/Radii.rgb;
        float3 v = normalize(Pos-Eye)/Radii.rgb;
        float t = max(0.,-dot(o,v)/dot(v,v));
        float3 closest = o + t*v;
        float depth = saturate(1.-dot(closest,closest));
        float span = 2.*sqrt(depth/dot(v,v));
        float path = saturate((Opaque-Depth)/max(1.,span*.78));
        float3 p = closest * 1.16 + Centre.rgb*.000013;
        float2 uv = float2(p.x*.62-p.y, p.z-.22*p.x);
        float n = Texture2DSampleLevel(Vapour,VapourSampler,uv*.55,0.).r;
        float w = Texture2DSampleLevel(Vapour,VapourSampler,uv*1.52+n*.27,1.).r;
        float g = Texture2DSampleLevel(Vapour,VapourSampler,uv*4.+.19*w,2.).r;
        float column = depth*depth * path * smoothstep(1.,1.43,length(o));
        return Tint.rgb * column * (.16+1.6*n*w+.35*g);
    """
    fog = custom(mat, 0, code, Eye=node(mat, "CameraPositionWS", -1100, -680),
                 Pos=node(mat, "WorldPosition", -1100, -515), Depth=node(mat, "PixelDepth", -1100, -370),
                 Opaque=node(mat, "SceneDepth", -1100, -165),
                 Centre=node(mat, "VectorParameter", -1100, 40, parameter_name="Centre"),
                 Radii=node(mat, "VectorParameter", -1100, 240, parameter_name="Radii",
                            default_value=ue.LinearColor(1,1,1,1)),
                 Tint=node(mat, "VectorParameter", -1100, 450, parameter_name="Tint"),
                 Vapour=map_texture(mat, SCENE / "vapour.png", 680, "MASKS"))
    finish(mat, EMISSIVE_COLOR=fog)


def motes():
    mat = material("M_Mote", unlit=True, additive=True)
    mat.set_editor_property("two_sided", True)
    MAT.set_base_material_usage(mat, ue.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES)
    seed = node(mat, "VertexInterpolator", -940, 20)
    connect(node(mat, "PerInstanceRandom", -1210, 20), seed, "")
    light = custom(mat, 0, """
        float2 p = (UV-.5)*2.;
        float edge = saturate(1.-dot(p,p));
        return float3(.34,.52,.76)*edge*edge*lerp(.5,1.3,Random);
    """, UV=node(mat, "TextureCoordinate", -940, -200), Random=seed)
    finish(mat, EMISSIVE_COLOR=light)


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
        float power = lerp(.085,1.,smoothstep(46.,230.,Extent));
        return power * (light * fade + float3(.72,2.4,5.)*base) * smoothstep(0.,.22,dot(N,v));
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
    skies()
    motes()
    cache = {}
    station = docks()
    for name, sections in catalog.items():
        slots = []
        for i, data in enumerate(sections):
            style = data.get("style")
            if name == "Outpost" or style == "station":
                slots.append(station)
                continue
            key = json.dumps(data, sort_keys=True)
            if key not in cache:
                factory = basalt if style == "basalt" else dressing if style else surface
                cache[key] = factory(f"M_{name}_{i}", data)
                if style == "basalt" and "wear" in data and "Fragment" in name:
                    basalt("M_Solid_" + name, data, solid=True)
            slots.append(cache[key])
        mesh = ue.DorbitMeshLibrary.import_trial_mesh(
            str(SCENE / f"{name}.mesh"), name, slots, name == "Outpost" or name.startswith("Basalt") or name in {"Gantry", "Derelict", "Frigate"})
        if not mesh:
            raise RuntimeError(f"Failed to build {name}")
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
    shutil.copyfile(SCENE / "map1.json", dest / "map1.json")
    ue.log("DORBIT_TRIAL_IMPORT_OK")


if __name__ == "__main__":
    build()
