-- Short attack forecasts from fields that exist before the first hit.
-- Keep predictions separate from actual shot/hit geometry and raw velocities.
local Forecast={}
local E=EntityType
local abs,min,max,sqrt,cos,sin=math.abs,math.min,math.max,math.sqrt,math.cos,math.sin

-- Bind only identifiable preparations. Attack names such as Attack02 are
-- reused for unrelated moves. Timing is in animation frames, not room time.
local cues={
    [E.ENTITY_DINGLE]={
        BeforeSlide={last=20,release=27,pace=15},
        Slide={last=5,release=6,pace=15},
    },
    -- Keep the sidestep through up to four late windup frames. Do not
    -- postpone the expected launch or predict over measured dash velocity.
    -- Budget four frames for an early release. A targeted dash also
    -- needs time to reverse lateral momentum before it picks a bearing.
    [E.ENTITY_DARK_ONE]={Charge={last=25,release=22,pace=17,lead=7}},
    [E.ENTITY_THE_HAUNT]={LaserNoSkin={last=17,release=18,column=true}},
    [E.ENTITY_PEEP]={Attack02={last=35,release=31,spread=130,lead=4}},
    [E.ENTITY_SQUIRT]={Attack01={last=36,release=37,pace=16.5,lead=5}},
}

function Forecast.needs(t,variant)
    if t==E.ENTITY_FATTY then return variant==0 end
    if t==E.ENTITY_HOPPER then return not variant or variant<=1 end
    if t==E.ENTITY_RAGLING or t==E.ENTITY_BIG_HORN then return variant==1 end
    if t==E.ENTITY_BIGSPIDER or t==E.ENTITY_TICKING_SPIDER then return variant==0 end
    if t==E.ENTITY_THE_HAUNT and variant==10 then return true end
    if t==E.ENTITY_GURGLING then return variant==1 or variant==2 end
    if t==E.ENTITY_CHUB then return variant==2 end
    if t==E.ENTITY_DINGLE then return not variant or variant<=1 end
    if variant and variant~=0 and t~=E.ENTITY_WIDOW then return false end
    return cues[t]~=nil or t==E.ENTITY_POLYCEPHALUS or t==E.ENTITY_POOTER
        or t==E.ENTITY_FAMINE or t==E.ENTITY_SISTERS_VIS or t==E.ENTITY_CONJOINED_FATTY
        or t==E.ENTITY_FAT_SACK or t==E.ENTITY_ETERNALFLY or t==E.ENTITY_WIDOW
        or t==E.ENTITY_REAP_CREEP or t==E.ENTITY_RING_OF_FLIES
end

function Forecast.observe(f,anim,frame,x,y,attached,v1x,v1y)
    if f.type==E.ENTITY_BIG_HORN and f.variant==1 then
        if anim=="HandSlap" and frame and frame<=31 then f.slap=frame end
        return
    end
    if f.type==E.ENTITY_RAGLING or f.type==E.ENTITY_BIGSPIDER or f.type==E.ENTITY_TICKING_SPIDER then
        if not frame or not x or not y or x<=0 or y<=0 then return end
        if f.type==E.ENTITY_BIGSPIDER and (anim=="Walk" or anim=="Idle") then
            f.dartX,f.dartY=x,y
        elseif f.type==E.ENTITY_TICKING_SPIDER and anim=="Jump" and frame>=1 and frame<=17 then
            f.airX,f.airY,f.airFrame=x,y,frame
        elseif f.type==E.ENTITY_RAGLING and f.variant==1 and anim=="Hop" then
            f.ragX,f.ragY,f.ragFrame=x,y,frame
        end
        return
    end
    if f.type==E.ENTITY_HOPPER and anim=="Hop" and frame and x and y and x>0 and y>0 then
        f.hopMark,f.hopY,f.hopFrame=x,y,frame
        return
    end
    if f.type==E.ENTITY_FATTY and f.variant==0 and frame and frame>=1 and frame<=25
        and (anim=="AttackVert" or anim=="AttackHori") then
        f.pushIn=max(0,22-frame)
        return
    end
    if f.type==E.ENTITY_THE_HAUNT and f.variant==10 then
        if anim=="Shoot" and frame and frame>=0 and frame<6 then f.spitIn=6-frame end
        return
    end
    local profile=cues[f.type]
    if profile then
        f.releaseIn,f.dashPace,f.spread,f.column,f.windupLead=nil,nil,nil,nil,nil
        local cue=profile[anim]
        local dangle=f.type==E.ENTITY_DINGLE and f.variant==1
        if dangle and anim=="Slide" and f.sub==0 then f.slide=true end
        if dangle and anim=="Whistle" and frame and frame>=0 and frame<18 then
            f.whistleIn=18-frame
        end
        if cue and (f.variant==0 or dangle) and frame and frame>=0
            and (frame<=cue.last or dangle and anim=="Slide" and frame==cue.release)
            and (not cue.pace or f.vx^2+f.vy^2<8^2) then
            local pace=cue.pace
            local lead=cue.lead
            if dangle then pace,lead=17,4
            elseif f.type==E.ENTITY_DINGLE and f.sub==2 and pace then pace,lead=21,4 end
            f.releaseIn,f.dashPace,f.spread,f.column=cue.release-frame,pace,cue.spread,cue.column
            f.windupLead=lead
        end
        return
    end
    if f.type==E.ENTITY_FAMINE and f.variant==0 and frame then
        if (anim=="AttackDashStart" and frame>=8) or anim=="AttackDash" then
            f.riderIn=anim=="AttackDash" and 0 or max(0,24-frame)
        end
        return
    end
    if f.type==E.ENTITY_POLYCEPHALUS and f.variant==0 then
        f.buried=anim=="Dirt"
        return
    end
    if f.type==E.ENTITY_POOTER and f.variant==0 then
        if anim=="Attack" and frame and frame>=0 and frame<7 then f.spitIn=7-frame end
        return
    end
    if (f.variant==2 or f.type==E.ENTITY_GURGLING and f.variant==1) and v1x and v1y and anim then
        local length=v1x*v1x+v1y*v1y
        -- The first Charge sprite can still point along the old walk.
        -- Conversely, V1 stays set even after Stop. Require both cues.
        if f.type==E.ENTITY_GURGLING and f.variant==2 and anim=="Stop" and frame and frame<=7 then
            -- Four Dips spawn about 38 pixels out on the cardinal axes
            -- at Stop 8, already travelling at up to 20 pixels per tick.
            f.dipsIn=8-frame
        elseif f.type==E.ENTITY_GURGLING and anim:find("^Charge")
            and abs(length-(f.variant==1 and 1.95 or 1.3)^2)<0.2 then
            f.rushX,f.rushY=v1x,v1y
        elseif f.type==E.ENTITY_CHUB and anim:find("^WalkAttack") and abs(length-1)<0.05 then
            f.rushX,f.rushY=v1x,v1y
        end
        return
    end
    if f.type==E.ENTITY_WIDOW and f.variant==1 and anim=="Jump" and frame and frame>=1
        and frame<20 and v1x and v1y and v1x*v1x+v1y*v1y>=1 and v1x*v1x+v1y*v1y<=121 then
        f.jumpFrame,f.jumpX,f.jumpY=frame,v1x,v1y
        return
    end
    if f.variant~=0 or not x or not y or not frame then return end
    if f.type==E.ENTITY_ETERNALFLY then
        -- Unattached flies may circle a grid object with zero velocity.
        -- A child attached to an NPC already has a separate relative model.
        if not attached and not f.orbit and x>0 and y>0 then f.anchorX,f.anchorY,f.newSpeed=x,y,4.5 end
    elseif f.type==E.ENTITY_SISTERS_VIS and anim=="LaserStartSide" and abs(x)>1 then
        -- TargetPosition is a relative vector, the final beam is horizontal.
        f.beamX,f.beamY,f.warn=x>0 and 1 or -1,0,max(0,40-frame)
    elseif f.type==E.ENTITY_REAP_CREEP and anim=="Attack3BeamStart" and frame<=23 then
        f.beamX,f.beamY,f.warn=0,1,23-frame
    elseif f.type==E.ENTITY_CONJOINED_FATTY and (anim=="AttackVert" or anim=="AttackHori")
        and frame>=16 and frame<=30 and abs(x*x+y*y-1)<0.05 then
        -- The NPC commits to a unit bearing on frame 16. The front moves
        -- roughly 24 units per tick and leaves separate expanding pools.
        f.frontX,f.frontY,f.frontAge=x,y,frame-22
    elseif f.type==E.ENTITY_FAT_SACK and x>0 and y>0 and
        (anim=="Jump" or (anim=="Land" and frame<=6)) then
        f.splashX,f.splashY=x,y
        f.splashIn=max(0,(anim=="Jump" and 35 or 5)-frame)
    elseif f.type==E.ENTITY_RING_OF_FLIES and x>0 and y>0 then
        f.ringX,f.ringY=x,y
    end
end

-- Mega Maw emits rings of four at speeds 4..10. The velocity field
-- excludes a lateral displacement whose phase advances by two per ring.
-- Its spirals instead move by the current velocity, then turn to a fixed
-- angle from the new radial direction. Only use the observed patterns.
local cw=ProjectileFlags.ORBIT_CW | ProjectileFlags.NO_WALL_COLLIDE
local ccw=ProjectileFlags.ORBIT_CCW | ProjectileFlags.NO_WALL_COLLIDE
local friendlyFire=ProjectileFlags.HIT_ENEMIES
function Forecast.projectile(h,source,flags,age)
    if source~=E.ENTITY_MEGA_MAW or not flags or not age or age<0 or age>180 then return end
    if flags==(ProjectileFlags.MEGA_WIGGLE | ProjectileFlags.NO_WALL_COLLIDE) then
        local speed=sqrt(h.vx^2+h.vy^2)
        local ring=math.floor(speed+0.5)
        if ring>=4 and ring<=10 and abs(speed-ring)<0.01 then
            h.wiggleAge=age+2*(ring-4)
            h.newSpeed=speed+4
        end
    elseif flags==(cw | friendlyFire) then
        h.spiralAge=age
    elseif flags==cw or flags==ccw or flags==(ccw | friendlyFire) or flags==(cw | ccw | friendlyFire) then
        -- FireRing has a fast variant and a counter-rotating inner ring.
        -- The inner shots carry BOTH bits, but turn counter-clockwise.
        local speed=(flags==cw or flags==ccw) and 15 or flags==(ccw | friendlyFire) and 10.5 or 7.35
        if abs(sqrt(h.vx^2+h.vy^2)-speed)<0.05 then
            h.spiralAge,h.reverseOrbit=age,flags~=cw
        end
    end
end

-- In units of one step, the radial and tangential velocity components
-- are 1/sqrt(5) and 2/sqrt(5). The turn depends only on the bullet age.
local turnCos,turnSin={},{}
local radial,unit=0,1/sqrt(5)
for i=0,200 do
    local x,y=radial+unit,2*unit
    radial=sqrt(x*x+y*y)
    turnCos[i],turnSin[i]=x/radial,y/radial
end

local function volleyPath(h)
    local x,y,vx,vy=h.x,h.y,h.vx,h.vy
    local age=h.wiggleAge
    h.pathX,h.pathY={},{}
    if age then
        local norm=sqrt(vx*vx+vy*vy)
        for t=1,21 do
            local k=age+t
            local side=(3+0.04*k)*cos(k*math.pi/15)/norm
            x,y=x+vx+vy*side,y+vy-vx*side
            h.pathX[t],h.pathY[t]=x,y
        end
    else
        local sign=h.reverseOrbit and -1 or 1
        for t=1,21 do
            x,y=x+vx,y+vy
            h.pathX[t],h.pathY[t]=x,y
            local k=h.spiralAge+t-1
            local c,u=turnCos[k],sign*turnSin[k]
            vx,vy=vx*c-vy*u,vy*c+vx*u
        end
    end
end

-- Hopper's first four Hop frames have one tenth of the usual pull.
-- Keep using the observed velocity after knockback. The approach to
-- the target slows down on short hops and can exceed 24 on long ones.
function Forecast.hop(h,f,tx,ty,frame)
    local x,y,vx,vy=f.x,f.y,f.vx,f.vy
    for t=1,21 do
        local pull=frame+t<=4 and 0.0035 or 0.035
        vx,vy=0.7*vx+(tx-x)*pull,0.7*vy+(ty-y)*pull
        x,y=x+vx,y+vy
        h.pathX[t],h.pathY[t]=x,y
    end
    -- A deflection during takeoff can move the crossing several units.
    -- Retain the launch buffer until the first fast steps are observable.
    h.r=f.r+(frame<=7 and 9 or 0)
end

-- Widow doesn't expose a landing position. In W0FR 8SPG, Jump 8..19
-- followed v' = 0.72 v + 0.90 V1. At 20 it regained collision while
-- still sliding. Reserve that short slide too, not the whole flight.
function Forecast.jump(f,frame,dx,dy)
    local x,y,vx,vy=f.x,f.y,f.vx,f.vy
    for i=frame+1,20 do
        vx,vy=vx*0.72,vy*0.72
        if i>=8 and i<20 then vx,vy=vx+dx*0.9,vy+dy*0.9 end
        x,y=x+vx,y+vy
    end
    local gap=20-frame
    local h={x=x,y=y,vx=0,vy=0,pathX={},pathY={},sourceId=f.id,safeFor=max(0,gap-3),expires=gap+7}
    for t=1,21 do
        if t>gap then
            vx,vy=0.72*vx,0.72*vy
            x,y=x+vx,y+vy
        end
        h.pathX[t],h.pathY[t]=x,y
    end
    return h
end

local function zone(s,f,x,y,r,delay)
    local h={hazard="landing",sourceId=f.id,x=x,y=y,r=r,weight=1.65,vx=0,vy=0,safeFor=delay}
    s.hazards[#s.hazards+1]=h
    if (s.p.x-x)^2+(s.p.y-y)^2<(s.p.r+r+32)^2 then s.chargeThreat,s.urgent=true,true end
end

-- Rebuild only the path that can be inferred from the current mark.
-- The first body with active collision can already be a step from a hit.
local function approach(s,f)
    if s.build.melee or s.p.inv>4 or f.d>285 then return end
    if f.slap then
        -- The palm advances before the impact. A body-sized circle
        -- alone misses the area of its slap, even on the damage tick.
        if f.d<190 then
            zone(s,f,f.x,f.y,58+min(36,3*max(0,26-max(12,f.slap))),max(0,22-f.slap))
            s.urgent,s.chargeThreat=true,true
        end
        return
    end
    local x,y,vx,vy=f.x,f.y,f.vx,f.vy
    local h={hazard="landing",sourceId=f.id,x=x,y=y,vx=vx,vy=vy,
        r=f.r+6,weight=1.6,pathX={},pathY={}}
    if f.airFrame then
        -- The visible target precedes the impulse. On takeoff use
        -- measured velocity instead, including any late deflection.
        h.safeFor=max(0,16-f.airFrame)
        h.expires=h.safeFor+8
        h.r=f.r+13
        if f.airFrame<8 then vx,vy=(f.airX-x)*0.08,(f.airY-y)*0.08 end
    elseif f.ragFrame then
        h.r=f.r+(f.ragFrame<=8 and 14 or 6)
    elseif not f.collides then return end
    local stopped=false
    for t=1,21 do
        if f.airFrame then
            local tick=f.airFrame+t
            if tick>=18 then vx,vy=0.8*vx,0.8*vy end
            if tick>=8 then x,y=x+vx,y+vy end
        elseif f.ragFrame then
            local pull=f.ragFrame+t<=5 and 0.0035 or 0.035
            vx,vy=0.7*vx+pull*(f.ragX-x),0.7*vy+pull*(f.ragY-y)
            x,y=x+vx,y+vy
        else
            local dx,dy=f.dartX-x,f.dartY-y
            local d=sqrt(dx*dx+dy*dy)
            if d<8 or dx*vx+dy*vy< -6*d then stopped=true end
            local k=stopped and 0 or 3.6/max(1,d)
            vx,vy=0.6*vx+dx*k,0.6*vy+dy*k
            x,y=x+vx,y+vy
        end
        h.pathX[t],h.pathY[t]=x,y
        if t>(h.safeFor or 0) and t<=14 and (x-s.p.x)^2+(y-s.p.y)^2<(s.p.r+h.r+45)^2 then
            s.chargeThreat,s.urgent=true,true
        end
    end
    s.hazards[#s.hazards+1]=h
end

local function ground(s,f)
    if f.splashIn and f.splashIn<=14 and
        (s.p.x-f.splashX)^2+(s.p.y-f.splashY)^2<(110+14*s.build.moveSpeed)^2 then
        -- Red creep appears around the landing, then grows to size 40
        -- before the next decision. Keep the centre clear through Land.
        zone(s,f,f.splashX,f.splashY,76,f.splashIn)
    end
    if not f.frontAge then return end
    local x,y=s.p.x-f.x,s.p.y-f.y
    local along,cross=x*f.frontX+y*f.frontY,abs(x*f.frontY-y*f.frontX)
    if along< -45 or along>300 or cross>115 then return end
    for k=max(0,f.frontAge+1),9 do
        local wait=k-f.frontAge-1
        if wait<=14 and abs(along-k*24)<s.build.moveSpeed*14+55 then
            zone(s,f,f.x+f.frontX*24*k,f.y+f.frontY*24*k,20+1.4*k,wait)
        end
    end
end

-- Require successive samples around the same anchor. Scale the vertical
-- offset into the fly's orbital plane before measuring the signed turn.
local function orbit(s,h,old)
    local x,y=h.x-h.anchorX,(h.y-h.anchorY)*1.2
    local d=sqrt(x*x+y*y)
    if d<24 or d>100 then return end
    local sample={x=x,y=y,d=d,cx=h.anchorX,cy=h.anchorY}
    if not old or old.cx~=sample.cx or old.cy~=sample.cy or abs(d-old.d)>6 then return sample end
    local turn=math.atan(old.x*y-old.y*x,old.x*x+old.y*y)
    if abs(turn)<0.02 or abs(turn)>0.12 then return sample end
    if old.turn and old.turn*turn>0 then turn=0.65*old.turn+0.35*turn end
    sample.turn=turn
    h.pathX,h.pathY={},{}
    for t=1,21 do
        local c,k=cos(turn*t),sin(turn*t)
        local u,v=sample.cx+x*c-y*k,sample.cy+(x*k+y*c)/1.2
        h.pathX[t],h.pathY[t]=u,v
        if t<=12 and (s.p.x-u)^2+(s.p.y-v)^2<(h.r+s.p.r+22)^2 then
            s.urgent,s.chargeThreat=true,true
        end
    end
    return sample
end

-- Ring of Flies (222.0) revolves rapidly around a drifting TargetPosition
-- centre. Linear tangent extrapolation misses its inward curvature.
local function ringFly(s,h,old)
    local rx,ry=h.x-h.ringX,h.y-h.ringY
    local r=sqrt(rx*rx+ry*ry)
    local sample={cx=h.ringX,cy=h.ringY}
    if r<16 or r>140 then return sample end
    local vcx,vcy=0,0
    if old then
        local dx,dy=h.ringX-old.cx,h.ringY-old.cy
        if dx*dx+dy*dy<=36 then vcx,vcy=dx,dy end
    end
    h.centreVX,h.centreVY=vcx,vcy
    local ux,uy=h.vx-vcx,h.vy-vcy
    local omega=(rx*uy-ry*ux)/(r*r)
    if abs(omega)<0.025 or abs(omega)>0.22 then return sample end
    h.pathX,h.pathY={},{}
    for t=1,21 do
        local c,k=cos(omega*t),sin(omega*t)
        local px=h.ringX+vcx*t+rx*c-ry*k
        local py=h.ringY+vcy*t+rx*k+ry*c
        h.pathX[t],h.pathY[t]=px,py
        if t<=12 and (s.p.x-px)^2+(s.p.y-py)^2<(h.r+s.p.r+24)^2 then
            s.urgent,s.chargeThreat=true,true
        end
    end
    return sample
end

-- Some beams translate with their parent while reporting zero velocity.
-- Use two consistent perpendicular displacements. Never infer translation
-- from a rotating beam, a pooled ID that reset its timer or a single snap.
local function slide(h,old)
    local length=sqrt(h.len2)
    if length<30 then return end
    local u,v=h.dy/length,-h.dx/length
    local a={x=h.x,y=h.y,u=u,v=v,timeout=h.beamTimeout,variant=h.variant}
    if not old or old.variant~=a.variant or old.timeout<a.timeout or u*old.u+v*old.v<0.999 then return a end
    local dx,dy=h.x-old.x,h.y-old.y
    if dx*dx+dy*dy>12^2 then return a end
    local speed=dx*u+dy*v
    if abs(speed)<0.4 then return a end
    a.speed=speed
    if not old.speed or old.speed*speed<=0 or abs(speed-old.speed)>max(1.5,abs(speed)*0.5) then return a end
    local pace=0.7*speed+0.3*old.speed
    h.pathX,h.pathY={},{}
    for t=1,21 do
        local distance=min(t,8)*pace
        h.pathX[t],h.pathY[t]=h.x+u*distance,h.y+v*distance
    end
    return a
end

local function openSide(arena,p,x,y,nx,ny,reach)
    local pad=20+p.r
    local function inside(sign)
        local u,v=x+sign*ny*reach,y-sign*nx*reach
        return u>=arena.x0+pad and u<=arena.x0+(arena.width-1)*40-pad
            and v>=arena.y0+pad and v<=arena.y0+(arena.size/arena.width-1)*40-pad
    end
    local left,right=inside(1),inside(-1)
    if left~=right then return left and 1 or -1 end
end

-- Until launch, the direction of a targeted dash can still change. Favour
-- a lateral exit from the current bearing, without adding a fictitious hit.
-- A scatter with no observed aim point instead needs space on all sides.
local function prepareAttack(s,f,arena)
    if not f.collides or s.p.inv>0 or (f.spread and s.build.flying) then return end
    local p=s.p
    local dx,dy=p.x-f.x,p.y-f.y
    local d=max(1,sqrt(dx*dx+dy*dy))
    local radius=(f.spread or f.r)+p.r+8
    local speed=max(1,s.build.moveSpeed)
    local reserve
    if f.dashPace then
        -- From rest, acceleration costs about four ticks before cruising.
        -- Leave enough distance for a full sidestep if the dash retargets.
        reserve=radius+f.dashPace*min(12,4+radius/speed)
    elseif f.spread then
        -- Scatter can continue beyond the first pool. Protect two more
        -- steps of travel and release the preference when the cue ends.
        radius=radius+min(20,2*speed)
    end
    if f.type==E.ENTITY_DINGLE and f.variant==1 and d<260 then
        s.slideThreat=true
    end
    if f.type==E.ENTITY_DINGLE and f.variant==1 and f.releaseIn<=5 then
        -- Reserve almost one dash step of lateral room on the final
        -- slide cue without increasing the incentive to back up.
        radius=radius+14
    end
    local eta=max(0,f.releaseIn)
    if f.dashPace then eta=eta+max(0,d-radius)/f.dashPace end
    -- Start steering sooner without changing the expected arrival time.
    local lead=f.windupLead or 0
    if eta>18+lead or (f.spread and d>radius+70) then return end
    local sweep,side
    if f.column then
        -- Until the ray exists, favour leaving the path of a sliding
        -- emitter. Do not create a laser or infer a hit from its sprite.
        if dy<=0 or abs(f.vx)<1 or abs(f.vx)<abs(f.vy) then return end
        sweep=f.vx*min(8,eta)
        if dx<min(0,sweep)-radius-50 or dx>max(0,sweep)+radius+50 then return end
    elseif arena and f.dashPace and not f.spread then
        side=openSide(arena,p,f.x,f.y,dx/d,dy/d,radius+10)
    end
    local a=s.preparing or {}
    s.preparing=a
    a[#a+1]={x=f.x,y=f.y,nx=dx/d,ny=dy/d,r=radius,at=eta,lead=lead,spread=f.spread,reserve=reserve,sweep=sweep,side=side}
    if d<radius+30 or f.dashPace or sweep then s.urgent,s.chargeThreat=true,true end
end

function Forecast.cost(warnings,x,y,t)
    local total=0
    for _,w in ipairs(warnings) do
        local dx,dy=x-w.x,y-w.y
        local cross=dx*w.ny-dy*w.nx
        local gap=w.spread and sqrt(dx*dx+dy*dy) or (w.side and w.side*cross or abs(cross))
        if w.sweep then gap=abs(dx-w.sweep) end
        local short=max(0,w.r-gap)
        -- Retain a gradient inside the scatter radius. A saturated penalty
        -- there leaves the controller no incentive to start withdrawing.
        local cost=(w.spread or w.sweep) and min(480,7*short) or min(240,short*short*0.10)
        if w.whistle then cost=min(1200,14*short) end
        -- A saturated lane cost cannot distinguish braking from moving
        -- deeper into the narrow side. Preserve the inward gradient.
        if w.rider and w.side then cost=cost+8*max(0,short-35) end
        if w.dangle then cost=cost+10*max(0,short-30) end
        if w.reserve then
            cost=cost+min(300,4*max(0,w.reserve-sqrt(dx*dx+dy*dy)))
        end
        total=total+cost*min(1,max(0,(t+9+w.lead-w.at)/9))
    end
    return total
end

-- A nearby explosion can send another bomb sliding across an apparently
-- clear loot route. Keep the possible displacement separate from measured
-- motion. Drop it immediately when either source disappears.
function Forecast.bombs(s)
    if not s.attackWindows or not s.bombs or #s.bombs==0 or s.bombsChecked or s.build.immune then return end
    s.bombsChecked=true
    local p=s.p
    for _,b in ipairs(s.bombs) do
        if b.variant==BombVariant.BOMB_TROLL or b.hunter then
            local x,y=p.x-b.x,p.y-b.y
            local speed2=b.vx*b.vx+b.vy*b.vy
            -- A pursuing bomb can sustain 6-8 units/tick on its own.
            -- Only a faster impulse invalidates a committed escape leg.
            if speed2>(b.hunter and 9^2 or 6^2) then
                local vx,vy=b.vx-2*p.vx,b.vy-2*p.vy
                local t=min(12,max(0,(x*vx+y*vy)/max(1,vx*vx+vy*vy)))
                if (x-t*vx)^2+(y-t*vy)^2<(p.r+b.r+30)^2 then
                    s.urgent,s.bombAlert=true,true
                    if b.hunter then s.kickedHunter=true end
                end
            elseif #s.bombs<=12 and x*x+y*y<(p.r+b.r+160)^2 then
                for _,other in ipairs(s.bombs) do
                    if other~=b and (other.variant==BombVariant.BOMB_TROLL or (other.hunter and not b.hunter))
                        and other.age>=30 and other.age>=b.age then
                        local dx,dy=b.x-other.x,b.y-other.y
                        local d2=dx*dx+dy*dy
                        if d2>4 and d2<=(other.r+20)^2 then
                            local d=sqrt(d2)
                            local lanes=s.bombLanes or {}
                            lanes[#lanes+1]={x=b.x,y=b.y,nx=dx/d,ny=dy/d,r=p.r+b.r+15}
                            s.bombLanes,s.urgent,s.bombAlert=lanes,true,true
                        end
                    end
                end
            end
        end
    end
end

function Forecast.bombCost(lanes,x,y)
    local worst,edge=0,0
    for _,h in ipairs(lanes) do
        local dx,dy=x-h.x,y-h.y
        local along=min(h.span or 125,max(0,dx*h.nx+dy*h.ny))
        local gap=sqrt((dx-along*h.nx)^2+(dy-along*h.ny)^2)
        worst=max(worst,h.r-gap)
        if h.ex then
            local u,v=x-h.ex,y-h.ey
            -- An isolated rush may end short of the wall. Reserve the
            -- last stretch as well so we do not dive back down the lane.
            local depth=h.approach and min(24,max(0,-u*h.nx-v*h.ny)) or 0
            edge=max(edge,130-sqrt((u+depth*h.nx)^2+(v+depth*h.ny)^2))
        end
    end
    return min(480,7*worst)+20*edge
end

-- A charging explosive Leech can die to tears already in flight.
-- Reserve the rush lane before health drops into the last volley.
local function explosiveLeech(s,f,arena)
    f.leech=true
    f.boom=f.hp<=3.05*s.build.damage*s.build.shots
    if not f.collides or s.p.inv>0 or s.build.immune or s.build.melee then return end
    local speed=sqrt(f.vx*f.vx+f.vy*f.vy)
    if speed<1.5 or min(abs(f.vx),abs(f.vy))>0.35*speed then return end
    local nx,ny=f.vx/speed,f.vy/speed
    local dx,dy=s.p.x-f.x,s.p.y-f.y
    local along=dx*nx+dy*ny
    if along<=0 or along>=220 or abs(dx*ny-dy*nx)>s.p.r+130 then return end
    s.bombLanes=s.bombLanes or {}
    local lane={x=f.x,y=f.y,nx=nx,ny=ny,r=s.p.r+100,approach=#s.foes==1}
    s.bombLanes[#s.bombLanes+1]=lane
    -- A short lane ends before a fast charge reaches the wall. Price
    -- being boxed in there, including the lateral exit past a fire.
    -- This is room for a turn, not a measured explosion radius.
    if arena then
        local pad=20+s.p.r
        if abs(nx)>abs(ny) then
            lane.ex=arena.x0+(nx>0 and (arena.width-1)*40-pad or pad)
            lane.ey=f.y
        else
            lane.ex=f.x
            lane.ey=arena.y0+(ny>0 and (arena.size/arena.width-1)*40-pad or pad)
        end
    end
    s.urgent,s.chargeThreat=true,true
end

-- Long-range chained dashes (Dingle / Squirt) exceed the 14-tick contact
-- horizon when outrunning straight down the dash ray. Price staying in
-- front of the dash so Isaac sidesteps perpendicular immediately.
local function fastDash(s,f,arena)
    if not f.collides or s.p.inv>0 or s.build.melee then return end
    local speed=sqrt(f.vx*f.vx+f.vy*f.vy)
    if speed<7.5 then return end
    local nx,ny=f.vx/speed,f.vy/speed
    local dx,dy=s.p.x-f.x,s.p.y-f.y
    local span=speed>=16 and 325 or 285
    local along=dx*nx+dy*ny
    if f.slide and along>0 and along<240 then s.slideThreat=true end
    -- A slide can still curve after launch. Re-evaluate the exit at
    -- the player's projection onto the measured lane, not its origin.
    if f.slide and arena and along>0 and along<260 and abs(dx*ny-dy*nx)<76 then
        local side=openSide(arena,s.p,f.x+along*nx,f.y+along*ny,nx,ny,46)
        if side then
            local list=s.preparing or {}
            list[#list+1]={x=f.x,y=f.y,nx=nx,ny=ny,side=side,r=50,at=0,lead=0,dangle=true,reserve=175}
            s.preparing,s.urgent,s.chargeThreat,s.slideThreat=list,true,true,true
        end
    end
    if along<=0 or along>=span or abs(dx*ny-dy*nx)>s.p.r+f.r+36 then return end
    s.bombLanes=s.bombLanes or {}
    s.bombLanes[#s.bombLanes+1]={x=f.x,y=f.y,nx=nx,ny=ny,r=s.p.r+f.r+22,span=span}
    s.urgent,s.chargeThreat=true,true
end

-- Famine's momentum switches signs during AttackDashStart. Commit to
-- leaving the horizontal lane through the handoff to the moving body.
local function riderLane(s,f,arena)
    if not f.collides or s.build.melee or s.p.inv>0 then return end
    local dx,dy=s.p.x-f.x,s.p.y-f.y
    if abs(dy)>115 or abs(dx)>345 or (abs(f.vx)>8 and dx*f.vx<0) then return end
    -- During a pass a sudden vertical kick dies out much faster than
    -- the ordinary bob. Extending it linearly can send an established
    -- sidestep back across the body. Keep the measured horizontal pace.
    if abs(f.vx)>8 and abs(f.vy)>2 and s.p.vy*f.vy>0
        and abs(s.p.vy)>0.2*s.build.moveSpeed and not f.pathX then
        f.pathX,f.pathY={},{}
        for t=1,21 do
            f.pathX[t]=f.x+t*f.vx
            f.pathY[t]=f.y+f.vy*min(0.8*t,2.5)
        end
    end
    local eta=f.riderIn+max(0,abs(dx)-f.r-s.p.r)/14
    local body=f.r+s.p.r
    local winding=abs(f.vx)<8
    local reach=body+21
    local side
    -- Allow for vertical drift during the windup. Once moving, don't
    -- reverse an established sidestep back across the rider.
    if arena and abs(dy)<(winding and body or body*0.7) then
        local lane=f.y+(winding and max(-18,min(18,f.vy*min(6,eta))) or 0)
        local width=winding and reach+5 or body+8
        if lane-arena.y0-20-s.p.r<width then side=-1
        elseif arena.y0+(arena.size/arena.width-1)*40-20-s.p.r-lane<width then side=1 end
    end
    -- An early full retreat on every pass loses the entire return shot.
    -- Keep extra lead for slow builds and when only one side is open.
    if eta>(side and 22 or 15+max(0,8.7-s.build.moveSpeed)) then return end
    local list=s.preparing or {}
    list[#list+1]={x=f.x,y=f.y,nx=1,ny=0,r=reach,at=eta,lead=side and 6 or 4,side=side,rider=true}
    if not s.incoming and #s.foes==1 then
        s.riderAim=s.build.moveSpeed<8 and 0.8 or 0.9
    end
    s.preparing,s.chargeThreat,s.urgent=list,true,true
end

-- A Turdling retains its lateral inertia as it accelerates along V1.
-- Carrion Queen can deflect sharply. Use V1 during acceleration and
-- resume the observed body's sweep as soon as she is up to speed.
local function rushLane(s,f,arena)
    if not f.collides or s.build.melee or s.p.inv>0 then return end
    local turdling=f.type==E.ENTITY_GURGLING
    local vx,vy=f.rushX,f.rushY
    local norm=sqrt(vx*vx+vy*vy)
    local nx,ny=vx/norm,vy/norm
    local dx,dy=s.p.x-f.x,s.p.y-f.y
    local along=dx*nx+dy*ny
    if along< -f.r or along>245 or abs(dx*ny-dy*nx)>100 then return end
    if turdling or (along>0 and f.vx*nx+f.vy*ny<8) then
        local x,y,u,v=f.x,f.y,f.vx,f.vy
        -- 5.3273: v' = 0.72 v + 2.96 V1 before the first deflection.
        local drag,drive=turdling and 0.9 or 0.72,turdling and 1 or 2.96
        f.pathX,f.pathY={},{}
        for t=1,21 do
            u,v=drag*u+drive*vx,drag*v+drive*vy
            x,y=x+u,y+v
            f.pathX[t],f.pathY[t]=x,y
        end
    end
    if turdling then
        local lanes=s.bombLanes or {}
        lanes[#lanes+1]={x=f.x,y=f.y,nx=nx,ny=ny,r=s.p.r+f.r+20,span=245}
        s.bombLanes=lanes
    else
        -- Commit to one side of the head after accounting for both
        -- bodies' existing lateral momentum. Leave space for the tail.
        local p=s.p
        local cross=(dx+6*p.vx-2*f.vx)*ny-(dy+6*p.vy-2*f.vy)*nx
        local side=cross>=0 and 1 or -1
        local cx,cy=f.x+along*nx,f.y+along*ny
        if arena and not arena:free(cx+side*ny*46,cy-side*nx*46,p.r)
            and arena:free(cx-side*ny*46,cy+side*nx*46,p.r) then side=-side end
        local list=s.preparing or {}
        list[#list+1]={x=f.x,y=f.y,nx=nx,ny=ny,r=p.r+f.r+38,at=0,lead=0,side=side}
        s.preparing=list
    end
    s.urgent,s.chargeThreat=true,true
end

-- Leave the diagonal gaps open. After roughly three steps the Dips
-- have slowed or bounced and their actual positions take precedence.
local axes={{1,0},{-1,0},{0,1},{0,-1}}
local function dipBurst(s,f)
    if not f.collides or f.d>=175 or s.build.melee or s.p.inv>0 then return end
    for _,axis in ipairs(axes) do
        local dx,dy=axis[1],axis[2]
        local h={x=f.x+38*dx,y=f.y+38*dy,vx=0,vy=0,weight=1,hazard="landing",
            sourceId=f.id,r=12,safeFor=f.dipsIn-1,expires=f.dipsIn+5,pathX={},pathY={}}
        for t=1,21 do
            local d=min(45,max(0,t-f.dipsIn)*16)
            h.pathX[t],h.pathY[t]=h.x+dx*d,h.y+dy*d
        end
        s.hazards[#s.hazards+1]=h
    end
    s.chargeThreat,s.urgent=true,true
end

-- A burrower can regain contact on the next update without a visible
-- emergence frame. Follow its moving dirt, keeping the actual body disabled.
local function surface(s,f)
    if f.collides or f.d>155 or s.build.melee or s.p.inv>0 then return end
    local h={x=f.x,y=f.y,vx=f.vx,vy=f.vy,r=f.r+12,weight=0.85,hazard="landing",sourceId=f.id}
    s.hazards[#s.hazards+1]=h
    if f.d<105 then s.urgent,s.chargeThreat=true,true end
end

-- The fly has zero contact damage. Its first shot can already be
-- point-blank. The whistled Dips emerge 33..61 units out at speed 15.
-- Before release, buy space instead of guessing a fixed firing direction.
local function muzzle(s,f)
    if s.build.melee or s.p.inv>0 or not f.collides then return end
    local whistle=f.whistleIn~=nil
    local radius=whistle and 115 or 66
    if f.d>radius+65 then return end
    if whistle then s.whistle=true else s.spit=true end
    local list=s.preparing or {}
    -- Below eight units per tick, retreating along the shot can use
    -- up the entire lane. Start building transverse speed before release.
    if not whistle and f.d>0 and s.build.moveSpeed<8 then
        local dx,dy=(s.p.x-f.x)/f.d,(s.p.y-f.y)/f.d
        local pace=f.type==E.ENTITY_POOTER and 7 or 10
        list[#list+1]={x=f.x,y=f.y,nx=dx,ny=dy,r=48,at=f.spitIn+max(0,f.d-15)/pace,lead=2}
    end
    list[#list+1]={x=f.x,y=f.y,nx=0,ny=0,r=radius,spread=true,whistle=whistle,
        at=f.whistleIn or f.spitIn,lead=whistle and 5 or 2}
    s.preparing,s.urgent,s.chargeThreat=list,true,true
end

function Forecast.prepare(s,mem,arena)
    if s.forecasted then return end
    s.forecasted=true
    Forecast.bombs(s)
    local prev=mem.anchorAt==s.time-1 and mem.anchors
    local rings=mem.ringAt==s.time-1 and mem.rings
    local beams=mem.slideAt==s.time-1 and mem.slides
    mem.anchors,mem.anchorAt,mem.rings,mem.ringAt,mem.slides,mem.slideAt=nil,nil,nil,nil,nil,nil
    if not s.attackWindows then return end
    for _,h in ipairs(s.hazards) do
        if h.hazard=="shot" and (h.wiggleAge or h.spiralAge) then
            volleyPath(h)
        elseif h.anchorX and h.hazard=="body" and not h.orbit then
            mem.anchors,mem.anchorAt=mem.anchors or {},s.time
            mem.anchors[h.id]=orbit(s,h,prev and prev[h.id])
        elseif h.ringX and h.hazard=="body" then
            mem.rings,mem.ringAt=mem.rings or {},s.time
            mem.rings[h.id]=ringFly(s,h,rings and rings[h.id])
        elseif h.hazard=="beam" and h.type==E.ENTITY_LASER and h.id and not h.steered
            and h.turn==0 and (h.beamTimeout or 0)>0 and h.vx^2+h.vy^2<0.01 then
            mem.slides,mem.slideAt=mem.slides or {},s.time
            mem.slides[h.id]=slide(h,beams and beams[h.id])
        end
    end
    for _,f in ipairs(s.foes) do
        if f.type==E.ENTITY_LEECH and f.variant==1 then explosiveLeech(s,f,arena)
        elseif (f.type==E.ENTITY_DINGLE or f.type==E.ENTITY_SQUIRT) and f.variant<=1 then fastDash(s,f,arena) end
        if f.type==E.ENTITY_HOPPER and f.variant<=1 and f.d<160 then s.hopping=true end
        if f.pushIn and f.d<205 and f.collides and not s.build.melee and s.p.inv==0 then
            if not s.push or f.pushIn<s.push.pushIn then s.push=f end
        end
        if f.airFrame or f.ragFrame or f.dartX or f.slap then
            approach(s,f)
        elseif f.buried then
            surface(s,f)
        elseif f.whistleIn or f.spitIn then
            muzzle(s,f)
        elseif f.riderIn then
            riderLane(s,f,arena)
        elseif f.dipsIn then
            dipBurst(s,f)
        elseif f.rushX then
            rushLane(s,f,arena)
        elseif f.releaseIn then
            prepareAttack(s,f,arena)
        elseif f.jumpFrame then
            -- The second variant obeys the same acceleration as 100.0 but
            -- can hit the outside wall before touching down.
            local h=Forecast.jump(f,f.jumpFrame,f.jumpX,f.jumpY)
            local function bound(x,y)
                return max(arena.x0+20+f.r,min(arena.x0+(arena.width-1)*40-20-f.r,x)),
                    max(arena.y0+20+f.r,min(arena.y0+(arena.size/arena.width-1)*40-20-f.r,y))
            end
            h.x,h.y=bound(h.x,h.y)
            for t=1,21 do h.pathX[t],h.pathY[t]=bound(h.pathX[t],h.pathY[t]) end
            h.hazard,h.r,h.weight="landing",f.r+12,1.9
            s.hazards[#s.hazards+1]=h
            if (h.x-s.p.x)^2+(h.y-s.p.y)^2<(f.r+142)^2 then s.urgent,s.chargeThreat=true,true end
        elseif f.beamX and f.warn<=14 and (f.beamY==0 or f.y<arena.y0+60) then
            s.hazards[#s.hazards+1]={hazard="beam",sourceId=f.id,x=f.x,y=f.y,
                dx=1320*f.beamX,dy=1320*f.beamY,
                vx=0,vy=0,r=28,weight=1.6,safeFor=f.warn,len2=1320^2,turn=0}
            s.incoming,s.urgent=true,true
        elseif not s.build.flying and (f.frontAge or f.splashIn) then
            ground(s,f)
        end
    end
end
return Forecast
