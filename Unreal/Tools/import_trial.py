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
    normal = sample("normal", 400, "NORMAL")
    glow = data["glow"]
    if data["albedo"] == "Waymark-albedo.png":
        # The exporter preserves the glazing and ion strips as two different
        # albedo emitters. Leave the 1.5 ion strips and all position lights alone.
        if "emissive" in data and glow == [1.25] * 3:
            glass = custom(mat, -400, """
                float3 r = reflect(-Eye, N);
                float grazing = pow(1.-saturate(dot(N, Eye)), 3.);
                float sky = smoothstep(-.32, .85, r.z);
                float band = abs(dot(r, float3(.28, -.16, .946)) - .48);
                float glint = exp2(-band*23.) + .18*exp2(-band*4.);
                float3 reflected = lerp(float3(.025,.038,.068), float3(.08,.31,.52), sky);
                reflected += float3(.4,.72,.95) * glint;
                return Tint * .45 + (.12 + .85*grazing) * reflected;
            """, Tint=paint, N=node(mat, "PixelNormalWS", -1100, 770),
                Eye=node(mat, "CameraVectorWS", -1100, 940))
            return finish(mat, BASE_COLOR=paint, NORMAL=normal, ROUGHNESS=(orm, "G"),
                          SPECULAR=number(mat, .69, 220), EMISSIVE_COLOR=glass)
        if not any(glow):
            # Only Blue grey armor has the exported coat tint. The other
            # non-emissive finishes share a cached graph and use the atlas ORM.
            armor = number(mat, int(data["color"] != [1, 1, 1]), -1030)
            position = local_position(mat, scaled=False)
            code = Path(__file__).with_name("waymark.hlsl").read_text(encoding="utf-8")
            detail = custom(mat, -820, code, 4, PositionCM=position, Paint=paint, Packed=orm,
                            Armor=armor, Patina=map_texture(mat, SECTOR / "surfaces/weather.png", 975, "MASKS"))
            color = custom(mat, -505, """
                return lerp(Coat * Detail.x, float3(.43,.48,.54), Detail.y);
            """, Coat=scale(paint, data["color"], -660), Detail=detail)
            metal = custom(mat, -240, """
                return lerp(Packed.b * (1.-.11*Armor), .94, Detail.y);
            """, 1, Packed=orm, Detail=detail, Armor=armor)
            rough = custom(mat, -70, "return Detail.z;", 1, Detail=detail)
            relief = custom(mat, 325, """
                // Differentiate the recess depth in centimetres, independent
                // of the rotation and texel density of each small UV island.
                float3 dx = ddx(PositionCM), dy = ddy(PositionCM);
                float3 n = cross(dx,dy);
                float3 slope = (cross(dy,n)*ddx(Detail.w) + cross(n,dx)*ddy(Detail.w))
                             / max(dot(n,n), 1e-6);
                float3 world = TransformLocalVectorToWorld(Parameters, slope);
                float2 bump = TransformWorldVectorToTangent(Parameters.TangentToWorld, world).xy;
                return normalize(float3(Base.xy - clamp(bump,-.3,.3), max(Base.z,.2)));
            """, Base=normal, Detail=detail, PositionCM=position)
            return finish(mat, BASE_COLOR=color, AMBIENT_OCCLUSION=(orm, "R"),
                          METALLIC=metal, ROUGHNESS=rough, NORMAL=relief,
                          EMISSIVE_COLOR=sky_reflection(mat, rough, metal, color, (orm, "R")))

    channels = dict(BASE_COLOR=scale(paint, data["color"], -520),
                    AMBIENT_OCCLUSION=(orm, "R"), METALLIC=scale(orm, data["metal"], -210, "B"),
                    ROUGHNESS=scale(orm, data["rough"], 40, "G"),
                    NORMAL=normal)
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


def surface_relief(mat, detail):
    # Differentiate plate depth on the rendered triangle. The frigate has no usable UVs.
    return custom(mat, 475, """
        float3 p = Pos-Eye;
        float3 dx = ddx(p), dy = ddy(p);
        float3 n = cross(dx,dy);
        float3 slope = (cross(dy,n)*ddx(Detail.w) + cross(n,dx)*ddy(Detail.w)) / max(dot(n,n),1e-6);
        float2 bump = TransformWorldVectorToTangent(Parameters.TangentToWorld, slope).xy;
        return normalize(float3(-clamp(bump,-.48,.48),1.));
    """, Detail=detail, Pos=node(mat, "WorldPosition", -1670, 960),
        Eye=node(mat, "CameraPositionWS", -1670, 1130))


def sky_reflection(mat, rough, metal, color, occlusion):
    # The sky is an unlit camera-relative mesh. Sample the same panorama
    # along the reflected ray, letting UE handle direct lights and shadows.
    return custom(mat, 805, """
        float3 r = reflect(-Eye,N);
        float2 uv = float2(atan2(r.y,r.x)*.15915494+.5,acos(clamp(r.z,-1.,1.))*.31830989);
        float3 cloud = Texture2DSampleLevel(Sky,SkySampler,uv,2.+Rough*6.).rgb;
        float spread = .034 + Rough*Rough*.64;
        float band = abs(dot(r,normalize(float3(.12,-.56,1.))));
        float dust = exp2(-band/(.085+spread));
        float3 radiance = (.022 + .36*cloud) * float3(.56,.76,1.) +
                          dust*float3(.084,.25,.46) * (.58 + cloud);
        // Restrict the bright edge of the dust lane to clear, polished facets.
        float streak = exp2(-abs(band-.115)/(.011+.22*Rough*Rough));
        radiance += float3(.25,.39,.55)*streak*saturate(1.5-2.6*Rough);
        float grazing = .46*pow(1.-saturate(dot(N,Eye)),5.);
        float3 f0 = lerp(float3(.04,.04,.04),Coat,Metal);
        float3 fresnel = lerp(f0,max(f0,1.-Rough),grazing);
        return radiance * fresnel * (1.-.85*Rough) * Occlusion*Occlusion;
    """, Rough=rough, Metal=metal, Coat=color, Occlusion=occlusion, Eye=node(mat, "CameraVectorWS", -1450, 1280),
        N=node(mat, "PixelNormalWS", -1440, 1440),
        Sky=map_texture(mat, SECTOR / "nebula-panorama.png", 1670))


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
            p *= .12 + face * .82;
        """
    elif "albedo" in data and style != "markings":
        inputs.update(Map=map_texture(mat, SCENE / data["albedo"], 0, sample=True))
        code += "p *= Map.rgb;"
    channels = dict(BASE_COLOR=custom(mat, -450, code + "return p;", **inputs),
                    METALLIC=number(mat, data["metal"], 275), ROUGHNESS=number(mat, data["rough"], 390))
    if "normal" in data:
        channels["NORMAL"] = map_texture(mat, SCENE / data["normal"], 580, "NORMAL", True)
    if data.get("albedo") == "freighter-panel-albedo.png" and not any(data["glow"]):
        detail = custom(mat, -860, Path(__file__).with_name("salvage.hlsl").read_text(encoding="utf-8"), 4,
                        PositionCM=inputs["PositionCM"], TileCM=number(mat, 100*data["tile"], -1100),
                        Weather=map_texture(mat, SECTOR / "surfaces/weather.png", 585, "MASKS"))
        color = custom(mat, -295, """
            return lerp(Plate*Detail.x, float3(.46,.51,.56), Detail.y);
        """, Plate=channels["BASE_COLOR"], Detail=detail)
        metal = custom(mat, 185, """
            float alloy = .25 + .94*Base - .55*(Detail.z-.35);
            return lerp(saturate(alloy),.94,Detail.y);
        """, 1, Base=channels["METALLIC"], Detail=detail)
        rough = custom(mat, 315, "return Detail.z;", 1, Detail=detail)
        channels.update(BASE_COLOR=color, METALLIC=metal, ROUGHNESS=rough)
        # Only the pale external cladding sees the full sky. The exposed
        # inner ribs and burnt frame are lit by the surviving deck lamps.
        if max(data["color"]) > .3:
            channels["NORMAL"] = surface_relief(mat, detail)
            occlusion = custom(mat, 640, "return saturate(Detail.x);", 1, Detail=detail)
            channels["EMISSIVE_COLOR"] = sky_reflection(mat, rough, metal, color, occlusion)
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
            float2 course = p / float2(19.,11.);
            float bay = floor(course.y/3.);
            course.x *= 1.+.5*frac(bay*.618034);
            course.y -= floor(course.y/3.)*3.;
            if (course.y>1.) course.y = 1.+(course.y-1.)*.5;
            float2 edge = abs(frac(course)-.5);
            float joint = max(edge.x,edge.y);
            float reach = max(length(ddx(p)),length(ddy(p)));
            float seam = smoothstep(.475,.499,joint) * (1.-smoothstep(.62,2.4,reach));
            float lip = exp(-abs(joint-.458)*93.) * (1.-smoothstep(.7,1.9,reach));
            float plate = Texture2DSample(PanelMap,PanelMapSampler,p/35.).r;
            float4 broad = Texture2DSample(Grain,GrainSampler,p/109.+.23);
            float4 grain = Texture2DSample(Grain,GrainSampler,p/float2(21.,43.));
            float run = smoothstep(.29,.72,grain.g*.58+broad.g*.42);
            float chips = grain.a * (1.-smoothstep(.42,1.3,reach));
            float wear = saturate(.58*run + .42*smoothstep(.35,.8,broad.r) +
                                  .25*grain.g + .32*chips + .28*seam);
            float variation = frac(52.982*frac(dot(floor(course),float2(.06711,.005837))));
            float tone = (.3+.85*plate+.32*variation+.16*grain.r)*(1.-seam*.51)+.14*lip;
            float2 local = UnitCM.xy*.02;
            float2 extent = abs(q.xy / (local + .00001));
            float roundness = min(extent.x,extent.y)/max(.001,max(extent.x,extent.y));
            // End plates on the large Aegis drives. Use the original local
            // coordinates so both ends track the non-uniform instance scale.
            if (abs(UnitCM.z)>49.95 && min(extent.x,extent.y)>9. && roundness>.63 && n.z>max(n.x,n.y))
            {
                float r = length(local);
                float a = atan2(local.y,local.x)*.15915494;
                float fan = exp2(-abs(frac(a*16.+.5)-.5)*16.);
                float annulus = smoothstep(.18,.21,r)*(1.-smoothstep(.54,.56,r));
                float ring = exp2(-98.*abs(r-.55))+exp2(-110.*abs(r-.21));
                float groove = smoothstep(.31,.38,abs(frac(r*18.)-.5));
                float hub = 1.-smoothstep(.1,.14,r);
                float rim = smoothstep(.565,.58,r)*(1.-smoothstep(.72,.74,r));
                tone = lerp(tone, .36+.42*plate+.23*grain.r, 1.-smoothstep(.76,.78,r));
                tone *= 1.-annulus*(.64+.23*groove);
                tone += annulus*fan*1.1 + ring*1.65 + rim*.39 - .22*hub;
                wear = saturate(wear + annulus*.55 - ring*.7);
            }
            float rib = 1.-.67*smoothstep(.22,.5,abs(frac(p.x*.38+p.y*.47)-.5))*(1.-smoothstep(.3,1.6,reach));
            return float4(tone, saturate(.51-.25*plate+.21*seam+.32*wear+.12*grain.b), rib, wear);
        """, 4, PositionCM=local_position(mat), UnitCM=local_position(mat, scaled=False),
             PanelMap=map_texture(mat, SCENE / "station-panels.png", 210),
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
    if style in {"kit", "panel", "plain", "wreck"}:
        # Aerial perspective on distant salvage and comms arrays. Keep
        # nearby surface contrast and the authored emissive lamp colours.
        distance = custom(mat, -760, """
            return smoothstep(.21, 7.5, length(Pos - Eye)*.00001);
        """, 1, Pos=node(mat, "WorldPosition", -1720, -1120), Eye=node(mat, "CameraPositionWS", -1720, -1300))
        channels["BASE_COLOR"] = custom(mat, -595, """
            return Painted * lerp(1.,.52,RangeFactor);
        """, Painted=channels["BASE_COLOR"], RangeFactor=distance)
        mist = custom(mat, 965, "return float3(.003,.009,.019)*RangeFactor;", RangeFactor=distance)
        if "EMISSIVE_COLOR" in channels:
            mist = custom(mat, 1150, "return Mist+Light*lerp(1.,.38,RangeFactor);",
                          Mist=mist, Light=channels["EMISSIVE_COLOR"], RangeFactor=distance)
        channels["EMISSIVE_COLOR"] = mist
        channels["SPECULAR"] = custom(mat, 1260, "return .5-.26*RangeFactor;", 1, RangeFactor=distance)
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
    position = local_position(mat)
    detail = custom(mat, -800, Path(__file__).with_name("basalt.hlsl").read_text(encoding="utf-8"),
                    PositionCM=position, Stone=map_texture(mat, SCENE / data["albedo"], -410),
                    Mask=map_texture(mat, SCENE / data["orm"], -95, "MASKS"))
    inputs = dict(Detail=detail, WorldCM=node(mat, "WorldPosition", -1530, -1190),
                  Eye=node(mat, "CameraPositionWS", -1320, -1020))
    code = """
        float3 stone = Detail.x * lerp(float3(.142,.153,.17),float3(.245,.199,.151),Detail.y);
        float reach = length(WorldCM-Eye)*.00001;
    """
    channels = {}
    if "wear" in data:
        inputs["Wear"] = map_texture(mat, SCENE / data["wear"], 150, "MASKS", True)
        code += """
            stone *= (.23+.77*Wear.r) * (1.+Wear.g*1.6);
            stone = lerp(stone, float3(.068,.063,.071), Wear.b*.34);
        """
        channels["AMBIENT_OCCLUSION"] = (inputs["Wear"], "R")
        relief = map_texture(mat, SCENE / data["relief"], 410, "NORMAL", True)
        uv = node(mat, "TextureCoordinate", -1680, 665, u_tiling=14., v_tiling=14.)
        fine = map_texture(mat, SCENE / data["normal"], 675, "NORMAL", True)
        connect(uv, fine, "UVs")
        # A third, coarser normal layer keeps the rock jagged in the chase
        # camera. Triplanar slopes avoid UV seams and screen-space 2x2 blocks.
        channels["NORMAL"] = custom(mat, 475, """
            float3 p = PositionCM / 5800.;
            float3 dx = ddx(p), dy = ddy(p);
            float3 w = normalize(cross(dx,dy));
            w *= w;
            float2 a = Texture2DSample(Rock,RockSampler,p.yz).rg*2.-1.;
            float2 b = Texture2DSample(Rock,RockSampler,p.xz).rg*2.-1.;
            float2 c = Texture2DSample(Rock,RockSampler,p.xy).rg*2.-1.;
            float3 s = float3(0.,a)*w.x + float3(b.x,0.,b.y)*w.y + float3(c,0.)*w.z;
            float3 u = ddx(Pos-Eye)/5800., v = ddy(Pos-Eye)/5800.;
            float3 n = cross(u,v);
            float3 world = (cross(v,n)*dot(s,dx)+cross(n,u)*dot(s,dy)) / max(1e-20,dot(n,n));
            float2 slope = TransformWorldVectorToTangent(Parameters.TangentToWorld,world).xy;
            return normalize(float3(Base.xy*1.48 + .63*Fine.xy + .98*slope, max(.26,Base.z)));
        """, Base=relief, Fine=fine, PositionCM=position, Pos=inputs["WorldCM"], Eye=inputs["Eye"],
             Rock=map_texture(mat, SCENE / data["normal"], 985, "NORMAL"))
    if solid:
        # The distant belt and collision bodies both use opaque basalt.
        # Only the orbital batches supply a custom brightness per rock.
        shade = node(mat, "PerInstanceCustomData", -1540, 430, const_default_value=1.)
        inputs["Shade"] = node(mat, "VertexInterpolator", -1210, 430)
        connect(shade, inputs["Shade"], "")
        code += "stone *= max(Shade,.18);"
    channels["BASE_COLOR"] = custom(mat, -520, code + """
        return stone * lerp(1.,.31,smoothstep(.22,2.9,reach));
    """, **inputs)
    channels["ROUGHNESS"] = custom(mat, 110, "return Detail.z;", 1, Detail=detail)
    channels["EMISSIVE_COLOR"] = custom(mat, -160, """
        float d = distance(PositionCM,Eye) * .00001;
        return float3(.007,.021,.039)*(1.-exp2(-max(d-.11,0.)*1.17));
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
        return Paint.rgb * (Paint.rgb * Lamp * 11.6 + spill*.66);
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
                 SunDirection=node(mat, "VectorParameter", -930, -750, parameter_name="SunDirection",
                                   default_value=ue.LinearColor(-.35, -.823, .45, 0)),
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
        float3 offset = N-Eye*dot(Eye,N);
        float r2 = dot(offset,offset);
        float y = dot(offset,float3(0,0,1));
        float bloom = .58*exp2(-9.*r2)+.09*exp2(-4.*r2);
        float streak = exp2(-abs(y)*62.-r2*6.)*saturate(Tint.r*1.12-.12);
        float bulb = 19.*exp2(-195.*r2);
        float pulse = lerp(1.,.72+.35*cos(3.4*Clock),saturate(1.-Tint.g*5.));
        return Tint.rgb*(bulb+bloom+streak)*pulse*(1.-smoothstep(.35,1.,r2));
    """, N=node(mat, "PixelNormalWS", -1150, -205), Eye=node(mat, "CameraVectorWS", -1150, 50),
        Tint=node(mat, "VectorParameter", -1150, -410, parameter_name="Tint"),
        Clock=node(mat, "Time", -1150, 240))
    finish(mat, EMISSIVE_COLOR=beacon)
    mat = material("M_Aperture", unlit=True, additive=True)
    mat.set_editor_property("two_sided", True)
    code = """
        float2 p = UV * 2. - 1.;
        float r = length(p);
        float a = atan2(p.y,p.x) * .159155;
        // Integer angular periods keep the two ends of the spiral joined.
        float2 polar = float2(a*3.-Clock*.046+r*.67, r*.82-Clock*.052);
        float lod = max(0.,log2(max(.001,512.*fwidth(r))));
        float grain = Texture2DSampleLevel(Vapour,VapourSampler,polar,lod).r;
        float churn = Texture2DSampleLevel(Vapour,VapourSampler,polar*2.+grain*.18+Clock*.036,lod+.7).r;
        float thread = Texture2DSampleLevel(Vapour,VapourSampler,polar*4.+churn*.085,lod+1.6).r;
        float flow = .52*grain+.31*churn+.17*thread;
        float filament = exp2(-92.*abs(r-.81+.26*(flow-.5)));
        float arc = exp2(-110.*abs(r-.927+.04*(grain-.5)));
        float3 plasma = lerp(float3(.018,.014,.078),float3(.025,.56,1.1),smoothstep(.2,.87,r));
        plasma *= (.21+pow(flow,3.)*3.1)*smoothstep(.06,.68,r);
        float3 light = float3(.28,2.75,4.9)*(arc+filament*flow*.86);
        light += float3(.23,.48,.96)*exp2(-49.*r*r);
        return (light+plasma)*saturate(22.*(1.-r));
    """
    flash = custom(mat, 0, code, UV=node(mat, "TextureCoordinate", -1130,-300),
                   Clock=node(mat, "Time", -1130,-100),
                   Vapour=map_texture(mat, SCENE / "vapour.png", 220, "MASKS"))
    finish(mat, EMISSIVE_COLOR=flash)

    # Shade the exit face only. Analytic entry/exit keeps the bank visible
    # from inside it. Clip the integration at opaque geometry in ray space.
    mat = material("M_Dust", unlit=True, additive=True)
    mat.set_editor_property("two_sided", True)
    mat.set_editor_property("disable_depth_test", True)
    code = """
        if (Side>0.) return 0.;
        float3 o = (Eye-Centre.rgb)/Radii.rgb;
        float3 v = normalize(Pos-Eye)/Radii.rgb;
        float speed = length(v);
        float3 dir = v/speed;
        float t = -dot(o,dir);
        float3 closest = o + t*dir;
        float span = sqrt(saturate(1.-dot(closest,closest)));
        float start = max(0.,t-span);
        float end = min(t+span,Opaque*speed*(length(Pos-Eye)/max(1.,Depth)));
        if (end<=start) return 0.;
        float column = 0.;
        [unroll] for (int i=0;i<4;i++)
        {
            float3 p = o + lerp(start,end,(i+.5)*.25)*dir;
            float2 uv = float2(.56*p.x-p.y,p.z-.37*p.x)+Centre.yz*.000013;
            float n = Texture2DSampleLevel(Vapour,VapourSampler,uv*.47,1.).r;
            float w = Texture2DSampleLevel(Vapour,VapourSampler,uv*1.31+n*.19,2.).r;
            float depth = saturate(1.-dot(p,p));
            column += depth*depth * (.28+1.5*n*w);
        }
        return Tint.rgb * column * (end-start)*.26;
    """
    fog = custom(mat, 0, code, Eye=node(mat, "CameraPositionWS", -1100, -680),
                 Side=node(mat, "TwoSidedSign", -1100, -890),
                 Pos=node(mat, "WorldPosition", -1100, -515), Depth=node(mat, "PixelDepth", -1100, -370),
                 Opaque=node(mat, "SceneDepth", -1100, -165),
                 Centre=node(mat, "VectorParameter", -1100, 40, parameter_name="Centre"),
                 Radii=node(mat, "VectorParameter", -1100, 240, parameter_name="Radii",
                            default_value=ue.LinearColor(1,1,1,1)),
                 Tint=node(mat, "VectorParameter", -1100, 450, parameter_name="Tint"),
                 Vapour=map_texture(mat, SCENE / "vapour.png", 680, "MASKS"))
    finish(mat, EMISSIVE_COLOR=fog)


def vent():
    # Short jets of coolant at the torn edges of the frigate. Project into
    # an ellipsoid aligned with the breach, then advect noise down its axis.
    mat = material("M_Vent", unlit=True, additive=True)
    code = """
        float3 x = normalize(Axis.rgb);
        float3 y = normalize(cross(float3(0,0,1),x));
        float3 z = cross(x,y);
        float3x3 basis = float3x3(x,y,z);
        float3 inv = float3(2.,5.,5.)/Extent;
        float3 p = mul(basis,Pos-Center)*inv;
        float3 v = mul(basis,-Eye)*inv;
        float front = length(Pos-Camera)/max(1.,Depth);
        float path = min(max(0.,(Opaque-Depth)*front),max(0.,-2.*dot(p,v)/dot(v,v)));
        float column = 0.;
        [unroll] for (int i=0; i<6; i++)
        {
            float3 q = p+v*path*((i+.5)/6.);
            float t = saturate(.5+.5*q.x);
            float2 uv = float2(1.7*t-Clock*.21, .53*q.y+.29*q.z);
            float puff = Texture2DSampleLevel(Vapour,VapourSampler,uv,1.3).r;
            float swirl = Texture2DSampleLevel(Vapour,VapourSampler,uv*3.1+.21*puff+q.z*.38,2.).r;
            float width = .057+t*(.44+.48*puff);
            float density = exp2(-dot(q.yz,q.yz)/(width*width));
            column += density*saturate(1.-dot(q,q))*pow(1.-t,2.)*(.06+puff*swirl);
        }
        return Tint.rgb * column * path/Extent * smoothstep(0.,.36,Depth/Extent);
    """
    fog = custom(mat, 0, code, Pos=node(mat, "WorldPosition", -1100, -850),
                 Center=node(mat, "ObjectPositionWS", -1100, -650),
                 Camera=node(mat, "CameraPositionWS", -1100, -450),
                 Eye=node(mat, "CameraVectorWS", -1100, -250),
                 Depth=node(mat, "PixelDepth", -1100, -90), Opaque=node(mat, "SceneDepth", -1100, 40),
                 Axis=node(mat, "VectorParameter", -1100, 210, parameter_name="Axis",
                           default_value=ue.LinearColor(1,0,0,0)),
                 Extent=node(mat, "ScalarParameter", -1100, 430, parameter_name="Extent", default_value=100.),
                 Tint=node(mat, "VectorParameter", -1100, 680, parameter_name="Tint"),
                 Clock=node(mat, "Time", -1100, 850),
                 Vapour=map_texture(mat, SCENE / "vapour.png", 1060, "MASKS"))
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
        # Measure the wave on the actual curved surface. Small conductive
        # cells light up briefly as it passes and leave the hull visible.
        code = """
        float3 n = normalize(N);
        float3 h = normalize(Hit.rgb);
        float3 u = normalize(cross(h,abs(h.z)<.94 ? float3(0,0,1) : float3(0,1,0)));
        float2 p = float2(dot(n,u),dot(n,cross(h,u)));
        float d = length(n-h);
        // Same pitch as the pieces released by ScatterShield.
        float2 q = p*4.15;
        float2 stepXY = float2(1.,1.73205);
        float2 a = q-stepXY*round(q/stepXY);
        float2 b = q-stepXY*(floor(q/stepXY)+.5);
        float2 cell = dot(a,a)<dot(b,b) ? a : b;
        float seed = frac(sin(dot(q-cell,float2(34.56,13.74)))*236.42);
        cell = abs(cell);
        float seam = smoothstep(.448,.497,max(cell.x,dot(cell,float2(.5,.866025))));
        float pulse = d-1.6*Age-.021*sin(p.x*19.+sin(p.y*36.));
        float wave = exp2(-54.*abs(pulse));
        float wake = exp2(-9.*abs(pulse+.09));
        float rim = pow(1.-saturate(dot(n,normalize(Eye))),4.);
        float arc = .5+.5*sin(p.x*9.+p.y*6.+sin(15.*p.y)-Age*7.);
        float contactGlow = exp2(-14.*d*d) * (1.-smoothstep(.16,.68,Age));
        float charge = .067*rim*(.63+arc) + wave*(.055+.065*arc) + wake*.054*seed;
        float3 light = Tint.rgb*charge + float3(.35,.76,1.)*wave*wave*.56;
        light += float3(.38,1.,1.62)*contactGlow*(.045+seam*(.78+seed));
        return light * (1.-smoothstep(.23,1.,Age));
        """
        glow = custom(mat, 0, code, Tint=tint, Age=age, N=node(mat, "PixelNormalWS", -950, 180),
                      Eye=node(mat, "CameraVectorWS", -950, 335),
                      Hit=node(mat, "VectorParameter", -950, 490, parameter_name="Hit",
                               default_value=ue.LinearColor(-1, 0, 0, 0)))
    else:
        mat.set_editor_property("two_sided", True)
        glow = custom(mat, 0, """
            float2 p = LocalCM.xy*.01;
            float x = p.x+.5;
            float travel = x - Age*1.65;
            float surge = exp2(-82.*travel*travel);
            float w = p.y/(.78+.38*surge+.24*(1.-Age));
            // Integrate the bright line over the pixel footprint at long range.
            float footprint = min(.4, fwidth(w));
            float width = sqrt(.0018+.14*footprint*footprint);
            float core = exp2(-w*w/(width*width))*.042/width;
            float sheath = exp2(-94.*w*w)+.14*exp2(-26.*w*w);
            float3 light = Tint.rgb*sheath + float3(7.,9.,10.)*core;
            return light*(.86+.84*surge)*(1.-smoothstep(.16,1.,Age))*saturate(30.*(1.-x));
        """, Tint=tint, Age=age, LocalCM=local_position(mat, False))
    finish(mat, EMISSIVE_COLOR=glow)


def ejecta_materials():
    mat = material("M_ShieldCell", unlit=True, additive=True)
    mat.set_editor_property("two_sided", True)
    MAT.set_base_material_usage(mat, ue.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES)
    charge = node(mat, "VertexInterpolator", -1060, 100)
    connect(node(mat, "PerInstanceCustomData", -1400, 100, const_default_value=0.), charge, "")
    glow = custom(mat, 0, """
        float2 p = abs(LocalCM.xy)*.02;
        float d = max(p.x,dot(p,float2(.5,.866025)));
        float edge = max(.035,fwidth(d));
        float mask = saturate(.5+(.839-d)/edge);
        float border = saturate(.5+(d-.736)/edge);
        return mask*Charge*(float3(.012,.068,.14)+border*float3(.38,.95,1.36));
    """, Charge=charge, LocalCM=local_position(mat, False))
    finish(mat, EMISSIVE_COLOR=glow)

    mat = material("M_Tracer", unlit=True, additive=True)
    MAT.set_base_material_usage(mat, ue.MaterialUsage.MATUSAGE_INSTANCED_STATIC_MESHES)
    heat = particle_heat(mat)
    mat.set_editor_property("two_sided", True)
    glow = custom(mat, 0, """
        float2 p = LocalCM.xy*.02;
        float t = saturate(.5+.5*p.x);
        float y = p.y/(.58+.42*t);
        float trail = t*t*saturate((1.-t)*17.);
        float head = exp2(-215.*(t-.88)*(t-.88));
        float core = exp2(-25.*y*y);
        float heat = abs(Heat);
        float3 body = Heat<0. ? float3(.08,1.95,5.9) : float3(5.2,.18+1.67*heat*heat,.038);
        float3 tip = Heat<0. ? float3(1.,2.,3.) : float3(4.,2.,.45);
        return heat*(body*(trail*2.+head)*(.31*exp2(-6.*y*y)+core) + tip*core*head*heat);
    """, Heat=heat, LocalCM=local_position(mat, False))
    finish(mat, EMISSIVE_COLOR=glow)


def particle_heat(mat):
    value = node(mat, "PerInstanceCustomData", -1400, 100, const_default_value=0.)
    heat = node(mat, "VertexInterpolator", -1060, 100)
    connect(value, heat, "")
    return heat


def fragment_material():
    mat = material("M_Spall")
    heat = particle_heat(mat)
    # DestructionVfx.hull_fragment marks torn faces, painted plate
    # and exposed bevels with separate vertex colour channels.
    usage(mat)
    mask = node(mat, "VertexColor", -930, -210)
    glow = custom(mat, 0, """
        return float3(4.5,.15+.87*Heat*Heat,.018)*Mask.r*Heat*Heat;
    """, Heat=heat, Mask=mask)
    paint = custom(mat, -320, """
        return float3(.025,.027,.03) + Mask.g*float3(.32,.048,.03) + Mask.b*.3;
    """, Mask=mask)
    return finish(mat, BASE_COLOR=paint, ROUGHNESS=number(mat, .39, 320),
                  METALLIC=number(mat, .71, 490), EMISSIVE_COLOR=glow)


def detonation():
    mat = material("M_Strike", unlit=True, additive=True)
    mat.set_editor_property("two_sided", True)
    glow = custom(mat, 0, """
        float2 p = LocalCM.xy*.02;
        float r = length(p);
        float a = atan2(p.y,p.x);
        float ribs = .5+.5*sin(9.*a+sin(7.*a+Age*4.));
        float front = exp2(-94.*abs(r-.84-.009*ribs));
        float glare = exp2(-112.*r*r);
        float streak = exp2(-77.*abs(p.y)-6.*p.x*p.x);
        float flash = (glare+streak)*exp2(-Age*(3.7+Kill*8.));
        float3 light = flash*(Tint.rgb*5.+float3(1.7,1.5,1.3));
        light += Kill*front*(.012+.073*ribs)*float3(1.9,.61,.16);
        return light*(1.-Age)*saturate((1.-r)*11.);
    """, LocalCM=local_position(mat, False),
        Age=node(mat, "ScalarParameter", -900, -400, parameter_name="Age"),
        Tint=node(mat, "VectorParameter", -900, -190, parameter_name="Tint"),
        Kill=node(mat, "ScalarParameter", -900, 20, parameter_name="Kill"))
    finish(mat, EMISSIVE_COLOR=glow)

    # Offset, expanding plumes have an opaque soot component, so bright
    # scenery behind a destroyed ship does not wash out the cooling phase.
    mat = material("M_Detonation", unlit=True, additive=True)
    mat.set_editor_property("blend_mode", ue.BlendMode.BLEND_TRANSLUCENT)
    mat.set_editor_property("two_sided", True)
    cloud = custom(mat, 0, """
        float2 p = LocalCM.xy*.02;
        float2 uv = p*.32 + Seed.xy;
        float n = Texture2DSample(Vapour,VapourSampler,uv-Age*.12).r;
        float w = Texture2DSample(Vapour,VapourSampler,uv*2.7+.19*n+Age*.1).r;
        float fine = Texture2DSample(Vapour,VapourSampler,uv*5.8+w*.14).r;
        float curl = Texture2DSample(Vapour,VapourSampler,uv*14.1+fine*.15-Age*.2).r;
        float turbulence = .48*n+.29*w+.15*fine+.08*curl;
        float radius = length(p);
        float density = .67-radius + (turbulence-.5)*1.43;
        float heat = saturate(.74+.61*density+(w-.5)*1.34+.42*(fine-.5)-Age*1.94);
        float3 soot = float3(.032,.036,.047)*(.16+1.6*turbulence);
        float3 flame = float3(3.9,.94,.035)*pow(heat,3.) + float3(3.3,2.5,.56)*pow(heat,8.);
        float alpha = smoothstep(-.19,.25,density)*saturate((1.-radius)*6.);
        alpha *= (1.-smoothstep(.26,1.,Age))*smoothstep(0.,.045,Age);
        alpha *= saturate((Opaque-Depth)*.009)*smoothstep(100.,520.,Depth);
        return float4(soot+flame,alpha*.79);
    """, 4, LocalCM=local_position(mat, False), Seed=node(mat, "VectorParameter", -980, -640, parameter_name="Tint"),
        Age=node(mat, "ScalarParameter", -980, -430, parameter_name="Age"),
        Vapour=map_texture(mat, SCENE / "vapour.png", -220, "MASKS"),
        Opaque=node(mat, "SceneDepth", -980, 80), Depth=node(mat, "PixelDepth", -980, 310))
    finish(mat, EMISSIVE_COLOR=custom(mat, 280, "return Plume.rgb;", Plume=cloud),
           OPACITY=custom(mat, 510, "return Plume.a;", 1, Plume=cloud))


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
        float diamonds = .5+.5*cos(t*24.-Clock*8.);
        float w = lerp(15.,3.,t) * (1.-.21*diamonds);
        float core = exp2(-2.2*r*r/(w*w));
        float haze = exp2(-.45*r*r/(w*w));
        float fade = (1.-t)*(1.-t);
        float3 light = float3(.046,.62,2.4)*haze + float3(1.7,5.2,7.)*core*(1.+diamonds)*fade;
        // A persistent glow on the grille anchors long plumes at steep angles.
        float3 nozzle = p - v * dot(v,p);
        float base = exp2(-dot(nozzle,nozzle)/85.);
        float power = lerp(.097,1.,smoothstep(46.,230.,Extent));
        return power * (light * fade + float3(.72,2.4,5.)*base) * smoothstep(0.,.22,dot(N,v));
    """
    glow = custom(mat, 0, code, Pos=node(mat, "WorldPosition", -950, -570),
                  Clock=node(mat, "Time", -950, -770),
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
    groups = json.loads((SCENE / "map1.json").read_text(encoding="utf-8"))["groups"]
    opaque_rocks = {g["mesh"].removesuffix("Far") for g in groups if g["kind"] in {"physical", "belt"}}
    skies()
    vent()
    motes()
    cache = {}
    station = docks()
    ejecta_materials()
    spall = fragment_material()
    for name, sections in catalog.items():
        slots = []
        for i, data in enumerate(sections):
            style = data.get("style")
            if style == "spall":
                slots.append(spall)
                continue
            if name == "Outpost" or style == "station":
                slots.append(station)
                continue
            key = json.dumps(data, sort_keys=True)
            if key not in cache:
                factory = basalt if style == "basalt" else dressing if style else surface
                cache[key] = factory(f"M_{name}_{i}", data)
            if name in opaque_rocks and i == 0:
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
