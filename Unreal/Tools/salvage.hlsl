// The frigate has collapsed UVs. Follow the staggered four-by-four plate
// course on the dominant projection of the freighter's triplanar texture.
float3 dp = abs(cross(ddx(PositionCM),ddy(PositionCM)));
float2 st = dp.z>max(dp.x,dp.y) ? PositionCM.xy : (dp.y>dp.x ? PositionCM.xz : PositionCM.yz);
float pitch = TileCM*.25;
float2 plate = st/pitch;
float pixel = max(.01,max(length(ddx(st)),length(ddy(st)))/pitch);
plate.x += .5 * (1.-step(.5,frac(plate.y*.5)));
float2 edge = abs(frac(plate)-.5);
float joint = .5-max(edge.x,edge.y);
float resolved = 1.-smoothstep(.12,.6,pixel);
float gap = saturate(.5+(.024-joint)/pixel)*min(1.,.048/pixel)*resolved;
float lip = saturate(.5+(.029-abs(joint-.06))/pixel)*min(1.,.058/pixel)*resolved;
float variation = frac(52.982*frac(dot(floor(plate),float2(.06711,.005837))));
float4 streak = Texture2DSample(Weather,WeatherSampler,st/float2(710.,2190.));
float4 grit = Texture2DSample(Weather,WeatherSampler,st/float2(340.,175.));
float soot = smoothstep(.34,.78,streak.g*.55+streak.r*.45);
float scour = smoothstep(.41,.78,grit.r*.5+grit.a*.27+streak.g*.45);
float wear = saturate(.46*lip + .25*scour + .11*grit.a)*(1.-gap);
float tone = (.92+resolved*(variation-.5)*.49+.21*grit.g-.49*soot)*(1.-.68*gap);
float rough = .297 + .32*soot + .17*(variation-.5)*resolved + .13*(grit.g-.5);
float height = pitch * (.011*lip - .025*gap) * (1.-smoothstep(.04,.18,pixel));
return float4(tone, wear, clamp(rough+.2*gap-.37*wear,.18,.77), height);
