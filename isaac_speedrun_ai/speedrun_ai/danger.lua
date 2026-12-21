-- Prepare moving hazards once per frame. All candidate inputs share the
-- same time intervals and use continuous relative motion inside each one.
local Danger = {}
local orbitModel=include("speedrun_ai.orbit")
local abs,min,max,sqrt,cos,sin=math.abs,math.min,math.max,math.sqrt,math.cos,math.sin
local times={2,4,6,8,11,14,21}
Danger.times=times
-- 114N E6JT, 5.1094. The projectile's velocity field is the mean.
-- The age at the end of a tick determines that tick's displacement.
local sine={}
for age=0,29 do sine[age]=1+sin(math.pi*age/15) end

local function closest(ax,ay,bx,by)
    local dx,dy=bx-ax,by-ay
    local d=dx*dx+dy*dy
    if d>0.00001 then
        local t=-(ax*dx+ay*dy)/d
        if t>=1 then return bx*bx+by*by end
        if t>0 then ax,ay=ax+t*dx,ay+t*dy end
    end
    return ax*ax+ay*ay
end

-- In the moving beam's local frame it is the fixed interval [0,length].
-- Test the strip and both endpoints. A player can cross the entire beam
-- between two samples, especially when it is rotating.
local function beamDistance(h,ax,ay,bx,by)
    local u,v=ax*h.ux+ay*h.uy,ay*h.ux-ax*h.uy
    local x,y=bx*h.vx+by*h.vy,by*h.vx-bx*h.vy
    local len=h.len
    if v*y<=0 and v~=y then
        local at=u+(x-u)*v/(v-y)
        if at>=0 and at<=len then return 0 end
    end
    local a=max(0,-u,u-len)
    local b=max(0,-x,x-len)
    return min(a*a+v*v,b*b+y*y,closest(u,v,x,y),closest(u-len,v,x-len,y))
end

local function distance(h,ax,ay,bx,by)
    if h.len then return beamDistance(h,ax,ay,bx,by) end
    local d=closest(ax,ay,bx,by)
    if h.radius then
        local far=max(ax*ax+ay*ay,bx*bx+by*by)
        if d>h.radius^2 then return (sqrt(d)-h.radius)^2 end
        if far<h.radius^2 then return (h.radius-sqrt(far))^2 end
        return 0
    end
    return d
end

local function beam(h,z,t0,t)
    if h.dx*h.dx+h.dy*h.dy<0.001 then return end
    local length=sqrt(h.len2)
    local dx,dy=h.dx/length,h.dy/length
    local a,b=h.turn*max(0,t0-(h.delay or 0)),h.turn*max(0,t-(h.delay or 0))
    z.ux,z.uy=dx*cos(a)-dy*sin(a),dy*cos(a)+dx*sin(a)
    z.vx,z.vy=dx*cos(b)-dy*sin(b),dy*cos(b)+dx*sin(b)
    z.len=length
end

function Danger.separation(h,x,y,u,v,t0,t)
    local z={radius=h.radius}
    if h.hazard=="beam" then beam(h,z,t0,t) end
    return distance(z,x-h.x-h.vx*t0,y-h.y-h.vy*t0,u-h.x-h.vx*t,v-h.y-h.vy*t)
end

-- Derive turn rate from two observations. This also handles curved
-- projectiles whose exact steering strength is not exposed to Lua.
local function track(h,old)
    if not old then return 0,1 end
    local d=old.vx*h.vx+old.vy*h.vy
    if d<=0.1 then return 0,1 end
    local turn=math.atan(old.vx*h.vy-old.vy*h.vx,d)
    if abs(turn)>0.21 or abs(turn)<0.001 then turn=0 end
    local accel=1
    if h.accelerating then
        accel=max(0.93,min(1.09,sqrt((h.vx^2+h.vy^2)/(old.vx^2+old.vy^2))))
    end
    return turn,accel
end

-- Some straight shots travel half their reported velocity. Require two
-- consecutive matching displacements on this shot, and drop the correction
-- immediately on a turn, a scripted speed change or a missing observation.
local function halfStep(h,old)
    if not old or h.sineAge or h.accelerating or h.changeIn then return false end
    if (h.vx-old.vx)^2+(h.vy-old.vy)^2>0.001 then return false end
    local speed2=h.vx^2+h.vy^2
    local dx,dy=2*(h.x-old.x)-h.vx,2*(h.y-old.y)-h.vy
    return speed2>=1 and dx*dx+dy*dy<=0.0025*speed2
end

-- A 96.0 can ride a charging 55.2 while reporting zero velocity.
-- Leave its raw velocity intact for aim and recording. Only combine
-- offsets for the same parent and child on adjacent logic ticks.
local function orbitPath(h,prev)
    local a=h.orbit
    local dx,dy=0,0
    if prev and prev.id==a.id and (h.x-prev.x)^2+(h.y-prev.y)^2<=24^2 then
        local u,v=a.dx-prev.dx,a.dy-prev.dy
        if u*u+v*v<=16^2 then dx,dy=u,v end
    end
    a.x,a.y=h.x,h.y
    h.pathX,h.pathY={},{}
    for _,t in ipairs(times) do
        local k=orbitModel[t]
        h.pathX[t]=h.x+k[1]*a.vx+k[2]*dx
        h.pathY[t]=h.y+k[1]*a.vy+k[2]*dy
    end
end

-- A 55.2 accelerates along one axis. Ordinary drift at ~4 units per
-- tick is not a charge. Reserve the exit ahead of the player's coast,
-- but stop the prediction at the room boundary and recheck each tick.
local function leechPath(s,h,old,a)
    local horizontal=abs(h.vx)>abs(h.vy)
    local along=horizontal and h.vx or h.vy
    local side=horizontal and h.vy or h.vx
    local dir=along<0 and -1 or 1
    local v=abs(along)
    if v<2 or abs(side)>max(1.5,0.35*v) then return end
    if v<5.5 then
        if not old or old.type~=h.type then return end
        local dv=v-dir*(horizontal and old.vx or old.vy)
        if dv<0.65 or dv>1.8 then return end
    end
    local start=horizontal and h.x or h.y
    local across=horizontal and h.y or h.x
    local origin=horizontal and a.x0 or a.y0
    local edge=origin+(horizontal and a.width-1 or a.size/a.width-1)*40
    local left=dir>0 and edge-20-h.r-start or start-origin-20-h.r
    if left<=0 then return end
    local p=s.p
    local gap=dir*((horizontal and p.x or p.y)-start)
    local offset=(horizontal and p.y or p.x)-across
    if gap>0 and gap<min(left+30,10*v+57) and abs(offset)<p.r+h.r+26 then
        s.chargeThreat=true
    end
    local distance,tick=0,0
    h.pathX,h.pathY={},{}
    for _,t in ipairs(times) do
        while tick<t do
            v=0.91*v+1.44
            distance,tick=min(left,distance+v),tick+1
        end
        local lead=start+dir*distance
        local cross=across+side*min(t,2)
        h.pathX[t],h.pathY[t]=horizontal and lead or cross,horizontal and cross or lead
    end
end

-- The moving Poky (44.1) accelerates toward a wall, then heads back
-- through the same lane. Do not plan a crossing through its rebound.
local function spikePath(h,a)
    local dx,dy=h.spikeDX,h.spikeDY
    if not ((abs(dx)<0.05 and abs(dy)>2) or (abs(dy)<0.05 and abs(dx)>2)) then return end
    local force=sqrt(dx*dx+dy*dy)
    if force>3 then return end
    dx,dy=dx/force,dy/force
    local speed=h.vx*dx+h.vy*dy
    if speed<1 then return end
    local x,y=h.x,h.y
    h.pathX,h.pathY={},{}
    local back=false
    for t=1,21 do
        speed=back and max(-5.5,speed-0.7) or 0.8*speed+force
        local u,v=x+speed*dx,y+speed*dy
        if not back and not a:free(u,v,h.r,nil,true) then
            for i=1,math.ceil(speed) do
                if not a:free(x+dx,y+dy,h.r,nil,true) then break end
                x,y=x+dx,y+dy
            end
            back,speed=true,-3.5
        else x,y=u,v end
        h.pathX[t],h.pathY[t]=x,y
    end
end

-- The long sweeping variant can already hit on the first shooting
-- frame. The short variant fires after a further 20 ticks. Cover both
-- windows and refresh on a new volley, without rotating the warning
-- with Isaac on every frame.
local function frailBeam(s,mem)
    local f,p=s.frail,s.p
    if not f then mem.frail=nil return end
    local lock=mem.frail
    if lock and (lock.id~=f.id or lock.last~=s.time-1) then lock=nil end
    for _,h in ipairs(s.hazards) do
        if h.steered and (h.x-f.x)^2+(h.y-f.y)^2<48^2 and (h.beamTimeout or 0)>0 then
            -- A live sweep has its own motion model. Start anticipating
            -- the next short pulse ten ticks after this one expires.
            mem.frail={id=f.id,last=s.time,nextAt=s.time+h.beamTimeout+10}
            return
        end
    end
    if not lock or s.time>=lock.nextAt then
        local x,y=p.x-f.x,p.y-f.y
        local scale=1320/max(1,sqrt(x*x+y*y))
        local at=s.time+(f.windup or 0)
        -- 8J7J G1EH: no visible ray in the first window, then a
        -- delayed pulse around tick 49. Reserve time to sidestep it.
        lock={id=f.id,dx=x*scale,dy=y*scale,at=at,nextAt=at+(f.windup and 29 or 50),early=f.windup~=nil}
        mem.frail=lock
    end
    lock.last=s.time
    if not lock.at then return end
    local age=s.time-lock.at
    if age>21 then return end
    s.urgent=true
    -- A silent charge can still acquire Isaac's new bearing during the
    -- stationary shoot pose. Keep sliding across this second line until
    -- a live beam replaces the warnings or the attack ends.
    if lock.early and age>=4 then
        if not lock.retryX then
            local x,y=p.x-f.x,p.y-f.y
            local scale=1320/max(1,sqrt(x*x+y*y))
            lock.retryX,lock.retryY=x*scale,y*scale
        end
        s.hazards[#s.hazards+1]={hazard="beam",sourceId=f.id,x=f.x,y=f.y,vx=0,vy=0,
            dx=lock.retryX,dy=lock.retryY,len2=1320^2,turn=0,r=24,weight=1.6,safeFor=max(0,16-age)}
    end
    s.hazards[#s.hazards+1]={hazard="beam",sourceId=f.id,x=f.x,y=f.y,vx=0,vy=0,
        dx=lock.dx,dy=lock.dy,len2=1320^2,turn=0,r=21,weight=1.8,safeFor=max(0,(lock.early and -3 or 16)-age)}
end

local function segment(list,h,p,ax,ay,bx,by,t0,t,r,margin,weight,reach)
    local shape=h.hazard
    local bound=r+margin
    if shape~="beam" and shape~="ring" then
        local extent=bound+reach
        if min(ax,bx)>p.x+extent or max(ax,bx)<p.x-extent
            or min(ay,by)>p.y+extent or max(ay,by)<p.y-extent then return end
    end
    local z={ax=ax,ay=ay,bx=bx,by=by,r=r,margin=margin,weight=weight,limit=bound^2}
    if shape~="beam" and shape~="ring" then
        z.left,z.top=min(ax,bx)-bound,min(ay,by)-bound
        z.right,z.bottom=max(ax,bx)+bound,max(ay,by)+bound
    end
    if shape=="beam" then beam(h,z,t0,t)
    elseif shape=="ring" then z.radius=h.radius end
    list[#list+1]=z
end

-- Integrate a constant turn in either direction. Reuse these coefficients
-- across enemies and candidate inputs. Keep the straight path at full weight.
local turnRate,turnHorizon=0.12,8
local forward,side={[0]=0},{[0]=0}
for _,t in ipairs(times) do
    if t>turnHorizon then break end
    forward[t]=sin(turnRate*t)/turnRate
    side[t]=(1-cos(turnRate*t))/turnRate
end

local function mayTurn(s,h,old)
    if not old or old.type~=h.type or old.variant~=h.variant or h.pathX or h.boom
        or h.hunter or h.orbit or h.roll or not s.attackWindows or not s.fight or s.build.melee then
        return false
    end
    local p,vx,vy=s.p,h.vx,h.vy
    -- A slow body cannot bend far enough to justify giving up another
    -- exit. Require a lateral shift of one player radius within eight ticks.
    local speed2=vx*vx+vy*vy
    if speed2*side[turnHorizon]^2<p.r^2 then return false end
    -- Two speculative arcs can discourage the only lateral escape. Keep
    -- that lane available when a pursuer can stay within one player radius
    -- of our full-speed retreat over the whole forecast.
    if h.chaser and speed2>=max(0,s.build.moveSpeed-p.r/turnHorizon)^2 then return false end
    -- A change in velocity sustained for six ticks displaces by 1+...+6.
    -- Reject a discontinuous observation, e.g. a teleport or a reused ID.
    return (vx-old.vx)^2+(vy-old.vy)^2 >= (p.r/21)^2
        and (h.x-old.x-vx)^2+(h.y-old.y-vy)^2 < p.r^2
        and (h.x-p.x)^2+(h.y-p.y)^2 < (p.r+h.r+210)^2
end

local function turnSegment(list,h,p,t0,t,r,margin,w,reach)
    local vx,vy=h.vx,h.vy
    local ax,ay=h.x+vx*forward[t0],h.y+vy*forward[t0]
    local bx,by=h.x+vx*forward[t],h.y+vy*forward[t]
    for sign=-1,1,2 do
        local a,b=sign*side[t0],sign*side[t]
        segment(list,h,p,ax-vy*a,ay+vx*a,bx-vy*b,by+vx*b,t0,t,r,margin,0.3*w,reach)
    end
end

-- A direct approach can close the remaining gap in less time than a
-- turn takes. Compare relative motion, including the player's momentum.
-- Exclude attacks already handled by a measured path or a death blast.
local function closingFast(p,h)
    if h.pathX or h.boom or not h.d or h.d>p.r+h.r+195 then return false end
    local u,v=2*p.vx-h.vx,2*p.vy-h.vy
    local speed2=u*u+v*v
    -- Fast player motion alone is not a dash by the other body.
    if speed2<=100 or h.vx*h.vx+h.vy*h.vy<6^2 then return false end
    local dx,dy=h.x-p.x,h.y-p.y
    local approach=u*dx+v*dy
    if approach<=0 then return false end
    local t=min(8,approach/speed2)
    return (dx-u*t)^2+(dy-v*t)^2 < (h.r+p.r+10)^2
end

-- Distinguish many parallel shots from a volley arriving from several
-- directions. Only the latter needs space to turn in more than one axis.
local function pressure(s)
    if not s.fight or s.build.melee or s.mom or s.withdraw or s.recovery or s.hunter then
        return false,false
    end
    local count,ux,uy=0,0,0
    for _,h in ipairs(s.hazards) do
        if h.hazard=="shot" then
            local speed=sqrt(h.vx*h.vx+h.vy*h.vy)
            if speed>0.1 then
                count=count+1
                ux,uy=ux+h.vx/speed,uy+h.vy/speed
            end
        end
    end
    return count>=2,count>=6 and ux*ux+uy*uy<(count*0.6)^2
end

function Danger.prepare(s,mem,cfg,arena)
    local p=s.p
    frailBeam(s,mem)
    -- CGWC 868X: a cooldown of 60 reached zero after 30 logic ticks.
    -- Infer the unit from consecutive samples. A new hit, a gap or a
    -- simulator that counts down by one must not inherit the conversion.
    local inv=p.inv
    if mem.invAt==s.time-1 and mem.inv-inv==2 then inv=inv/2 end
    mem.invAt,mem.inv=s.time,p.inv
    local prev=mem.projectilesAt==s.time-1 and mem.projectiles or {}
    local orbits=mem.projectilesAt==s.time-1 and mem.orbits
    mem.orbits=nil
    mem.projectiles,mem.projectilesAt={},s.time
    local base=(s.build.fragile and 15 or 11)*cfg.caution
    local speed=max(s.build.moveSpeed,2*abs(p.vx),2*abs(p.vy))
    local steps={{},{},{},{},{},{},{}}
    s.steps=steps
    s.volley,s.surrounded=pressure(s)
    -- Do not interrupt productive firing lanes for parallel volleys.
    local stalled=s.volley and (mem.dry or 0)>max(30,2*(s.build.delay or 0))
    s.followThrough=s.urgent and s.time%3==0 and (s.surrounded or stalled or not s.fight)
        and not s.hunter and not s.withdraw and not s.recovery and not s.mom
    s.rush,s.chased=false,false
    local moving,alternatives=0,0
    local tracks=mem.tracksAt==s.time-1 and mem.tracks
    for _,h in ipairs(s.hazards) do
        local kind=h.hazard
        local solid=kind=="slot" or kind=="exit" or kind=="avoid"
        local contact=kind=="body"
        local shot=kind=="shot"
        if h.steered then
            -- Some tracking lasers report zero RotationSpd even though
            -- their measured bearing changes every tick.
            local old=prev[h.id]
            if old and old.ray and h.turn==0 then
                local angle=math.atan(old.x*h.dy-old.y*h.dx,old.x*h.dx+old.y*h.dy)
                if abs(angle)<0.08 then h.turn,h.delay=angle,0 end
            end
            mem.projectiles[h.id]={ray=true,x=h.dx,y=h.dy}
        end
        if h.leech and arena and contact then
            leechPath(s,h,mem.tracksAt==s.time-1 and mem.tracks[h.id],arena)
        elseif h.spikeDX and arena and contact then
            spikePath(h,arena)
        elseif h.orbit then
            orbitPath(h,orbits and orbits[h.id])
            mem.orbits=mem.orbits or {}
            mem.orbits[h.id]=h.orbit
        end
        local r=h.r+p.r+(shot and 0.8 or 0)+(h.chaser and 5 or 0)
        if s.heart and kind=="beam" and h.type==EntityType.ENTITY_LASER and h.variant==1
            and (h.x-s.heart.x)^2+(h.y-s.heart.y)^2<55^2 then
            -- K1KC LTSZ: contact with a rotating beam at a measured
            -- centreline gap of ~32, outside the nominal 10+16.
            r=max(r,p.r+28)
            s.rotors=true
        end
        -- During an explosive charge the apparent exit along the wall
        -- can graze a fire between two samples. Allow for braking there.
        local crowdedFire=kind=="fire" and h.type==EntityType.ENTITY_FIREPLACE
            and s.bombLanes and s.chargeThreat
        if crowdedFire then r=r+6 end
        local margin=solid and 4 or base+(h.chaser and 17 or contact and 5 or 0)
        -- Stoney is solid but changes course on contact. Do not assume
        -- a gap will open because it would have crossed the room by t14.
        local stoney=solid and s.attackWindows and h.type==EntityType.ENTITY_STONEY
        if stoney then margin=26*cfg.caution end
        if contact and s.attackWindows and s.fight and not s.build.melee and p.inv<10 and closingFast(p,h) then
            s.chargeThreat,s.urgent=true,true
            r,margin=r+4,max(margin,36*cfg.caution)
        end
        if h.erratic and not s.build.melee and not s.build.short then
            -- A mask or a burrower can change direction between two
            -- samples. A grazing straight-line pass is not enough.
            r,margin=r+6,max(margin,49*cfg.caution)
            if h.d<100 then s.chargeThreat,s.urgent=true,true end
        end
        if h.crowds and not s.build.melee then margin=max(margin,50*cfg.caution) end
        if h.thrower then margin=max(margin,116*cfg.caution) end
        if h.erratic and h.type==EntityType.ENTITY_MRMAW and not s.build.melee then
            -- Its stationary head lunges at ~14 units/tick on launch.
            margin=max(margin,112*cfg.caution)
        end
        if h.chargeHead and not s.build.melee and s.build.range>125 then
            -- A head can swing into a perpendicular dash in three ticks.
            -- Leave space to turn before trying to cross its firing axis.
            if h.rushX then r=r+10 end
            margin=max(margin,96*cfg.caution)
            if h.d<115 then s.chargeThreat=true end
        end
        local dash=false
        if contact and s.fight and not s.build.melee and not s.recovery and not s.withdraw then
            -- A stationary Needle can start moving before the player can
            -- brake. Keep space for the turn even while aiming elsewhere.
            local burst=h.type==EntityType.ENTITY_NEEDLE or h.type==EntityType.ENTITY_GURGLING
                or h.type==EntityType.ENTITY_GURDY_JR
            if burst then
                margin=max(margin,52*cfg.caution)
                dash=h.vx*h.vx+h.vy*h.vy>=36
            end
            if burst or h.vx*h.vx+h.vy*h.vy>=36 then s.rush=true end
            if h.chaser or h.erratic then s.chased=true end
        end
        -- Preserve the physical hit radius, but allow narrow escape gaps.
        if shot and s.surrounded and r<22 then margin=base*8/11 end
        if kind=="barrel" then margin=87*cfg.caution end
        if contact and h.priority>0 and not s.build.melee and s.build.range>125 then
            -- Do not kite a pursuer right into another enemy's muzzle.
            margin=max(margin,78*cfg.caution)
        end
        if contact and h.boom and not s.build.immune and not s.build.melee and s.build.range>=120 then
            margin=max(margin,82*cfg.caution)
        end
        local start=max(h.safeFor or 0,(solid or contact or h.grab) and 0 or inv-4)
        local vx,vy,ax,ay=h.vx,h.vy,h.x,h.y
        local turn,accel=0,1
        if shot or dash then
            local old=prev[h.id]
            if old and old.kind~=kind then old=nil end
            if shot then turn,accel=track(h,old) end
            local half=turn==0 and halfStep(h,old)
            mem.projectiles[h.id]={x=h.x,y=h.y,vx=vx,vy=vy,half=half,kind=kind}
            if (shot and h.slowed) or (half and old.half and old.kind==kind) then
                vx,vy,dash=vx*0.5,vy*0.5,false
                if h.impact then
                    h.impact.x,h.impact.y=h.x+vx*h.airTime,h.y+vy*h.airTime
                end
            end
        end
        if shot and start<=0 and not h.sineAge and not h.changeIn and p.inv==0
            and (h.x-p.x)^2+(h.y-p.y)^2<(r+speed+sqrt(vx*vx+vy*vy)+4)^2 then
            local cc,ss=cos(turn)*accel,sin(turn)*accel
            local imminent=s.imminent or {}
            imminent[#imminent+1]={x=h.pathX and h.pathX[1] or h.x+vx*cc-vy*ss,
                y=h.pathY and h.pathY[1] or h.y+vx*ss+vy*cc,r=r-0.8}
            s.imminent=imminent
        end
        if shot or kind=="beam" or kind=="ring" then moving=moving+1 end
        local bends=contact and tracks and mayTurn(s,h,tracks[h.id])
        local cc,ss=cos(turn),sin(turn)
        local t0=0
        for j,t in ipairs(times) do
            local bx,by
            if h.pathX then
                bx,by=h.pathX[t],h.pathY[t]
            elseif stoney then
                bx,by=h.x+vx*min(t,6),h.y+vy*min(t,6)
            elseif turn~=0 or accel~=1 or h.changeIn or h.sineAge then
                bx,by=ax,ay
                for k=t0+1,t do
                    if k==h.changeIn then
                        local scale=h.newSpeed/max(0.01,sqrt(vx*vx+vy*vy))
                        vx,vy=vx*scale,vy*scale
                    end
                    vx,vy=(vx*cc-vy*ss)*accel,(vy*cc+vx*ss)*accel
                    local speedFactor=h.sineAge and sine[(h.sineAge+k)%30] or 1
                    bx,by=bx+vx*speedFactor,by+vy*speedFactor
                end
            else bx,by=h.x+vx*t,h.y+vy*t end
            if t>start and (not h.expires or t0<h.expires) then
                local w=h.weight
                -- Overlapping slicks can fill the only way out of a Dip
                -- launch or a slide. Damaging pools retain full weight.
                if (s.whistle or s.slideThreat) and kind=="pool"
                    and h.variant==EffectVariant.CREEP_SLIPPERY_BROWN then
                    w=w*0.04
                end
                if contact and t<=inv-4 then w=w*0.09 end
                if h.fetus and h.age+t<8 then w=w*0.025 end
                local radius=r
                if crowdedFire and t<=4 then
                    -- A turn can graze the outer buffer without crossing the
                    -- fire. Keep the inner edge expensive during braking.
                    segment(steps[j],h,p,ax,ay,bx,by,t0,t,p.r+h.r+1,3,4*w,speed*t+4)
                end
                -- A low-health Leech can die in front of the player.
                -- Keep body collision primary, and leave enough distance
                -- after braking for a possible death blast (ZMHF V1LT).
                if h.boom and not s.build.immune and s.build.range>=120 and not s.build.melee
                    and t>=(h.leech and 4 or 2) and t<=14 then
                    segment(steps[j],h,p,ax,ay,bx,by,t0,t,p.r+(h.leech and 78 or 84),20,w*0.65,speed*t+4)
                end
                if h.hunter then
                    -- A fresh bomb is a moving obstacle before it becomes
                    -- a blast. Leave an early window to slip around it.
                    radius=min(r,p.r+h.r*0.25+max(0,h.age+t-18)*1.65)
                    w=0.7*w
                end
                segment(steps[j],h,p,ax,ay,bx,by,t0,t,radius,margin,w,speed*min(s.followThrough and 21 or 14,t)+4)
                if bends and t<=turnHorizon then
                    local count=#steps[j]
                    turnSegment(steps[j],h,p,t0,t,radius,margin,w,speed*t+4)
                    -- Alternative paths of one body cannot create crossfire.
                    if j>=3 and j<=5 then alternatives=alternatives+#steps[j]-count end
                end
                -- A charging enemy may cover only half the advertised
                -- distance. Avoid cutting through the trailing part of its lane.
                if dash and t<=11 then
                    segment(steps[j],h,p,h.x+vx*t0*0.5,h.y+vy*t0*0.5,h.x+vx*t*0.5,h.y+vy*t*0.5,
                        t0,t,radius+4,margin,w*0.75,speed*t+4)
                end
            end
            ax,ay,t0=bx,by,t
        end
    end
    s.crossfire=moving>=2 and (#steps[3]+#steps[4]+#steps[5]-alternatives)>=3
end

function Danger.loss(list,x,y,u,v,cutoff)
    local total=0
    local left,right,top,bottom=min(x,u),max(x,u),min(y,v),max(y,v)
    for j=1,#list do
        local z=list[j]
        -- A disjoint swept box rules out even a near miss. Beams and rings
        -- still require their full distance test.
        local d=math.huge
        if not z.left or (right>=z.left and bottom>=z.top and left<=z.right and top<=z.bottom) then
            d=distance(z,x-z.ax,y-z.ay,u-z.bx,v-z.by)
        end
        if d<z.limit then
            local gap=sqrt(d)-z.r
            -- A hit must cost more than a missed shot. Smooth the buffer
            -- outside contact so narrow, real gaps remain usable.
            local amount=49*(1-gap/z.margin)^2
            if gap<0 then amount=amount+1250-20*gap end
            total=total+amount*z.weight
            if cutoff and total>=cutoff then return total end
        end
    end
    return total
end

return Danger
