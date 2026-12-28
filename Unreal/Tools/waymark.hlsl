// Waymark.mesh in UE centimetres. Fold port onto starboard and measure aft
// from the mesh origin. Both thrust axes run through (y,z) = (+/-101.6,10.7).
float aft = -PositionCM.x;
float span = abs(PositionCM.y);
float up = PositionCM.z;
float seam = 1000., bolt = 1000., tone = 1.;
float rough = lerp(Packed.g,.105+.46*Packed.g,smoothstep(.35,.8,Packed.b));
float yellow = smoothstep(.045,.19,Paint.r-Paint.b);
float cavity = 1.-Packed.r;

if (Armor > .5)
{
    // Isolate the baked yellow stripes from the blue enamel. Keep the
    // chevrons clear inside a clipped-corner avionics cover on the spine.
    rough = lerp(.12 + .38*Packed.g, .24 + .22*Packed.g, yellow);
    if (span < 41.)
    {
        if (aft > 111.)
        {
            float2 q = float2(abs(aft-179.), span);
            float hatch = max(max(q.x-37., q.y-21.), (q.x+q.y-51.)*.707);
            seam = min(abs(hatch), abs(aft-228.+.42*max(span-16.,0.)));
            bolt = length(q-float2(28.,16.8));
            tone = hatch < 0. ? 1.17 : (aft > 228. ? .65 : .89);
        }
        else
        {
            // The nose narrows forward of the canopy. Its two removable
            // fairings share the rake of the leading edge.
            float station = aft - .62*span;
            seam = min(abs(station+102.), abs(station+204.));
            seam = min(seam, min(abs(aft-58.), abs(aft+16.)));
            bolt = length(float2(abs(station+153.)-46., span-9.));
            tone = (station < -102. && station > -204.) ? .86 : 1.;
        }
    }
    else if (span > 124. && aft > 48. && up > -17. && abs(span-144.-.84*up) < 8.)
    {
        // Canted stabilizer, with a hinge following its swept leading edge.
        float hinge = aft - 1.26*up - 90.;
        seam = min(abs(hinge)*.65, abs(up-34.)*1.3);
        bolt = length(float2(hinge-7., abs(up-9.)-17.));
        tone = hinge < 0. ? .69 : 1.08;
    }
    else if (span > 65. && span < 138. && aft > -5.)
    {
        // Engine shoulder skins end at the two existing grille straps.
        // Wrap each joint down the side before stepping around the intake.
        float shoulder = abs(span-101.6);
        float run = aft + .48*max(0., 18.-up);
        seam = min(abs(run-36.), min(abs(run-134.),abs(run-184.)));
        float2 door = abs(float2(aft-85.,up-9.));
        float access = max(max(door.x-33.,door.y-9.), (door.x+door.y-37.)*.707);
        if (shoulder > 21.)
        {
            seam = min(seam,abs(access));
            bolt = length(door-float2(25.,5.));
        }
        tone = access < 0. && shoulder > 21. ? .70 : (run > 184. ? .78 : 1.07);
    }
    else
    {
        // Swept outboard wing skins and the recessed inboard wing roots.
        float spar = aft - 1.1*(span-143.);
        seam = min(abs(spar-76.), abs(spar+17.))*.7;
        if (span < 66.)
            seam = min(abs(aft-63.),abs(aft-158.+.5*(span-53.)));
        bolt = length(float2(spar-82.,abs(span-169.)-13.));
        tone = spar > 76. ? .83 : 1.;
    }
    tone = lerp(tone, 1.08, yellow);
}
else if (aft > 208. && span > 60. && span < 143. && up > -21.)
{
    // The eight faces of each drive collar split at the mitres. A second
    // pair of captive screws holds the long faces of the titanium bezel.
    float2 q = abs(float2(span-101.6,up-10.7));
    float joint = abs(q.x-q.y-10.)*.707;
    seam = min(joint,min(abs(aft-226.),abs(aft-260.)));
    if (aft > 266.)
    {
        bolt = min(length(q-float2(16.,26.)), length(q-float2(36.,8.)));
        tone = .90;
    }
    else
    {
        float along = q.x > q.y+10. ? q.y-8. : q.x-17.;
        bolt = length(float2(aft-219.,along));
        tone = aft < 226. ? .77 : (aft < 251. ? .53 : 1.06);
    }
    rough = .09 + .45*Packed.g;
}

// Filter in the direction across the cut so a grazing view of a long joint
// retains its silhouette. Lose the screw sockets before they start to alias.
float pixel = clamp(fwidth(seam), .12, 6.);
float cut = saturate((.48 + .5*pixel - seam)/pixel) * min(1.,.96/pixel);
float lip = saturate((.4 + .5*pixel - abs(seam-1.08))/pixel) * min(1.,.8/pixel);
float footprint = max(.15, fwidth(bolt));
float fade = 1.-smoothstep(1.3,3.8,footprint);
float seat = saturate(.5+(1.72-bolt)/footprint) * fade;
float fastener = saturate(.5+(1.26-bolt)/footprint) * fade;
float socket = saturate(.5+(.65-bolt)/footprint) * fastener;
float recess = max(cut, socket + seat-fastener);

// Burnish exposed bevels. Measure how rapidly the interpolated mesh normal
// turns per centimetre and let the authored occlusion suppress inside edges.
float bend = length(fwidth(Parameters.TangentToWorld[2])) / max(.1,length(fwidth(PositionCM)));
float polished = smoothstep(.08,.38,bend) * smoothstep(.65,.97,Packed.r);
float edge = lip*(.10 + .34*saturate(Packed.r-Packed.g)) + .66*fastener + .17*polished;
float metal = smoothstep(.4,.72,Packed.b);
// A brushed finish with exposed undercoat where the panels meet. Project
// along the dominant face, keeping wear fixed to the hull through a roll.
float3 dp = abs(cross(ddx(PositionCM),ddy(PositionCM)));
float2 st = dp.z>max(dp.x,dp.y) ? PositionCM.xy : (dp.y>dp.x ? PositionCM.xz : PositionCM.yz);
float4 dirt = Texture2DSample(Patina,PatinaSampler,st/float2(226.,144.));
float4 grit = Texture2DSample(Patina,PatinaSampler,st/float2(62.,34.));
float abrasion = smoothstep(.49,.81,grit.r*.46+dirt.g*.37+grit.a*.25);
float weather = smoothstep(.27,.76,.53*dirt.g+.47*dirt.r);
float wear = saturate((edge*metal + abrasion*(.17+.59*lip+.32*polished))*(1.-recess));
tone *= (.93+.16*grit.r-.25*weather) * lerp(1.,.71,Armor*(1.-yellow));
rough += .10*weather+.09*(grit.g-.5) - .08*polished;
tone *= (1.-.53*cavity) * (1.-.56*recess);
rough = lerp(rough + .22*recess, .18, wear);
float height = .055*lip - .18*cut - .12*seat + .06*fastener - .08*socket;
return float4(tone, wear, clamp(rough,.18,.84), height);
