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

function Forecast.needs(t)
    return cues[t]~=nil or t==E.ENTITY_SISTERS_VIS or t==E.ENTITY_CONJOINED_FATTY
        or t==E.ENTITY_FAT_SACK or t==E.ENTITY_ETERNALFLY or t==E.ENTITY_WIDOW
        or t==E.ENTITY_REAP_CREEP or t==E.ENTITY_RING_OF_FLIES
end

function Forecast.observe(f,anim,frame,x,y,attached,v1x,v1y)
    local profile=cues[f.type]
    if profile then
        f.releaseIn,f.dashPace,f.spread,f.column,f.windupLead=nil,nil,nil,nil,nil
        local cue=profile[anim]
        if cue and f.variant==0 and frame and frame>=0 and frame<=cue.last
            and (not cue.pace or f.vx^2+f.vy^2<8^2) then
            local pace=cue.pace
            local lead=cue.lead
            if f.type==E.ENTITY_DINGLE and f.sub==2 and pace then pace,lead=21,4 end
            f.releaseIn,f.dashPace,f.spread,f.column=cue.release-frame,pace,cue.spread,cue.column
            f.windupLead=lead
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
        local nx,ny=dx/d,dy/d
        local reach=radius+10
        local left,right=arena.x0+20+p.r,arena.x0+(arena.width-1)*40-20-p.r
        local top,bottom=arena.y0+20+p.r,arena.y0+(arena.size/arena.width-1)*40-20-p.r
        local function inBounds(ux,uy) return ux>=left and ux<=right and uy>=top and uy<=bottom end
        local posOk=inBounds(f.x+reach*ny,f.y-reach*nx)
        local negOk=inBounds(f.x-reach*ny,f.y+reach*nx)
        if posOk and not negOk then side=1
        elseif negOk and not posOk then side=-1 end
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
local function fastDash(s,f)
    if not f.collides or s.p.inv>0 or s.build.melee then return end
    local speed=sqrt(f.vx*f.vx+f.vy*f.vy)
    if speed<7.5 then return end
    local nx,ny=f.vx/speed,f.vy/speed
    local dx,dy=s.p.x-f.x,s.p.y-f.y
    local span=speed>=16 and 325 or 285
    local along=dx*nx+dy*ny
    if along<=0 or along>=span or abs(dx*ny-dy*nx)>s.p.r+f.r+36 then return end
    s.bombLanes=s.bombLanes or {}
    s.bombLanes[#s.bombLanes+1]={x=f.x,y=f.y,nx=nx,ny=ny,r=s.p.r+f.r+22,span=span}
    s.urgent,s.chargeThreat=true,true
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
        if h.anchorX and h.hazard=="body" and not h.orbit then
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
        elseif (f.type==E.ENTITY_DINGLE or f.type==E.ENTITY_SQUIRT) and f.variant<=1 then fastDash(s,f) end
        if f.releaseIn then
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
