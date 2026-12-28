// Project in instance space in metres. The three scales let a rock retain
// its chipped faces as the fine grain disappears into the distance.
float3 p = PositionCM*.01;
float3 dx = ddx(p), dy = ddy(p);
float3 w = abs(normalize(cross(dx,dy)));
w *= w;
w *= w;
w /= max(.001,w.x+w.y+w.z);
float3 small = p/8.7;
float grain = Texture2DSample(Stone,StoneSampler,small.yz).r*w.x
            + Texture2DSample(Stone,StoneSampler,small.xz).r*w.y
            + Texture2DSample(Stone,StoneSampler,small.xy).r*w.z;
// Turn the coarse sample off axis so broad veins don't align with the grit.
float3 q = p/113.;
float2x2 rotate = float2x2(.8,.6,-.6,.8);
float strata = Texture2DSample(Stone,StoneSampler,mul(rotate,q.yz)).r*w.x
             + Texture2DSample(Stone,StoneSampler,mul(rotate,q.xz)).r*w.y
             + Texture2DSample(Stone,StoneSampler,mul(rotate,q.xy)).r*w.z;
// Sampling the packed map at block scale preserves fracture edges several
// hundred metres out. The original cavities remain darker than exposed stone.
float3 u = p/46.;
float3 surface = Texture2DSampleGrad(Mask,MaskSampler,u.yz,dx.yz/67.,dy.yz/67.).rgb*w.x
               + Texture2DSampleGrad(Mask,MaskSampler,u.xz,dx.xz/67.,dy.xz/67.).rgb*w.y
               + Texture2DSampleGrad(Mask,MaskSampler,u.xy,dx.xy/67.,dy.xy/67.).rgb*w.z;
float fracture = 1.-smoothstep(.65,.97,surface.r);
float facet = smoothstep(.055,.108,strata);
float chips = smoothstep(.059,.102,grain);
float tone = (.40+.33*facet+.18*chips) * (1.-.56*fracture);
float rough = clamp(surface.g + .13*fracture - .12*chips, .64, .93);
return float3(grain*tone, facet, rough);
