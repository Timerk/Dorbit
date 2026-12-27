// UE material Custom expression. Directions use X forward and Z up.
// Sample the wrap seam with explicit derivatives so the nebula keeps its detail.
float3 ray = normalize(-ViewDir);
float2 pano = float2(atan2(ray.y, ray.x) * 0.15915494 + 0.5, acos(clamp(ray.z,-1,1)) * 0.31830989);
float2 dx = ddx(pano), dy = ddy(pano);
dx.x -= round(dx.x);
dy.x -= round(dy.x);
float3 gas = Texture2DSampleGrad(Nebula, NebulaSampler, pano, dx, dy).rgb;
// Warp the painted panorama with a second layer of filament noise. Keep a
// deep black window on the approach and compress the brightest clouds.
float2 wisps = float2(ray.y - ray.z*.72,ray.z+.36*ray.x);
float swirl = Texture2DSample(NoiseMap,NoiseMapSampler,wisps*.63).r;
float dust = Texture2DSample(NoiseMap,NoiseMapSampler,wisps*1.7+swirl*.16).r;
float stria = Texture2DSample(NoiseMap,NoiseMapSampler,wisps*float2(2.6,6.)+dust*.17).r;
float haze = .11 + .28 * smoothstep(.18,.88,length(ray.yz));
float3 tint = lerp(float3(.40,.73,1.03),float3(.83,.46,.74), smoothstep(.22,.96,ray.z));
float grit = Texture2DSample(NoiseMap,NoiseMapSampler,wisps*7.9+stria*.17).r;
float filaments = smoothstep(.2,.8,.58*stria+.32*dust+.1*grit);
float3 sky = float3(.001,.002,.006) + haze * gas * tint * (.16+1.3*filaments);
float band = exp(-8.*abs(ray.z - .54*ray.y + (swirl-.5)*.49 + .11));
sky += float3(.005,.029,.061)*band*pow(saturate(stria*1.37),2.3)*(.26+swirl);
sky *= .42+.68*smoothstep(.15,.65,stria+gas.g);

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
    sky += glint * lerp(float3(.45,.72,1.),float3(1.,.77,.5),h.y) * (.047+3.1*pow(h.x,15));
}

float3 sun = normalize(float3(-.612372,-.612372,.5));
float mu = saturate(dot(sun,ray));
float2 star = float2(dot(ray,normalize(float3(1,-1,0))), dot(ray,normalize(float3(.5,.5,1.224744))));
float spoke = atan2(star.y,star.x);
float corona = .84 + .07*cos(17.*spoke) + .09*cos(43.*spoke+sin(23.*spoke));
sky += float3(1.,.79,.56) * (.135*pow(mu,14.) + corona*2.7*pow(mu,420.) +
        32.*smoothstep(.99989,.99993,mu) + .6*exp(-abs(star.y)*170.)*pow(mu,53.));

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
    float light = saturate(dot(n,sun)+.35*(slope-.16));
    sky = (.011+slope*.46)*(.036+light)*float3(.83,.88,1.) + float3(.003,.007,.018);
}

// Solve the ocean world's limb in the unscaled backdrop coordinate system.
float3 center = PlanetOffset.rgb;
float radius = 1300.;
float along = dot(center,ray);
float3 radial = along*ray - center;
float altitude = length(radial) - radius;
float dusk = smoothstep(-.21,.48,dot(radial/radius,sun));
float3 air = float3(.061,.34,.86) * (.08+dusk);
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
        float spec = ocean * pow(saturate(dot(reflect(ray,n),sun)),95.);
        // A broad weather front with finer broken clouds. Shift the shadow
        // toward the sun so the clouds sit above the coastline.
        float2 uvCloud = uv*float2(9.,6.);
        float warp = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud*float2(.66667,.5),mip).r;
        float bend = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud.yx+.38,mip).r;
        uvCloud += .18 * float2(warp-.5,bend-.5) + float2(.06*sin(uv.y*53.),0.);
        float cl = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud,mip).r;
        float shadow = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud+float2(-.008,.014),mip).r;
        float fine = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud*4.,mip+.6).r;
        float veil = Texture2DSampleLevel(NoiseMap,NoiseMapSampler,uvCloud*11.,mip+1.6).r;
        float cloud = smoothstep(.35,.68,.54*cl+.16*warp+.21*fine+.09*veil);
        float3 cloudLight = float3(.67,.75,.86)*(.65+.45*fine) +
                            float3(1.,.73,.54)*saturate(cl-shadow)*.9;
        float3 base = lerp(paint * (.84-.55*smoothstep(.37,.75,shadow)),cloudLight,cloud);
        float3 day = base * (1.29*saturate(diffuse)+.009) + spec*float3(.78,.89,1.)*(1.-cloud);
        float night = smoothstep(.04,.18,paint.r) * (1.-ocean) * (1.-cloud) * (1.-smoothstep(-.22,.05,diffuse));
        float2 block = floor(uv*float2(4200,2100));
        float city = frac(52.982*frac(dot(block,float2(.06711,.005837))));
        float power = night * smoothstep(.57,.74,warp) * pow(city,14.) * saturate(1.-mip*.47);
        float3 dawn = float3(.29,.067,.015)*exp(-17.*abs(diffuse))*pow(1.-grazing,2.);
        sky = day + power*float3(.97,.51,.17) + dawn + air*pow(1.-grazing,3.8) +
              float3(.016,.052,.13)*saturate(diffuse+.1);
    }
    sky += air * (.81*exp(-abs(altitude)/10.) + .13*exp(-abs(altitude)/36.));
}
return sky;
