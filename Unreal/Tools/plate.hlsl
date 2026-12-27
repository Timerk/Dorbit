// Faces carry their finish in UV0. Project the three stacked 4x4 panel
// atlases at a metric pitch, using continuous derivatives across tile edges.
float3 n = normalize(SmoothN);
float3 u = abs(n.z)>.92 ? float3(0,1,0) : normalize(cross(float3(0,0,1),n));
float3 v = cross(n,u);
float tag = floor(Panel.x * .5 + .01);
float deck = (abs(n.z) > .92 && tag==1.) ? 1. : 0.;
float atlas = deck > 0. ? 2. : (tag >= 4. ? 0. : 1.);
float2 metric = float2(dot(PositionCM,u),dot(PositionCM,v)) * .01;
float2 grid = metric / lerp(float2(6.8,5.1),float2(3.2,4.2),deck);
grid.x += floor(grid.y/2.)*.43;
float2 cell = floor(grid);
float3 h = frac(cell.xyx * float3(.1031,.11369,.13787));
h += dot(h,h.yzx + 19.19);
float2 id = frac((h.xx + h.yz)*h.zy);
float2 local = frac(grid);
float2 uv = (floor(4.*id) + .008 + local*.984)*.25;
uv.y = (uv.y + atlas)/3.;
float2 dx = ddx(metric)/float2(24.,62.);
float2 dy = ddy(metric)/float2(24.,62.);
float4 mask = Texture2DSampleGrad(Atlas,AtlasSampler,uv,dx,dy);
float2 relief = Texture2DSampleGrad(Relief,ReliefSampler,uv,dx,dy).ag * 2. - 1.;
float4 patina = Texture2DSample(Weather,WeatherSampler,metric*float2(.048,.025));
float2 edge = min(local,1.-local);
float reach = max(length(ddx(metric)),length(ddy(metric)));
float seam = (1.-smoothstep(.001,.008+reach*.08,min(edge.x,edge.y)))*(1.-smoothstep(.05,.4,reach));
float tone = (.71+.43*mask.g) * (.44+.56*mask.r) * (.91+.14*id.x);
tone *= 1.03 - .25*mask.b*patina.r - .12*patina.g - .5*seam;
return float4(relief * .83, tone, mask.a);
