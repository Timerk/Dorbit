// UE material Custom expression. Directions use X forward and Z up.
// Sample the wrap seam with explicit derivatives so the nebula keeps its detail.
float3 ray = normalize(-ViewDir);
float2 pano = float2(atan2(ray.y, ray.x) * 0.15915494 + 0.5, acos(clamp(ray.z,-1,1)) * 0.31830989);
float2 dx = ddx(pano), dy = ddy(pano);
dx.x -= round(dx.x);
dy.x -= round(dy.x);
float3 gas = Texture2DSampleGrad(Nebula, NebulaSampler, pano, dx, dy).rgb;
// A tilted galactic plane. Use different projections for the luminous band
// and its cold foreground dust, so no panorama seam cuts through the rift.
float height = dot(ray,normalize(float3(.12,-.56,1.)));
float2 p = float2(.89*ray.y+.44*ray.z-.26*ray.x,height);
float warpX = Texture2DSample(NoiseMap,NoiseMapSampler,p*.55+.37).r-.5;
float warpY = Texture2DSample(NoiseMap,NoiseMapSampler,p.yx*.72-.21).r-.5;
float2 q = p+float2(warpX,warpY)*.18;
float cloud = Texture2DSample(NoiseMap,NoiseMapSampler,q*1.4).r;
float fold = Texture2DSample(NoiseMap,NoiseMapSampler,q.yx*3.1+.095*cloud).r;
float tip = Texture2DSample(NoiseMap,NoiseMapSampler,q*7.3+.06*fold).r;
float dust = Texture2DSample(NoiseMap,NoiseMapSampler,q.yx*17.+.049*tip).r;
float grit = Texture2DSample(NoiseMap,NoiseMapSampler,q*43.+.035*dust).r;
float density = dot(float4(cloud,fold,tip,dust),float4(.48,.27,.15,.07))+.03*grit;
float ridge = height+.24*warpY+.088*(fold-.5)+.028*(tip-.5);
float milky = exp2(-9.*abs(ridge))*(.2+1.65*density);
float rift = smoothstep(.28,.65,density)*exp2(-24.*abs(ridge-.02));
float veil = 1.-.94*rift;
float hot = pow(saturate(density+.085),4.) * milky;
float3 tint = lerp(float3(.008,.066,.115),float3(.113,.058,.049),smoothstep(.15,.62,ray.z+warpX*.7));
float3 sky = float3(.0015,.0029,.007) + gas*float3(.065,.067,.054);
sky += tint * (milky*.57 + hot*2.7) + float3(.068,.123,.15)*hot*dust;
sky = sky*veil + float3(.004,.006,.012)*rift;

// Subpixel stars fade with the pixel footprint. Vary luminosity and temperature independently.
float footprint = max(length(ddx(ray)), length(ddy(ray)));
[unroll] for(int i=0; i<2; ++i)
{
    float freq = i == 0 ? 76 : 169;
    float3 cell = ray * freq;
    float3 h = frac(floor(cell) * float3(.1031,.1030,.0973));
    h += dot(h,h.yxz + 33.33);
    h = frac((h.xxy + h.yxx) * h.zyx);
    float d = length(frac(cell) - (.18 + .64*h));
    float size = max(.08, footprint*freq*.68);
    float glint = exp2(-3.8*d*d/(size*size)) * min(1.,.017/(size*size));
    float3 color = lerp(float3(.48,.74,1.),float3(1.,.71,.41),h.y);
    sky += glint * color * (.019+2.55*pow(h.x,21)) * (.63+milky)*veil;
    if (i==0)
        sky += color*exp2(-64.*d*d)*pow(h.x,65.)*.34*veil;
}

float3 sun = normalize(SunDirection.rgb);
float mu = saturate(dot(sun,ray));
float3 horizontal = normalize(cross(float3(0,0,1),sun));
float2 star = float2(dot(ray,horizontal), dot(ray,cross(sun,horizontal)));
float spoke = atan2(star.y,star.x);
float corona = .84 + .07*cos(17.*spoke) + .09*cos(43.*spoke+sin(23.*spoke));
sky += float3(1.,.74,.47) * (.16*pow(mu,8.) + corona*2.7*pow(mu,420.) +
        48.*smoothstep(.99989,.99993,mu) + .6*exp(-abs(star.y)*170.)*pow(mu,53.));

// Dusty lunar rock, with relief inferred from the mineral map.
float3 m = MoonOffset.rgb;
float mt = dot(m,ray);
float3 off = mt*ray-m;
if (mt>0. && dot(off,off)<78400.)
{
    float3 n = normalize(off - ray*sqrt(max(0.,78400.-dot(off,off))));
    float2 uv = float2(atan2(n.y,n.x)*.15915494,acos(clamp(n.z,-1,1))*.31830989);
    float3 ore = Texture2DSampleLevel(Moon,MoonSampler,uv,2.).rgb;
    float slope = dot(ore,float3(.3,.57,.13));
    float light = saturate(dot(n,sun)+.46*(slope-.16));
    sky = (.011+slope*.37)*(.036+light)*float3(1.,.91,.8) + float3(.003,.009,.021);
}

// Solve the ocean world's limb in the unscaled backdrop coordinate system.
float3 center = PlanetOffset.rgb;
float radius = 1300.;
float along = dot(center,ray);
float3 radial = along*ray - center;
float altitude = length(radial) - radius;
float dusk = smoothstep(-.21,.48,dot(radial/radius,sun));
float3 air = float3(.065,.42,.89) * (.042+dusk);
if (along>0 && altitude<240.)
{
    if (altitude<0.)
    {
        float3 n = normalize(radial - ray*sqrt(max(0.,radius*radius-dot(radial,radial))));
        float2 uv = float2(.66 + atan2(n.y,n.x)*.15915494, acos(clamp(n.z,-1,1))*.31830989);
        float grazing = saturate(dot(n,-ray));
        float mip = max(0.,log2(max(.001,footprint * along * .18/max(.04,grazing))));
        float3 paint = Texture2DSampleLevel(Surface,SurfaceSampler,uv,mip).rgb;
        float diffuse = dot(n,sun);
        float ocean = smoothstep(.01,.12,paint.b-paint.r);
        float spec = ocean * pow(saturate(dot(reflect(ray,n),sun)),74.);
        // A broad weather front with finer broken clouds. Shift the shadow
        // toward the sun so the clouds sit above the coastline.
        float2 uvCloud = uv*float2(12.,7.);
        float warp = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud*.5,mip).r;
        float bend = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud.yx*.25+.38,mip).r;
        uvCloud += .24 * float2(warp-.5,bend-.5) + float2(.074*sin(uv.y*53.),0.);
        float cl = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud,mip).r;
        float2 weather = uvCloud*3.+.16*cl;
        float shadow = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud+float2(.009,-.007),mip).r;
        float fine = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,weather,mip+.36).r;
        float curl = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,weather*3.+fine*.12,mip+1.2).r;
        float cirrus = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,weather*8.+curl*.14,mip+2.).r;
        float cover = smoothstep(.42,.677,.43*cl+.21*warp+.19*fine+.11*curl+.06*cirrus);
        float3 cloudLight = float3(.69,.78,.85)*(.52+.33*fine+.24*curl+.17*cirrus)
                           +float3(.95,.74,.56)*saturate(cl-shadow)*.9;
        float3 water = lerp(paint*float3(.53,.69,.78),float3(.008,.054,.107),ocean*.54);
        float3 base = lerp(water * (1.-.7*smoothstep(.42,.69,shadow)),cloudLight,cover);
        float3 day = base * (1.38*saturate(diffuse)+.008) + spec*float3(1.,.85,.57)*(1.-cover);
        float night = smoothstep(.04,.18,paint.r) * (1.-ocean) * (1.-cover) * (1.-smoothstep(-.22,.05,diffuse));
        float2 block = floor(uv*float2(4200,2100));
        float city = frac(52.982*frac(dot(block,float2(.06711,.005837))));
        float power = night * smoothstep(.51,.76,warp)*smoothstep(.34,.62,fine)
                    * (.034+pow(city,9.)) * saturate(1.-mip*.39);
        float3 dawn = float3(.11,.037,.012)*exp(-18.*abs(diffuse-.044))
                    *pow(1.-grazing,1.7)*(.32+.68*cover);
        sky = day + power*float3(.97,.47,.16) + dawn + air*pow(1.-grazing,3.2) +
              float3(.012,.062,.16)*saturate(diffuse+.12) + float3(.001,.004,.011);
    }
    sky += air * (1.28*exp(-abs(altitude)/7.) + .21*exp(-abs(altitude)/41.));
}
return sky;
