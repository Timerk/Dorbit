// UE material Custom expression. Directions use X forward and Z up.
// Sample the wrap seam with explicit derivatives so the nebula keeps its detail.
float3 ray = normalize(-ViewDir);
float2 pano = float2(atan2(ray.y, ray.x) * 0.15915494 + 0.5, acos(clamp(ray.z,-1,1)) * 0.31830989);
float2 dx = ddx(pano), dy = ddy(pano);
dx.x -= round(dx.x);
dy.x -= round(dy.x);
float3 gas = Texture2DSampleGrad(Nebula, NebulaSampler, pano, dx, dy).rgb;
// Keep dark space around the playable corridor and concentrate the gas at the edges.
float haze = .055 + .23 * smoothstep(.16, .95, length(ray.yz));
float3 tint = lerp(float3(.55, .91, 1.), float3(1., .48, .96), smoothstep(-.4,.75,ray.z));
float3 sky = float3(.0015, .003, .008) + haze * (gas * tint + gas.bgr * float3(.12,.03,.02));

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

float3 sun = normalize(float3(-.52,-.72,.46));
float mu = saturate(dot(sun,ray));
sky += float3(1.,.83,.62) * (.06*pow(mu,14.) + .42*pow(mu,1200.) + 26.*smoothstep(.99989,.99993,mu));

// Analytic planet, solved in metres relative to the camera. The air limb
// extends beyond the terrain disc and shares the station's light direction.
float3 center = PlanetOffset.rgb;
float radius = 1300.;
float along = dot(center,ray);
float3 radial = along*ray - center;
float altitude = length(radial) - radius;
float dusk = saturate(dot(radial/radius,sun) + .36);
float3 air = float3(.09,.43,.98) * dusk;
if (along>0 && altitude<180.)
{
    if (altitude<0.)
    {
        float3 n = normalize(radial - ray*sqrt(max(0.,radius*radius-dot(radial,radial))));
        float2 uv = float2(.66 + atan2(n.y,n.x)*.15915494, acos(clamp(n.z,-1,1))*.31830989);
        float grazing = saturate(dot(n,-ray));
        float mip = max(0.,log2(max(.001,footprint * along * .16/max(.04,grazing))));
        float3 paint = Texture2DSampleLevel(Surface,SurfaceSampler,uv,mip).rgb;
        float diffuse = dot(n,sun);
        float ocean = smoothstep(.01,.12,paint.b-paint.r);
        float spec = ocean * pow(saturate(dot(reflect(ray,n),sun)),90.);
        float3 day = paint * (1.65*saturate(diffuse)+.018) + spec*float3(.75,.85,1.);
        float3 scatter = air * pow(1.-grazing,3.);
        sky = day + scatter + float3(.022,.08,.19)*saturate(diffuse+.1);
    }
    sky += air * exp(-abs(altitude)/14.) * .84;
}
return sky;
