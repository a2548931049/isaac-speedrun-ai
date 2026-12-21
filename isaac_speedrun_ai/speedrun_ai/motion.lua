local Aim = include("speedrun_ai.aim")
local Patrol = include("speedrun_ai.patrol")
local Motion = {}
local Forecast=include("speedrun_ai.forecast")
local abs, min, max, sqrt = math.abs, math.min, math.max, math.sqrt
local cos, sin = math.cos, math.sin

local directions = {{0,0}}
for i=0,15 do
    local angle = math.pi * i / 8
    directions[#directions+1] = {cos(angle),sin(angle)}
end

local function unit(x,y)
    local len = sqrt(x*x+y*y)
    if len < 0.001 then return 0,0 end
    return x/len,y/len
end

local Danger = include("speedrun_ai.danger")
Motion.separation = Danger.separation

-- A locally increasing gap can end in a corner still inside the splash.
-- Before committing to a side, look for a straight retreat which clears
-- the landing footprint without crossing another pool (4LDK 4XZK).
local function splashExit(s,a,cost)
    local h,p=s.bloat,s.p
    if not h or not h.air or not h.splash or h.left<10
        or (p.x-h.x)^2+(p.y-h.y)^2>150^2 then return end
    local reach=min(200,(h.left-2)*s.build.moveSpeed)
    local best,point
    for i=2,#directions do
        local d=directions[i]
        local x=max(a.x0+36,min(a.x0+(a.width-1)*40-36,p.x+d[1]*reach))
        local y=max(a.y0+36,min(a.y0+(a.size/a.width-1)*40-36,p.y+d[2]*reach))
        local gap=sqrt((x-h.x)^2+(y-h.y)^2)
        local score=min(gap,180)-0.15*sqrt((x-p.x)^2+(y-p.y)^2)
        if gap>=155 and (not best or score>best) and a:walkable(p.x,p.y,x,y,p.r,cost) then
            local clear=true
            for _,pool in ipairs(s.avoid) do
                if pool.hazard=="pool" and Danger.separation(pool,p.x,p.y,x,y,0,h.left)<(pool.r+p.r+3)^2 then
                    clear=false
                    break
                end
            end
            if clear then best,point=score,{x=x,y=y} end
        end
    end
    return point
end

-- A shortest path through two covered shooters can be rejected forever
-- by the local dodge controller. After a stationary, blocked exchange,
-- price their firing space in the same flood used to choose the next lane.
local function avoidMuzzles(s,a,cost)
    for _,e in ipairs(s.foes) do
        if e.priority>0 and not e.boss and e.targetable and e.stable>=5 and e.vx^2+e.vy^2<1 then
            local reach=e.r+s.p.r+78
            local center=a:index(e.x,e.y)
            local steps=math.ceil(reach/40)
            for row=-steps,steps do
                for col=-steps,steps do
                    local i=center+row*a.width+col
                    local c=a.cells[i]
                    if c and (c.x-e.x)^2+(c.y-e.y)^2<reach^2 then cost[i]=max(cost[i] or 0,12) end
                end
            end
        end
    end
end

local function pickFiringPoint(s,arena,mem,f,cost)
    if not f then mem.lane=nil return nil end
    local p,b = s.p,s.build
    local dry=s.attackWindows and not s.boss and mem.exposedDry or mem.dry
    -- 7J0C DX4H, 1.121. A reachable square behind a rock kept
    -- winning the ordinary search while two spiders stayed sealed in.
    local lane=mem.lane
    mem.lane=nil
    -- Give the existing route around a shooter's muzzle time to finish.
    local laneDelay=f.priority>0 and 120 or 24
    if not s.boss and f.targetable and not (b.spectral or b.melee or b.remote or b.risky or b.wiz or s.origin)
        and f.stable>=5 and f.vx^2+f.vy^2<0.25 and dry>=max(laneDelay,2*b.delay)
        -- A clear diagonal ray into a recess still cannot be hit by
        -- cardinal tears. Commit to a reachable axis for a stalled Gush.
        and (not f.clear or (lane and lane.id==f.id)
            or (s.attackWindows and f.type==EntityType.ENTITY_GUSH and not b.analog and not b.homing)) then
        if f.priority>0 then avoidMuzzles(s,arena,cost) end
        lane=arena:firingLane(p,f,b,cost)
        if lane then
            mem.lane,mem.firingPoint=lane,nil
            s.seekingLane=true
            local block=lane.block
            if block then
                -- Several valid stands can alternate as the player crosses
                -- a cell edge. Fire as soon as the actual axis is open.
                local dx,dy=block.x-p.x,block.y-p.y
                local dist=sqrt(dx*dx+dy*dy)
                if min(abs(dx),abs(dy))<12 and dist>22 and dist<b.range
                    and arena:line(p.x,p.y,block.x-22*dx/dist,block.y-22*dy/dist,false) then
                    s.clearBlock=block
                end
            end
            return lane
        end
    end
    if dry==0 then mem.badLane=nil end
    local stalled = dry > max(58,b.charge+28,3*b.delay+16)
        and (not mem.badLane or mem.badLane.untilTime>s.time or s.time>mem.badLane.untilTime+25)
    if stalled and (not mem.badLane or s.time>mem.badLane.untilTime) then
        mem.badLane={x=p.x,y=p.y,untilTime=s.time+33}
    end
    local needPath = not f.clear or mem.stuck > 6 or stalled or f.engageRange~=nil
    if not needPath and (f.d > b.range or Aim.miss(f.tx-p.x,f.ty-p.y,b) > f.r+9) then
        local dx,dy = f.tx-p.x,f.ty-p.y
        local ax,ay = p.x,p.y
        local gap=min(f.ideal,b.range-8)
        if abs(dx)>abs(dy) then
            ay=f.ty
            if abs(dx)>b.range then ax=f.tx-(dx>0 and gap or -gap) end
        else
            ax=f.tx
            if abs(dy)>b.range then ay=f.ty-(dy>0 and gap or -gap) end
        end
        needPath = not arena:walkable(p.x,p.y,ax,ay,10,cost)
    end
    if not needPath or (not f.targetable and not f.bait and not stalled and f.d < f.ideal + 50) then
        mem.firingPoint = nil
        return nil
    end
    local fp = mem.firingPoint
    if fp and not s.nearPatrol and not fp.patrol and fp.time+7>s.time and fp.id == f.id and mem.stuck<5
        and (p.x-fp.x)^2 + (p.y-fp.y)^2 > 12^2 then return fp end
    if mem.stuck>=4 then cost.tight=true end
    if s.attackWindows and not s.boss and not b.melee and b.range>125 and dry>=45
        and f.priority>0 and f.targetable and not f.clear and f.stable>=5 then
        avoidMuzzles(s,arena,cost)
    end
    local tree = arena:flood(p.x,p.y,cost,arena.hasTimed and "timed")
    local best, idx = math.huge,nil
    for i,d in pairs(tree.dist) do
        local c = arena.cells[i]
        if not c.trap and not c.spikes and (cost[i] or 0) < 30 then
            local score = Aim.cost(c.x,c.y,f,b) + 6*d + (cost[i] or 0)*20
            -- Anchor the failed position, never a moving exclusion zone
            -- around the player. Otherwise two good firing lanes alternate.
            if stalled and abs(c.x-mem.badLane.x)+abs(c.y-mem.badLane.y)<72 then score = score + 126 end
            if score < best then
                if not arena:line(c.x,c.y,f.lineX,f.lineY,b.spectral and not f.bait)
                    or (f.sees and not f.sees(c.x,c.y)) then score=score+345 end
                if score < best then best,idx=score,i end
            end
        end
    end
    mem.firingPoint = nil
    if idx and idx==tree.start and f.sees and not f.clear then
        -- 1.19: the centre is visible but coasting even one unit short
        -- of it keeps the Host shut. Step inside the visible part of it.
        local c=arena.cells[idx]
        local dx,dy=unit(c.x-p.x,c.y-p.y)
        local x,y=c.x+6*dx,c.y+6*dy
        if f.sees(x,y) and arena:walkable(p.x,p.y,x,y,p.r,cost) then
            return {x=x,y=y}
        end
        if f.sees(c.x,c.y) then return {x=c.x,y=c.y} end
    elseif idx and idx ~= tree.start then
        if s.nearPatrol then
            local guide=Patrol.guide(s,arena,cost,tree,tree.start,idx)
            if guide then
                guide.time,guide.id,guide.patrol=s.time,f.id,true
                mem.firingPoint=guide
                return guide
            end
        end
        local x,y = arena:waypoint(tree,p,idx)
        mem.firingPoint = {x=x,y=y,time=s.time,id=f.id}
    end
    return mem.firingPoint
end

-- Fit to ordinary, unobstructed movement. The game damps the velocity
-- perpendicular to an active input more strongly than a neutral coast.
-- Velocity here is twice the value sampled by MC_POST_UPDATE.
local function accelerate(vx,vy,ax,ay,speed)
    if ax==0 and ay==0 then return vx*0.775,vy*0.775 end
    local impulse=0.225*speed+0.155*(vx*ax+vy*ay)
    return 0.62*vx+ax*impulse,0.62*vy+ay*impulse
end

-- Start turning before a straight retreat leaves no room to sidestep.
local function wallCost(a,x,y,r)
    local edge=min(x-a.x0-20,a.x0+(a.width-1)*40-20-x,
        y-a.y0-20,a.y0+(a.size/a.width-1)*40-20-y)
    return max(0,55+r-edge)
end

-- Only reserve a turn for a closing, moving blast zone. A stationary
-- explosive or a contact enemy with its own path keeps the usual scoring.
local function closingBurst(s,mem)
    local p=s.p
    if not s.attackWindows or s.incoming or p.inv>0 or s.build.immune or s.build.melee then return false end
    for _,f in ipairs(s.foes) do
        if f.boom and f.collides and f.d<185 and (p.x-f.x)*f.vx+(p.y-f.y)*f.vy>3*f.d then
            for _,h in ipairs(s.hazards) do
                if h.hazard=="landing" and h.sourceId==f.id and h.vx==f.vx and h.vy==f.vy then
                    -- A straight-moving explosive need not be chased
                    -- around a corner in the simulation. Require a recent
                    -- change of bearing from this particular pursuer.
                    if f.type==EntityType.ENTITY_MULLIGAN and f.variant==2 then
                        local old=mem.tracksAt==s.time-1 and mem.tracks and mem.tracks[f.id]
                        if old and old.type==f.type and old.variant==f.variant
                            and abs(old.vx*f.vy-old.vy*f.vx)>0.4 then
                            mem.blastTurn={id=f.id,at=s.time}
                        end
                        local turn=mem.blastTurn
                        if turn and turn.id==f.id and s.time-turn.at<=4 then s.burstTurn=f end
                    end
                    return true
                end
            end
        end
    end
    return false
end

-- Pick a space beyond the landing disc while it can still be crossed.
-- The normal evaluator checks intermediate positions against all other
-- hazards, including a second Monstro that has already landed.
local function jumpExit(s,a,cost)
    local j,p=s.descent,s.p
    if not j or j.left<9 then return end
    local reach=min(168,(j.left-6)*s.build.moveSpeed)
    local best,point
    for i=2,#directions do
        local dir=directions[i]
        local x=max(a.x0+36,min(a.x0+(a.width-1)*40-36,p.x+dir[1]*reach))
        local y=max(a.y0+36,min(a.y0+(a.size/a.width-1)*40-36,p.y+dir[2]*reach))
        local gap=sqrt((x-j.x)^2+(y-j.y)^2)-j.r-p.r
        if gap>8 and a:walkable(p.x,p.y,x,y,p.r,cost) then
            local score=min(gap,75)-wallCost(a,x,y,p.r)*0.55
            for _,h in ipairs(s.hazards) do
                if h~=j and (h.hazard=="body" or h.hazard=="landing") then
                    local d=Danger.separation(h,p.x,p.y,x,y,0,min(j.left,12))
                    score=score-3*max(0,h.r+p.r+20-sqrt(d))
                end
            end
            if not best or score>best then best,point=score,{x=x,y=y} end
        end
    end
    return point
end

-- Test actual lateral exits, including inner walls in non-rectangular rooms.
-- Keep a way to turn, but never score a cramped position like an actual hit.
local function retreatCost(a,x,y,r)
    local blocked=0
    for d=-38,38,76 do
        if not a:free(x+d,y,r) then blocked=blocked+1 end
        if not a:free(x,y+d,r) then blocked=blocked+1 end
    end
    return 0.85*wallCost(a,x,y,r)+blocked*blocked*22,blocked
end

-- Under converging fire, keep room to turn at both the midpoint and
-- the end of the plan. Cap the pull toward the middle in larger rooms.
local function spaceCost(s,a,x,y,r,vx,vy)
    if s.heart then
        -- In a radial barrage the middle is the muzzle. Keep room to
        -- cross between consecutive rays away from the spawning point.
        local dx,dy=x-s.heart.x,y-s.heart.y
        local radius=min(162,s.build.range*0.85)
        local gap=sqrt(dx*dx+dy*dy)-radius
        return min(450,gap*gap*0.035)+2*wallCost(a,x,y,r)
    end
    local dx=x-(a.x0+20*(a.width-1))
    local dy=y-(a.y0+20*(a.size/a.width-1))
    local d2=min(180^2,dx*dx+dy*dy)
    if not vx then return 0.018*d2+3*wallCost(a,x,y,r) end
    return 0.012*d2+2*wallCost(a,x,y,r)+0.02*max(0,dx*vx+dy*vy)
end

-- Only expand promising but exposed endpoints. Continue from the actual
-- predicted velocity, including the turn time needed to leave a wall.
function Motion.continuations(s,a,x,y,vx,vy,r,f,point)
    local count,hits,advance=0,0,0
    local distance=point and sqrt((point.x-x)^2+(point.y-y)^2)
    for j=2,#directions,2 do
        local dir=directions[j]
        local u,v,dx,dy=x,y,vx,vy
        local free=true
        for t=1,7 do
            local nx,ny=accelerate(dx,dy,dir[1],dir[2],s.build.moveSpeed)
            u,v=u+0.728*dx+0.272*nx,v+0.728*dy+0.272*ny
            dx,dy=nx,ny
            if (t%2==1 or s.build.moveSpeed>10) and not a:free(u,v,r) then free=false break end
        end
        if free and Danger.loss(s.steps[7],x,y,u,v)<35 then
            count=count+1
            if distance then
                advance=max(advance,distance-sqrt((point.x-u)^2+(point.y-v)^2))
            elseif f and hits<2 then
                hits=max(hits,Aim.followUp(s,a,f,u,v,dx,dy))
            end
        end
    end
    return count,hits,advance
end

-- A command is evaluated for up to 14 ticks. Only its first tick is ever
-- executed. The next decision starts from the real position and velocity.
local stops = Danger.times
-- At the inside edge of a wall (e.g. x=570 with size 10), the extra
-- 0.6 planning margin can make even a parallel slide look impossible.
-- Use the measured footprint there, and recheck it next update.
local function dodgeRadius(s,a)
    if s.dodgeRadius then return s.dodgeRadius end
    local p=s.p
    local r=min(15,max(8,p.r+0.6))
    -- A stationary warning can also require a wall slide. If the padded
    -- radius already intersects a wall, a legal move along it must not
    -- look like standing still inside the rollout.
    if (s.incoming or s.descent or s.urgent) and not a:free(p.x,p.y,r,nil,s.fight)
        and (s.boss or select(2,retreatCost(a,p.x,p.y,p.r))>=2) then
        r=min(r,max(2,p.r-0.05))
        if not a:free(p.x,p.y,r,nil,s.fight) then r=max(2,r-1) end
    end
    s.dodgeRadius=r
    return r
end

local function evaluate(s,arena,mem,f,point,ax,ay,best,save,resume)
    local p,b = s.p,s.build
    local surrounded=s.surrounded
    local aimWeight=surrounded and 0.06 or s.rotors and 0.12 or s.riderAim or s.chargeThreat and 0.2 or 1
    if surrounded then point=nil end
    -- Player.Velocity is sampled after friction. For a speed-1 player the
    -- observed cruise values were 4.36 velocity and 8.7 units per logic tick.
    -- Enemy and projectile velocities already use the full tick.
    local x,y,vx,vy,t0 = p.x,p.y,2*p.vx,2*p.vy,0
    if abs(ax)<0.025 then ax=0 end
    if abs(ay)<0.025 then ay=0 end
    local radius = dodgeRadius(s,arena)
    local loss = ((ax-mem.mx)^2+(ay-mem.my)^2)*1.65
    local chase=s.pursuit
    local cx,cy,cvx,cvy
    if chase then
        if resume then cx,cy,cvx,cvy=resume.cx,resume.cy,resume.cvx,resume.cvy
        else cx,cy,cvx,cvy=chase.x,chase.y,chase.vx,chase.vy end
    end
    local hitWall, scoreAtMid = false,0
    if not resume and f and not point and f.fireAt==0 then
        local u,v=accelerate(vx,vy,ax,ay,b.moveSpeed)
        local launchX,launchY=0.54*vx+0.66*u,0.54*vy+0.66*v
        loss=loss+aimWeight*1.6*Aim.shotCost(x,y,launchX/0.96,launchY/0.96,f,b)
    end
    -- A small footprint underestimate can predict a perfect slide along a
    -- rock when the engine has already stopped us. Unpin toward the centre.
    if mem.stuck>=4 and not s.urgent then
        local c=arena.cells[arena:index(p.x,p.y)]
        if c then
            local dx,dy=c.x-p.x,c.y-p.y
            if dx*dx+dy*dy>8^2 then loss=loss+max(0,16-ax*dx-ay*dy)*8 end
        end
    end
    if resume then
        x,y,vx,vy,t0=resume.x,resume.y,resume.vx,resume.vy,stops[resume.stop]
        loss,hitWall=resume.loss,resume.wall
    end
    for j=resume and resume.stop+1 or 1,6 do
        local t=stops[j]
        local dt = t-t0
        local u,v=x+vx*0.728,y+vy*0.728
        for k=1,dt-1 do
            vx,vy=accelerate(vx,vy,ax,ay,b.moveSpeed)
            u,v=u+vx,v+vy
        end
        vx,vy=accelerate(vx,vy,ax,ay,b.moveSpeed)
        u,v=u+vx*0.272,v+vy*0.272
        local surface = s.fight and true or s.fixedSpikes and "fixed" or nil
        if not arena:free(u,v,radius,nil,surface) or (dt==3 and not arena:free((x+u)/2,(y+v)/2,radius,nil,surface)) then
            hitWall = true
            if arena:free(u,y,radius,nil,surface) then v,vy=y,0
            elseif arena:free(x,v,radius,nil,surface) then u,vx=x,0
            else u,v,vx,vy=x,y,0,0 end
            loss = loss + (j<=2 and 8 or 2)
        end
        if #s.steps[j]>0 then
            loss = loss + Danger.loss(s.steps[j],x,y,u,v)*(1.12-0.055*t)*(s.crossfire and 2.5 or 1)
        end
        if s.coverX and (j==3 or j==6) then
            loss=loss+28*sqrt((s.coverX-u)^2+(s.coverY-v)^2)
        end
        -- The warning is renewed every tick. Do not keep deferring
        -- the sidestep as its source slides toward the player.
        if s.ghost and j<=3 then
            local h=s.ghost
            local gap=s.ghostSide*(v-h.y-t*h.vy)-p.r-19
            loss=loss+80*min(3.2,max(0,4-gap))^2
        end
        if s.preparing and (j==3 or j==6) then
            loss=loss+Forecast.cost(s.preparing,u,v,t)
        end
        if s.bombLanes and (j==3 or j==6) then
            loss=loss+Forecast.bombCost(s.bombLanes,u,v)
        end
        -- The chasing twin turns *after* we turn. Straight-line hazard
        -- sweeps alone can reward circling back across its path (5.2052).
        -- Carry its projected position through each candidate's turn.
        if chase then
            local dx,dy=(u-x)/dt,(v-y)/dt
            for k=0,dt-1 do
                local rx,ry=x+k*dx-cx,y+k*dy-cy
                local scale=chase.pace/max(1,sqrt(rx*rx+ry*ry))
                local drag=chase.drag or 0.5
                cvx,cvy=drag*cvx+(1-drag)*rx*scale,drag*cvy+(1-drag)*ry*scale
                cx,cy=cx+cvx,cy+cvy
            end
            local gap=sqrt((cx-u)^2+(cy-v)^2)-chase.r-p.r
            if chase.blast then
                -- Keep an exit after the initial impulse decays and the
                -- hunter turns back. The straight sweep is still scored.
                loss=loss+max(0,40-gap)*t*t/10
            else
                loss=loss+max(0,24-gap)^2*(1-0.04*t)
                if gap<3 then loss=loss+1500 end
            end
        end
        if loss > best + 20 then return loss end
        x,y,t0 = u,v,t
        if s.rotors and (j==3 or j==6) then
            loss=loss+0.35*spaceCost(s,arena,x,y,p.r)
        end
        if (s.whistle or s.spit) and (j==3 or j==6) then
            loss=loss+(s.whistle and 4 or 0.75)*wallCost(arena,x,y,p.r)
        end
        if s.turnSpace and (j==3 or j==6) then
            local depth=s.turnSpace[arena:index(x,y)] or 0
            loss=loss+min(5,depth)*(j==3 and 48 or 120)
        end
        if s.crossSteps and (j==3 or j==6) then
            local turns=s.crossSteps[arena:index(x,y)] or 0
            loss=loss+min(5,turns)*(j==3 and 48 or 120)
        end
        if s.deadEnds and (j==3 or j==6) then
            local depth=s.deadEnds[arena:index(x,y)] or 0
            loss=loss+min(5,depth)*(j==3 and 90 or 220)
        end
        if s.strikes and (j==3 or j==6) then
            -- An arc may still be overhead when we enter the future
            -- impact zone. Allow time to brake and turn before landing.
            for _,h in ipairs(s.strikes) do
                local room=116-0.5*b.moveSpeed*max(0,h.left-t-4)
                local shortfall=room-sqrt((x-h.x)^2+(y-h.y)^2)
                if shortfall>0 then loss=loss+shortfall*(j==3 and 1.6 or 3) end
            end
        end
        if s.touchdown and not b.melee and (j==3 or j==6) then
            local land=s.touchdown
            local distance=sqrt((x-land.x)^2+(y-land.y)^2)
            -- Budget for the first wave of adds. A collision with a
            -- visible threat must still cost more than this preference.
            loss=loss+max(0,112-distance)*(j==3 and 1.8 or 3.4)
        end
        if s.bloat and (j==3 or j==6) then
            local h=s.bloat
            local dx,dy=x-h.x,y-h.y
            local space=0
            if h.splash and not h.exit then
                -- Keep clear of the random scatter until individual pools
                -- can be observed. This also applies while targeting adds.
                space=max(0,174-sqrt(dx*dx+dy*dy))
            end
            if not h.air then
                -- From below the two vertical beams leave no central gap.
                -- A shot from above, or level with the body, stays viable.
                if dy>-40 then space=space+max(0,64-abs(dx)) end
                space=space+max(0,39-abs(dy+40))
            end
            loss=loss+space*(j==3 and 2 or 4)
        end
        if s.satan and (j==3 or j==6) and not b.melee then
            -- Satan Phase 2 fires downward mouth and hand Brimstone beams.
            -- Fight from the horizontal flanks around y=satan.y.
            local h=s.satan
            local dx,dy=x-h.x,y-h.y
            if dy>-15 then
                local space=max(0,84-abs(dx))+max(0,dy-24)*0.45
                loss=loss+space*(j==3 and 1.8 or 3.6)
            end
        end
        if s.laserBoss and (j==3 or j==6) and not b.melee then
            local h=s.laserBoss
            local offset=y-h.y-max(-28,min(28,t*h.vy))
            local gap=abs(offset)
            local reach=min(76,b.range*0.6)
            if abs(x-h.x)<340 then
                -- When the boss is near a wall there may be no safe
                -- shooting lane on that side, even at full speed.
                if abs(p.y-h.y)<42 then
                    if h.y-(arena.y0+20+radius)<reach+20 then gap=offset
                    elseif arena.y0+(arena.size/arena.width-1)*40-20-radius-h.y<reach+20 then gap=-offset end
                end
                loss=loss+max(0,reach-gap)*(j==3 and 2.5 or 5)
            end
        end
        if j == 3 then
            -- An imminent charge can leave just one narrow sidestep.
            -- Keep collision costs but defer the preference for open space
            -- until the player is out of the predicted lane.
            if s.rush and not s.chargeThreat then loss=loss+retreatCost(arena,x,y,p.r)*0.7 end
            if surrounded then loss=loss+spaceCost(s,arena,x,y,p.r)
            elseif s.volley then loss=loss+wallCost(arena,x,y,p.r) end
            if s.pockets and not point and not surrounded and not s.coverX and not s.bloat and not s.touchdown then
                local pk=s.pockets[arena:index(x,y)] or 110
                if pk>0 then loss=loss+pk*(s.chargeThreat and 0.22 or 0.42) end
            end
            if point then scoreAtMid = sqrt((x-point.x)^2+(y-point.y)^2)
            elseif f then scoreAtMid = Aim.cost(x,y,f,b,f.mid,vx,vy) end
        end
        if f and not point and t==f.fireAt then
            loss=loss+aimWeight*Aim.shotCost(x,y,vx,vy,f,b)
        end
        if save and j==save.stop then
            save.x,save.y,save.vx,save.vy=x,y,vx,vy
            if chase then save.cx,save.cy,save.cvx,save.cvy=cx,cy,cvx,cvy end
            save.wall,save.loss=hitWall,loss
            if save.stop==1 then return loss end
        end
    end
    -- Prefer a sidestep over outrunning a bullet straight into a dead end.
    if s.closingBurst then
        -- Keep at least one axis open beyond the 14-tick endpoint. Allow
        -- a slide along a single wall. This is not a collision radius.
        local dx=min(x-arena.x0,arena.x0+(arena.width-1)*40-x)-20-p.r
        local dy=min(y-arena.y0,arena.y0+(arena.size/arena.width-1)*40-y)-20-p.r
        loss=loss+18*min(60,max(0,110-max(dx,dy)))
    end
    -- The endpoint should still be safe if we stop there to fire.
    local linger=#s.steps[7]>0 and Danger.loss(s.steps[7],x,y,x,y) or 0
    loss=loss+(surrounded and 0.01 or 0.09)*linger
    if point then
        loss = loss + scoreAtMid*0.76 + sqrt((x-point.x)^2+(y-point.y)^2)*1.23
    elseif f then
        loss = loss + aimWeight*(scoreAtMid*0.74 + Aim.cost(x,y,f,b,f.far,vx,vy))
        if surrounded then
            loss=loss+spaceCost(s,arena,x,y,p.r,vx,vy)
        elseif f.clear and not arena:line(x,y,f.lineX,f.lineY,b.spectral) then loss=loss+70 end
        if loss>best+20 then return loss end
        if not b.melee then
            local sides = 0
            if not arena:free(x+25,y,radius) then sides=sides+1 end
            if not arena:free(x-25,y,radius) then sides=sides+1 end
            if not arena:free(x,y+25,radius) then sides=sides+1 end
            if not arena:free(x,y-25,radius) then sides=sides+1 end
            loss = loss + sides*sides * (f.boss and 18 or 9)
        end
    end
    if s.volley and not surrounded then loss=loss+2*wallCost(arena,x,y,p.r) end
    if s.rush and not s.chargeThreat then loss=loss+retreatCost(arena,x,y,p.r) end
    if s.pockets and not point and not surrounded and not s.coverX and not s.bloat and not s.touchdown then
        local pk=s.pockets[arena:index(x,y)] or 120
        local dx,dy=arena:localSpan(x,y,p.r)
        local corner=max(0,70-max(dx,dy))
        local scale=s.chargeThreat and 0.65 or 1
        loss=loss+scale*(pk+1.65*corner)+(not s.volley and not s.chargeThreat and 0.55*max(0,36-min(dx,dy)) or 0)
    end
    if hitWall and mem.stuck > 4 then loss=loss+75 end
    if mem.stuck>5 and (x-p.x)^2+(y-p.y)^2<20^2 then loss=loss+120 end
    if s.mom and not b.melee then
        -- Keep an escape lane between the four hands. The middle is also
        -- the best place to switch fire between exposed eyes.
        local dx,dy=abs(x-320),abs(y-280)
        loss=loss+0.42*(dx+dy)+max(0,dx-147)*3+max(0,dy-78)*3.8
    end
    local c = arena.cells[arena:index(x,y)]
    if c and c.slow then loss=loss+22 end
    if f and not f.targetable and ax==0 and ay==0 then loss=loss+13 end
    if s.followThrough and loss<best and #s.steps[7]>0 and (hitWall or wallCost(arena,x,y,p.r)>28)
        and linger>10 then
        local exits,hits,advance=Motion.continuations(s,arena,x,y,vx,vy,radius,f,point)
        if exits==0 then loss=loss+22
        elseif point then loss=loss+0.18*max(0,4*b.moveSpeed-advance)
        elseif f and f.straight and not surrounded and mem.dry>2*b.delay then
            loss=loss+(2-hits)*4
        end
    end
    return loss
end

-- A Super Troll Bomb follows a changing target. Staying just beyond its
-- current radius leads to a dead end. Consider the next several tiles,
-- including routes that first turn aside to escape from a corner.
local function escapeChaser(s,a,m,cost)
    local h,p=s.hunter,s.p
    if not h then return nil end
    local old=m.retreat
    if old and old.untilTime>s.time and
        (old.x-p.x)^2+(old.y-p.y)^2>24^2 then return old end
    local tree=a:flood(p.x,p.y,cost)
    local best,selected=math.huge,nil
    local limit=min(340,34*s.build.moveSpeed+34)
    for i,d in pairs(tree.dist) do
        local c=a.cells[i]
        if d<=10 and not c.trap and not c.spikes and not c.plate and not cost[i] then
            local dx,dy=c.x-p.x,c.y-p.y
            local distance=sqrt(dx*dx+dy*dy)
            if distance>=94 and distance<limit then
                local u,v=c.x-h.x,c.y-h.y
                local spacing=min(sqrt(u*u+v*v),sqrt((u-h.vx*9)^2+(v-h.vy*9)^2))
                for _,b in ipairs(s.bombs) do
                    if b~=h and b.hunter then
                        spacing=min(spacing,sqrt((c.x-b.x-b.vx*8)^2+(c.y-b.y-b.vy*8)^2))
                    end
                end
                local score=d*6+abs(distance-limit*0.76)*0.25-min(spacing,h.r+210)
                if score<best then
                    local nx,ny=a:waypoint(tree,p,i)
                    local vx,vy=nx-p.x,ny-p.y
                    local len=max(1,sqrt(vx*vx+vy*vy))
                    -- Reject a nominally distant destination whose first
                    -- segment points back into the chasing bomb.
                    local toward=((h.x-p.x)*vx+(h.y-p.y)*vy)/len
                    score=score+max(0,toward)*3+max(0,100-len)*0.7
                    local space=0
                    for _,step in ipairs(a.dirs) do
                        local n=a.cells[i+step]
                        if n and not n.blocked and not n.trap and not n.spikes then space=space+1 end
                    end
                    score=score+(4-space)*26
                    if score<best then
                        best=score
                        selected={x=nx,y=ny,untilTime=s.time+11}
                    end
                end
            end
        end
    end
    m.retreat=selected
    return selected
end

-- At the start of a chase near a wall, repeatedly switching between two
-- distant waypoints can cancel all lateral speed. Choose an open side and
-- curve into the long lane. Only do this while pursuit is the sole hazard.
local function wallTurn(s,a,m,cost)
    local p,h=s.p,s.hunter
    if not h or s.fight or h.age>=32 or m.stuck>=2 or m.escape then return end
    for _,z in ipairs(s.hazards) do if not z.hunter then return end end
    local speed=s.build.moveSpeed
    local turn=m.turn
    if not turn or turn.last~=s.time-1 or turn.count~=#s.bombs then
        if h.age>8 or h.d2<160^2 then return end
        local best=-math.huge
        turn=nil
        for j=2,17,4 do
            local nx,ny=directions[j][1],directions[j][2]
            if not a:free(p.x-26*nx,p.y-26*ny,p.r) then
                for sign=-1,1,2 do
                    local tx,ty=-sign*ny,sign*nx
                    local dist=0
                    for step=10,220,10 do
                        if not a:walkable(p.x,p.y,p.x+tx*step,p.y+ty*step,p.r,cost) then break end
                        dist=step
                    end
                    if dist>speed*9 then
                        local x,y=p.x+tx*(dist-14),p.y+ty*(dist-14)
                        local length=min(330,36*speed)
                        local score=(p.x-h.x)*tx+(p.y-h.y)*ty+dist*0.25
                        if score>best and a:walkable(x,y,x+nx*length,y+ny*length,p.r,cost) then
                            best=score
                            turn={x=x,y=y,tx=tx,ty=ty,nx=nx,ny=ny,count=#s.bombs,id=h.id}
                        end
                    end
                end
            end
        end
        if not turn then return end
        m.turn=turn
    end
    local remaining=(turn.x-p.x)*turn.tx+(turn.y-p.y)*turn.ty
    local dx,dy=turn.tx,turn.ty
    if remaining<speed*7 then
        local angle=remaining>0 and 0.4 or 0
        dx,dy=turn.nx*cos(angle)+turn.tx*sin(angle),turn.ny*cos(angle)+turn.ty*sin(angle)
    end
    local u,v=p.x+2*p.vx+3*speed*dx,p.y+2*p.vy+3*speed*dy
    if not a:walkable(p.x,p.y,u,v,p.r,cost) then m.turn=nil return end
    turn.last=s.time
    return {mx=dx,my=dy,action="escape"}
end

-- Two pursuers can close both ends of a short retreat along the wall.
-- If they are still far apart and freshly spawned, use an open centre
-- lane while they are turning. Abort on any new danger or obstruction.
local function splitEscape(s,a,m,cost)
    local p=s.p
    if s.fight or not s.hunter or #s.bombs~=2 or m.escape or m.stuck>=2 then return end
    local one,two=s.bombs[1],s.bombs[2]
    if not one.hunter or not two.hunter or #cost.guards>0 then return end
    for _,z in ipairs(s.hazards) do if not z.hunter then return end end
    local plan=m.splitEscape
    if plan and plan.last==s.time-1 and plan.untilTime>s.time
        and (one.id==plan.a or two.id==plan.a) and (one.id==plan.b or two.id==plan.b) then
        local dx,dy=plan.x-p.x,plan.y-p.y
        if dx*dx+dy*dy<40^2 or not a:walkable(p.x,p.y,plan.x,plan.y,p.r+1,cost) then return end
        plan.last=s.time
        if s.time<plan.wait and s.hunter.d2>115^2 then return {mx=0,my=0,action="escape"} end
        plan.wait=s.time
        local mx,my=unit(dx,dy)
        return {mx=mx,my=my,action="escape"}
    end
    if max(one.age,two.age)>6 or s.build.moveSpeed<6.5 then return end
    local dx,dy=(one.x+two.x)/2-p.x,(one.y+two.y)/2-p.y
    local d=sqrt(dx*dx+dy*dy)
    if d<160 or d>28*s.build.moveSpeed+50 then return end
    dx,dy=dx/d,dy/d
    local spread=abs((one.x-two.x)*dy-(one.y-two.y)*dx)
    local skew=abs((one.x-two.x)*dx+(one.y-two.y)*dy)
    if spread<130 or skew>38 then return end
    local reach=d+195
    local x,y=p.x+dx*reach,p.y+dy*reach
    if not a:walkable(p.x,p.y,x,y,p.r+3,cost) then return end
    -- FABW EVVQ exploded at age 74. Budget three ticks for acceleration
    -- and stop waiting earlier if either pursuer closes the initial gap.
    local wait=max(0,min(35,71-math.ceil(reach/s.build.moveSpeed)-max(one.age,two.age)))
    m.splitEscape={x=x,y=y,last=s.time,wait=s.time+wait,untilTime=s.time+wait+math.ceil(reach/s.build.moveSpeed)+6,
        a=one.id,b=two.id}
    return {mx=0,my=0,action="escape"}
end

local Hunt=include("speedrun_ai.hunt")
local shove=include("speedrun_ai.shove")

-- After a clear the pursuer turns with us. Compare bends in both
-- directions, keeping the second leg inside the room. A newly observed
-- projectile, trap or other hazard goes back to the joint dodge planner.
local function runout(s,a,m,cost)
    local p,b=s.p,s.hunter
    if not b or s.fight or m.escape or m.stuck>=2 or s.incoming or #s.bombs>3 then return end
    -- The wall opening already committed to the long lane. Keep its
    -- follow-up as long as we are still escaping the same group.
    if m.turn and m.turn.last and #s.bombs==m.turn.count then
        for _,h in ipairs(s.bombs) do if h.id==m.turn.id then return end end
    end
    local bodies={}
    for _,h in ipairs(s.hazards) do
        if h.hazard=="body" then bodies[#bodies+1]=h
        elseif not h.hunter then return end
    end
    for _,h in ipairs(s.bombs) do if not h.hunter then return end end
    local old=m.bend
    if old and old.time+3>s.time and old.id==b.id and old.count==#s.bombs
        and (#bodies==0 or #bodies==1 and bodies[1].d>95) and #cost.guards==0
        and a:free(p.x+2*p.vx+old.mx,p.y+2*p.vy+old.my,p.r) then
        return old
    end
    local speed=s.build.moveSpeed
    local horizon=min(32,math.ceil(250/speed))
    local best,cmd=math.huge,nil
    local xs,ys={},{}
    local function test(first,nextDir,split)
        local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
        local loss=3*((m.mx-first[1])^2+(m.my-first[2])^2)
        for t=1,horizon do
            local dir=t<=split and first or nextDir
            local dx,dy=accelerate(vx,vy,dir[1],dir[2],speed)
            x,y=x+0.728*vx+0.272*dx,y+0.728*vy+0.272*dy
            vx,vy=dx,dy
            if not a:free(x,y,p.r) then return end
            for _,h in ipairs(bodies) do
                local gap=sqrt((x-h.x-t*h.vx)^2+(y-h.y-t*h.vy)^2)-p.r-h.r
                if gap<6 then return end
                loss=loss+max(0,95-gap)*(1-t/36)
            end
            xs[t],ys[t]=x,y
        end
        for _,h in ipairs(cost.guards) do
            for t=1,horizon,2 do
                if (xs[t]-h.x)^2+(ys[t]-h.y)^2<(p.r+h.r+5)^2 then return end
            end
        end
        for _,h in ipairs(s.bombs) do
            local u,v,dx,dy=h.x,h.y,h.vx,h.vy
            local drift=min(0.9,max(0.8,1-1/max(5,sqrt(dx^2+dy^2))))
            for t=1,horizon do
                local rx,ry=xs[t]-u,ys[t]-v
                local k=1/max(1,sqrt(rx*rx+ry*ry))
                if h.age+t<20 then dx,dy=dx*0.8,dy*0.8 end
                dx,dy=drift*dx+rx*k,drift*dy+ry*k
                u,v=u+dx,v+dy
                local gap=sqrt((xs[t]-u)^2+(ys[t]-v)^2)-h.r-p.r
                local risk=max(0,75-gap)
                loss=loss+(risk+max(0,4-gap)*5)*min(1,(h.age+t)/34)
                if loss>=best then return end
            end
        end
        loss=loss+0.5*retreatCost(a,x,y,p.r)
        if loss<best then
            best=loss
            cmd={mx=first[1],my=first[2],action="escape",time=s.time,id=b.id,count=#s.bombs}
        end
    end
    for i=2,17 do
        test(directions[i],directions[i],horizon)
        for offset=-6,6,2 do
            if offset~=0 then
                local dir=directions[2+(i-2+offset)%16]
                test(directions[i],dir,horizon//3)
                test(directions[i],dir,horizon*2//3)
            end
        end
    end
    m.bend=cmd
    return cmd
end

-- Gemini changes direction as it chases us. Near a wall, turn toward
-- open ground before another backward step removes both lateral exits.
local function evadeRush(s,a,m,cost)
    local h,p=s.gemini,s.p
    if not h or s.build.melee then return end
    local dx,dy=p.x-h.x,p.y-h.y
    local d=max(1,sqrt(dx*dx+dy*dy))
    local ex,ey=dx/d,dy/d
    local old=m.evade
    if old and old.id==h.id and old.untilTime>s.time and d<210 and
        (old.x-p.x)^2+(old.y-p.y)^2>22^2 then return old end
    if d>=175 or h.vx*ex+h.vy*ey<=3 or a:walkable(p.x,p.y,p.x+ex*92,p.y+ey*92,p.r,cost) then return end
    local tree=a:flood(p.x,p.y,cost)
    local best,point
    for i,dist in pairs(tree.dist) do
        local cell=a.cells[i]
        local x,y=cell.x-p.x,cell.y-p.y
        local side=abs(x*ey-y*ex)
        if side>=85 and dist<=6 and not cell.trap and not cost[i] then
            local along=x*ex+y*ey
            local wx,wy=a:waypoint(tree,p,i)
            local lateral=abs((wx-p.x)*ey-(wy-p.y)*ex)
            local loss=0.4*abs(side-132)+0.6*abs(along)+dist*8-min(lateral,72)
                +retreatCost(a,cell.x,cell.y,p.r)*0.35
            if lateral>18 and (not best or loss<best) then
                point={x=wx,y=wy,id=h.id,untilTime=s.time+20}
                best=loss
            end
        end
    end
    m.evade=point
    return point
end

-- A square strictly inside this Chebyshev clearance cannot touch a
-- blocked cell. Outside it every sample still uses the full footprint.
local function openBox(a,p,r)
    local gap=min(p.x-a.x0,a.x0+(a.width-1)*40-p.x,p.y-a.y0,a.y0+(a.size/a.width-1)*40-p.y)
    for i=0,a.size-1 do
        local c=a.cells[i]
        if c.blocked or c.trap or c.spikes then
            gap=min(gap,max(abs(c.x-p.x),abs(c.y-p.y)))
        end
    end
    return gap-20-r
end

-- When even an early turn predicts contact, search a few distinct
-- corridors through the volley. Group states by where inertia takes
-- them, so braking and accelerating at the same point stay distinct.
-- Reject a partial path unless it survives the entire prediction.
local function weave(s,a)
    local p=s.p
    local close,total=0,0
    for _,h in ipairs(s.hazards) do
        if h.hazard=="shot" then
            total=total+1
            if Danger.separation(h,p.x,p.y,p.x,p.y,0,12)<40^2 then close=close+1 end
        end
    end
    -- A tight ring needs finer separation between viable inputs.
    -- Preserve the cheaper search when most shots belong to later waves.
    local tight=close>=10 and close>=0.75*total
    local refine=s.attackWindows and tight
    local width,spacing=refine and 64 or tight and 32 or 16,refine and 3 or tight and 4 or 6
    local frontier={{x=p.x,y=p.y,vx=2*p.vx,vy=2*p.vy,loss=0}}
    local radius=dodgeRadius(s,a)
    local gap=openBox(a,p,radius)
    local left,right,top,bottom=p.x-gap,p.x+gap,p.y-gap,p.y+gap
    local function cheaper(u,v)
        if u.loss==v.loss then return u.cell<v.cell end
        return u.loss<v.loss
    end
    for j=1,6 do
        local nextLayer,cells={},{}
        local ceiling=math.huge
        local dt=stops[j]-(stops[j-1] or 0)
        for i=1,min(width,#frontier) do
            local from=frontier[i]
            for k=1,#directions do
                local dir=directions[k]
                local x,y,vx,vy=from.x,from.y,from.vx,from.vy
                local open=true
                for t=1,dt do
                    local dx,dy=accelerate(vx,vy,dir[1],dir[2],s.build.moveSpeed)
                    x,y=x+0.728*vx+0.272*dx,y+0.728*vy+0.272*dy
                    vx,vy=dx,dy
                    if (x<=left or x>=right or y<=top or y>=bottom)
                        and not a:free(x,y,radius) then open=false break end
                end
                if open and from.loss<=ceiling then
                    local cell=((x+2*vx)//spacing)*4096+(y+2*vy)//spacing
                    local node=cells[cell]
                    -- Subsequent penalties are nonnegative. A cheaper prefix
                    -- in the same cell can reject this state without scoring.
                    local loss=1000
                    if not node or from.loss<node.loss then
                        loss=Danger.loss(s.steps[j],from.x,from.y,x,y,1000)
                    end
                    if loss<1000 then
                        loss=from.loss+loss*(1.12-0.055*stops[j])+wallCost(a,x,y,p.r)*0.2
                        if j==6 then
                            loss=loss+spaceCost(s,a,x,y,p.r,vx,vy)*0.1
                        elseif refine and (not node or loss<node.loss) then
                            -- When several paths reach the same narrow gap,
                            -- prefer one whose momentum still leaves a way out.
                            -- A future cost changes ranking, never hit geometry.
                            loss=loss+0.45*Danger.loss(s.steps[j+1],x,y,x+2*vx,y+2*vy)
                        end
                        if not node then
                            node={cell=cell}
                            cells[cell],nextLayer[#nextLayer+1]=node,node
                        end
                        if not node.loss or loss<node.loss then
                            node.x,node.y,node.vx,node.vy=x,y,vx,vy
                            node.loss,node.prev,node.dir=loss,from,dir
                            if j==6 then ceiling=min(ceiling,loss) end
                        end
                    end
                end
            end
        end
        if #nextLayer==0 then return end
        table.sort(nextLayer,cheaper)
        frontier=nextLayer
    end
    local path,node={keep=refine and 4 or 1},frontier[1]
    for j=6,1,-1 do
        for t=(stops[j-1] or 0)+1,stops[j] do path[t]=node.dir end
        node=node.prev
    end
    return path
end

-- Revalidate a previously safe suffix if the shifted two-tick sampling
-- grid fails to find a gap. New hazards and the actual velocity win.
local function remainder(s,a,plan)
    if not plan then return end
    local p=s.p
    local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
    local offset=s.time-plan.time
    if offset<1 or offset>(plan.keep or 1) then return end
    for j=1,6 do
        local u,v=x,y
        for t=(stops[j-1] or 0)+1,stops[j] do
            local d=plan[t+offset]
            local dx,dy=accelerate(vx,vy,d and d[1] or 0,d and d[2] or 0,s.build.moveSpeed)
            u,v=u+0.728*vx+0.272*dx,v+0.728*vy+0.272*dy
            vx,vy=dx,dy
            if not a:free(u,v,dodgeRadius(s,a)) then return end
        end
        if Danger.loss(s.steps[j],x,y,u,v)>=1000 then return end
        x,y=u,v
    end
    return plan[offset+1]
end

-- A shot at the wall can overlap Isaac for one tick between the
-- two-tick planning samples. If the chosen command actually clips
-- a shot next tick, test a small stick adjustment before publishing.
local function correctContact(s,a,mx,my)
    if not s.imminent then return mx,my end
    local p=s.p
    local function clearance(dx,dy)
        local vx,vy=accelerate(2*p.vx,2*p.vy,dx,dy,s.build.moveSpeed)
        local x=p.x+1.456*p.vx+0.272*vx
        local y=p.y+1.456*p.vy+0.272*vy
        if not a:free(x,p.y,p.r) then x=p.x end
        if not a:free(x,y,p.r) then y=p.y end
        local gap=math.huge
        for _,h in ipairs(s.imminent) do
            gap=min(gap,sqrt((x-h.x)^2+(y-h.y)^2)-h.r)
        end
        return gap
    end
    local best=clearance(mx,my)
    if best>=0 then return mx,my end
    local x,y=mx,my
    for i=1,#directions do
        local d=directions[i]
        local change=(d[1]-mx)^2+(d[2]-my)^2
        if change<=1.01 then
            local gap=clearance(d[1],d[2])-0.1*change
            if gap>best then best,x,y=gap,d[1],d[2] end
        end
    end
    if best>=0 then return x,y end
    return mx,my
end

-- If ordinary Globins are all behind the leader, a full surround search
-- can turn Isaac back into the column. Predict the front body's turn and
-- keep the usual collision checks for the followers and the wall.
local function columnLeader(s)
    -- Match the three-body minimum in escapeLane. A flanker can lose
    -- collision for a tick, briefly leaving only two visible bodies.
    if s.boss or s.build.melee or s.p.inv>0 or #s.hazards<3 then return end
    local lead
    for _,h in ipairs(s.hazards) do
        if h.hazard~="body" or h.type~=EntityType.ENTITY_GLOBIN or h.variant~=0
            or h.boom or h.pathX or not h.d then return end
        if h.d<155 and h.vx^2+h.vy^2>1.5^2 and (not lead or h.d<lead.d) then lead=h end
    end
    if not lead then return end
    local dx,dy=lead.x-s.p.x,lead.y-s.p.y
    for _,h in ipairs(s.hazards) do
        -- A flanker more than 60 degrees off this bearing needs its own
        -- pursuit forecast. Hand it back to the pack planner.
        if (h.x-s.p.x)*dx+(h.y-s.p.y)*dy<0.5*h.d*lead.d then return end
    end
    lead.pace=max(4.8,sqrt(lead.vx^2+lead.vy^2))
    return lead
end

-- Near a wall, backing away from the closest enemy can leave no exit from
-- the group. Check a sustained sidestep against all pursuers. Defer to the
-- normal joint planner for fast pairs, incoming shots and other hazards.
local function escapeLane(s,a,mx,my)
    if not s.attackWindows or s.build.melee or s.p.inv>0 or s.boss
        or #s.hazards<3 or #s.hazards>10 or s.preparing or s.pursuit then return mx,my end
    local p,speed=s.p,s.build.moveSpeed
    -- Veto a lane against the whole pack. Predicting just the closest
    -- pursuer can recommend crossing directly through its neighbours.
    local pack=false
    for _,h in ipairs(s.hazards) do
        if h.type==EntityType.ENTITY_GLOBIN or (h.type==EntityType.ENTITY_SKINNY and h.variant==2) then
            pack=true
            break
        end
    end
    if not (pack or s.chased) then return mx,my end
    local n,nearest=0,math.huge
    for _,h in ipairs(s.hazards) do
        local skinny=pack and h.type==EntityType.ENTITY_SKINNY and h.variant==2
        if (not h.chaser and not skinny) or h.hazard~="body" or h.boom or h.pathX or not h.d then return mx,my end
        if h.d<180 then
            -- Accelerating from rest covers about 14 cruise steps in 18
            -- ticks. A useful lane needs a full body clearance left over.
            if not pack and h.vx*h.vx+h.vy*h.vy>max(0,(14*speed-h.r-p.r)/18)^2 then return mx,my end
            n,nearest=n+1,min(nearest,h.d-p.r-h.r)
        end
    end
    if n<(pack and 1 or 3) or nearest>(pack and 88 or 120) then return mx,my end
    -- Ordinary slow groups still leave two escape directions along a
    -- single open wall. Fast packs can cut off both before we turn.
    local function closed(dx,dy)
        return not a:free(p.x+dx,p.y+dy,p.r) or not a:free(p.x+2*dx,p.y+2*dy,p.r)
    end
    if not pack and (not (closed(-40,0) or closed(40,0)) or not (closed(0,-40) or closed(0,40))) then return mx,my end
    local r=p.r
    local left,right=a.x0+20+r,a.x0+(a.width-1)*40-20-r
    local top,bottom=a.y0+20+r,a.y0+(a.size/a.width-1)*40-20-r
    local xs,ys={},{}
    local length=pack and 26 or 18
    local turn=pack and 0.5 or 0.3
    local speeds={}
    for i,h in ipairs(s.hazards) do
        local pace=max(3,sqrt(h.vx*h.vx+h.vy*h.vy))
        if pack then pace=max(pace,h.type==EntityType.ENTITY_GLOBIN and 4.4 or 3.8) end
        speeds[i]=turn*pace
    end
    local best
    local function grade(dx,dy,turnX,turnY)
        if abs(dx)<0.025 then dx=0 end
        if abs(dy)<0.025 then dy=0 end
        local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
        for t=1,length do
            if turnX and t==6 then dx,dy=turnX,turnY end
            local nx,ny=accelerate(vx,vy,dx,dy,speed)
            local u,v=x+0.728*vx+0.272*nx,y+0.728*vy+0.272*ny
            -- Reject a blocked step during the initial acceleration.
            -- Further out, allow the slide to reach the wall.
            if u<left or u>right then u,nx=pack and t<=3 and x or max(left,min(right,u)),0 end
            if v<top or v>bottom then v,ny=pack and t<=3 and y or max(top,min(bottom,v)),0 end
            if not a:free(u,v,r) then
                if not pack then return -math.huge end
                if a:free(u,y,r) then v,ny=y,0
                elseif a:free(x,v,r) then u,nx=x,0
                else return -math.huge end
            end
            x,y,vx,vy=u,v,nx,ny
            xs[t],ys[t]=x,y
        end
        -- Retain a short straight sweep while the pursuers start turning.
        local worst,final,first=30,130,length+1
        for i,h in ipairs(s.hazards) do
            local cx,cy,hx,hy=h.x,h.y,h.vx,h.vy
            local px,py=p.x,p.y
            for t=1,length do
                local ex,ey=px-cx,py-cy
                local k=speeds[i]/max(1,sqrt(ex*ex+ey*ey))
                hx,hy=(1-turn)*hx+ex*k,(1-turn)*hy+ey*k
                cx,cy=cx+hx,cy+hy
                px,py=xs[t],ys[t]
                local d2=(px-cx)^2+(py-cy)^2
                if t<=(pack and 3 or 6) then d2=min(d2,(px-h.x-t*h.vx)^2+(py-h.y-t*h.vy)^2) end
                local gap=sqrt(d2)-r-h.r
                if gap<1 then
                    if not pack or (best and best>=0) then return -math.huge end
                    first=min(first,t)
                end
                worst=min(worst,gap)
                if t==length then final=min(final,gap) end
            end
        end
        if pack then
            -- When every straight exit closes, preserve enough time to
            -- turn instead of treating every trapped route as identical.
            local risk=first<=length and 500+16*(length-first) or 0
            return 9*min(6,worst)+final+0.25*sqrt((x-p.x)^2+(y-p.y)^2)
                -0.5*retreatCost(a,x,y,r)-risk
        end
        return min(20,worst)*3+final+0.35*sqrt((x-p.x)^2+(y-p.y)^2)-0.45*retreatCost(a,x,y,r)
    end
    -- Retain the firing plan unless a different lane is clearly better.
    best=grade(mx,my)+15
    for i=2,#directions do
        local d=directions[i]
        local score=grade(d[1],d[2])
        if score>best then best,mx,my=score,d[1],d[2] end
    end
    -- If even a full-speed exit is cramped, test one 45 or 90 degree
    -- turn after five ticks. Only the first input is executed.
    if pack and best<158 then
        for i=2,#directions,2 do
            local d=directions[i]
            for offset=-4,4,2 do
                if offset~=0 then
                    local v=directions[(i-2+offset)%16+2]
                    local score=grade(d[1],d[2],v[1],v[2])-4
                    if score>best then best,mx,my=score,d[1],d[2] end
                end
            end
        end
    end
    return mx,my
end

local Twins=include("speedrun_ai.twins")
local evadePack=include("speedrun_ai.evasion")

local function combatInput(s,arena,mem,f,point,mx,my)
    local nx,ny=accelerate(2*s.p.vx,2*s.p.vy,mx,my,s.build.moveSpeed)
    s.launchX,s.launchY=s.p.vx*0.54+nx*0.33,s.p.vy*0.54+ny*0.33
    local aim=Aim.opportunity(s,f)
    local sx,sy = Aim.fire(s,arena,mem,aim)
    mem.lastShotX,mem.lastShotY = sx,sy
    local action = (s.withdraw or s.hunter) and "escape" or s.recovery and "heal" or (point and "flank" or (s.urgent and "dodge" or "fight"))
    return {mx=mx,my=my,sx=sx,sy=sy,action=action,target=f,aim=aim}
end

function Motion.combat(s,arena,mem,cost,cfg)
    Forecast.prepare(s,mem,arena)
    if s.kickedHunter then
        -- The old escape leg assumed normal pursuit, before the impulse.
        mem.turn,mem.splitEscape,mem.chestRun,mem.bend,mem.retreat=nil,nil,nil,nil,nil
    else
        local dash=wallTurn(s,arena,mem,cost) or splitEscape(s,arena,mem,cost)
            or Hunt.escape(s,arena,mem,cost,directions,accelerate) or runout(s,arena,mem,cost)
        if dash then return dash end
    end
    local mixed=Hunt.mixed(s,arena,mem,cost,accelerate)
    if mixed then return mixed end
    if (s.lobber and not (s.build.immune or s.build.melee or s.build.flying)
        and (s.strikes or (mem.dry or 0)<90)) or (s.needSpace and not s.build.melee) then
        s.turnSpace=arena:turnSpace()
    end
    if s.attackWindows and not s.build.melee then
        -- A Globin can follow down a one-cell lane even when its first
        -- approach was stopped by a tear. Keep the way out behind us.
        if not s.boss and not s.incoming and s.p.inv==0 then
            for _,e in ipairs(s.foes) do
                if e.type==EntityType.ENTITY_GLOBIN and e.variant==0 and e.collides and e.d<210 then
                    local lanes=arena:blindLanes()
                    if not lanes[arena:index(s.p.x,s.p.y)] then
                        if #s.hazards>=2 and e.hp>3*s.build.damage and next(lanes) then
                            s.crossSteps=arena:crossings()
                        end
                        if e.hp>s.build.damage then s.deadEnds=lanes end
                    elseif #s.hazards==1 and s.hazards[1].id==e.id and e.targetable and e.d<135 then
                        s.backX,s.backY=arena:laneRetreat(s.p,e)
                    end
                    -- A one-hit target must not hide a second pursuer.
                    if s.deadEnds or s.backX then break end
                end
            end
        end
        for _,e in ipairs(s.foes) do
            if e.chaser or e.erratic or e.crowds or e.boss or e.vx^2+e.vy^2>1.5 or s.lobber or s.preparing or s.pursuit then
                s.pockets=arena:pocketMap(s.avoid)
                break
            end
        end
    end
    if s.rolling then
        for _,e in ipairs(s.foes) do
            if e.roll then Patrol.roll(e,arena,mem.tracksAt==s.time-1 and mem.tracks[e.id]) end
        end
    end
    Danger.prepare(s,mem,cfg,arena)
    s.closingBurst=closingBurst(s,mem)
    -- Mixed groups cannot use the dedicated all-hunter escape search.
    -- Preserve the observed initial velocity for each proposed route.
    if s.attackWindows and s.hunter and not s.fight and #s.bombs>1 then
        local b=s.hunter
        for _,h in ipairs(s.bombs) do
            if h.variant==BombVariant.BOMB_TROLL then
                s.pursuit={x=b.x,y=b.y,vx=b.vx,vy=b.vy,r=b.r,drag=0.8,pace=5,blast=true}
                break
            end
        end
    end
    local twin,slideX,slideY=s.gemini
    if twin and twin.variant==2 then
        local coverTwin,sx,sy=Twins.prepare(s,arena,mem,cost,accelerate)
        if s.coverX or coverTwin then twin=coverTwin end
        slideX,slideY=sx,sy
    elseif not twin then
        twin,slideX,slideY=Twins.prepare(s,arena,mem,cost,accelerate)
    end
    if s.attackWindows and twin and twin.d<180 and not s.build.melee and s.p.inv<12 then
        local speed=sqrt(twin.vx^2+twin.vy^2)
        -- Brief knockback can slow the adult to walking speed while
        -- the tethered pair is still actively pursuing Isaac.
        local tethered=false
        if twin.variant==0 and speed>1.5 and speed<=3 then
            for _,body in ipairs(s.foes) do
                if body.type==twin.type and body.variant==10 then tethered=true break end
            end
        end
        if speed>3 or tethered then
            twin.pace=max(twin.variant>=1 and 6.6 or 6.2,speed)
            s.pursuit=twin
        end
    end
    if s.attackWindows and not s.pursuit then s.pursuit=columnLeader(s) end
    if s.orb and not s.pursuit and s.p.inv<12 then
        -- The dark ball turns gradually, unlike the chasing twin.
        -- Carry its existing momentum into the next steering update.
        s.orb.pace,s.orb.drag=9,0.95
        s.pursuit=s.orb
    end
    local lastShot=#s.foes==1 and s.foes[1].hp<=s.build.damage and not s.urgent
    if s.chased and not s.rush and not lastShot then
        local p=s.p
        local _,blocked=retreatCost(arena,p.x,p.y,p.r)
        s.rush=blocked>=2
        s.cornered=s.rush
    end
    local f = Aim.select(s,arena,mem)
    if slideX then
        mem.weave=nil
        return combatInput(s,arena,mem,f,nil,slideX,slideY)
    end
    local point = s.withdraw or escapeChaser(s,arena,mem,cost) or jumpExit(s,arena,cost)
        or s.recovery or evadeRush(s,arena,mem,cost)
    if not point and s.bloat then
        point=splashExit(s,arena,cost)
        s.bloat.exit=point
    end
    point=point or pickFiringPoint(s,arena,mem,f,cost)
    -- A trapped spider behind stone cannot rush the firing lane.
    -- Keep collision checks and real charge warnings active.
    if s.seekingLane and s.cornered and not s.urgent and s.nearest>65 then s.rush=false end
    local best,mx,my = math.huge,0,0
    local prefix={stop=2}
    for i,dir in ipairs(directions) do
        local x,y=dir[1],dir[2]
        prefix.loss=nil
        local loss = evaluate(s,arena,mem,f,point,x,y,best,prefix)
        if prefix.loss and prefix.loss<best and (#s.hazards>0 or point) and i>1 then
            loss=min(loss,evaluate(s,arena,mem,f,point,0,0,min(loss,best),nil,prefix))
            -- Reuse the first four ticks for braking and turning around a
            -- second wave. Prune once the shared prefix is already unsafe.
            if (s.surrounded or s.volley and s.urgent) and loss>prefix.loss+17 then
                local u,v=(x+y)*0.70710678,(y-x)*0.70710678
                loss=min(loss,3+evaluate(s,arena,mem,f,point,-x,-y,min(loss,best),nil,prefix))
                loss=min(loss,2+evaluate(s,arena,mem,f,point,u,v,min(loss,best),nil,prefix))
                loss=min(loss,2+evaluate(s,arena,mem,f,point,-v,u,min(loss,best),nil,prefix))
            end
            if (s.crossfire or s.rush) and loss>prefix.loss+18 then
                loss=min(loss,5+evaluate(s,arena,mem,f,point,y,-x,min(loss,best),nil,prefix))
                loss=min(loss,5+evaluate(s,arena,mem,f,point,-y,x,min(loss,best),nil,prefix))
            end
        end
        if loss < best then best,mx,my = loss,dir[1],dir[2] end
    end
    -- The ordinary four-tick lead-in can already put us on a collision
    -- course. A rushing Leech and its fly can also close opposite exits
    -- in that interval. Try a two-tick lead-in only under high pressure.
    if (s.surrounded or s.chargeThreat) and best>350 then
        prefix.stop=1
        for _,dir in ipairs(directions) do
            local x,y=dir[1],dir[2]
            prefix.loss=nil
            evaluate(s,arena,mem,f,point,x,y,best,prefix)
            if prefix.loss and prefix.loss<best then
                for j=2,#directions,2 do
                    local d=directions[j]
                    local loss=1+evaluate(s,arena,mem,f,point,d[1],d[2],best,nil,prefix)
                    if loss<best then best,mx,my=loss,x,y end
                end
            end
        end
    end
    -- Also test a small corrective input instead of constantly crossing
    -- a narrow line of fire at full speed.
    if point then
        -- A full input can overshoot a nearby waypoint so far that doing
        -- nothing wins forever. Also test a stick value that lands on it.
        local p=s.p
        local dx,dy=point.x-p.x-7.4*p.vx,point.y-p.y-7.4*p.vy
        local scale=max(s.build.moveSpeed*5.3,sqrt(dx*dx+dy*dy))
        local x,y=dx/scale,dy/scale
        local loss=evaluate(s,arena,mem,f,point,x,y,best)
        if loss<best then best,mx,my=loss,x,y end
    elseif f and not s.build.remote then
        local p = s.p
        local dx,dy = f.tx-p.x,f.ty-p.y
        if f.mid then dx,dy=f.mid.x-p.x,f.mid.y-p.y end
        local x,y = 0,0
        if abs(dx)>abs(dy) then y=dy else x=dx end
        local drift=f.mid and f.mid.drift or 0
        local scale=max(10,s.build.moveSpeed*(2.67+0.775*drift))
        x,y = (x-p.vx*(6.65+0.45*drift))/scale,(y-p.vy*(6.65+0.45*drift))/scale
        if x*x+y*y < 1 then
            local loss=evaluate(s,arena,mem,f,nil,x,y,best)
            if loss<best then best,mx,my=loss,x,y end
        end
    end
    -- In a tight ring even a single turn toward a temporary gap
    -- can throw away a viable crossing. Recheck the next two intervals
    -- against live positions before replacing that plan.
    local keep=mem.weave and (mem.weave.keep or 1)>1 and best>350
    if s.surrounded and s.crossfire and (best>1800 or keep) and s.p.inv<=4 then
        local dir=remainder(s,arena,mem.weave)
        if not dir then
            local plan=best>1800 and weave(s,arena) or nil
            if plan then plan.time,dir=s.time,plan[1] end
            mem.weave=plan
        end
        if dir then mx,my=dir[1],dir[2] end
    else mem.weave=nil end
    mx,my=escapeLane(s,arena,mx,my)
    mx,my=evadePack(s,arena,mem,mx,my,accelerate,directions)
    if s.backX then mx,my=s.backX,s.backY end
    if s.hopping and not s.incoming and not s.build.melee and s.p.inv==0 then
        mx,my=shove(s,arena,mx,my,accelerate,directions)
    end
    if s.burstTurn then mx,my=Hunt.burstTurn(s,arena,accelerate,directions,mx,my) end
    mx,my=correctContact(s,arena,mx,my)
    return combatInput(s,arena,mem,f,point,mx,my)
end

-- The arena ends at the inside tile of an open door. Its usual wall
-- penalty makes a neutral input win forever under a persistent curtain
-- of shots. Check the outward lane before committing the next input.
local function safeDoor(s,g,mx,my)
    local p=s.p
    local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
    for j=1,3 do
        local u,v=x,y
        for tick=1,2 do
            local ax,ay=accelerate(vx,vy,mx,my,s.build.moveSpeed)
            u,v=u+0.728*vx+0.272*ax,v+0.728*vy+0.272*ay
            vx,vy=ax,ay
        end
        if abs((u-g.x)*g.ny-(v-g.y)*g.nx)>=12 or Danger.loss(s.steps[j],x,y,u,v)>0 then
            return false
        end
        if (u-g.x)*g.nx+(v-g.y)*g.ny>=24 then return true end
        x,y=u,v
    end
    return true
end

local function steer(s,arena,mem,cfg,point,mx,my,door)
    Forecast.prepare(s,mem,arena)
    -- A lingering projectile can push a post-clear dodge off the planned
    -- route. Ground spikes do damage but cannot physically stop a slide.
    -- Keep route planning and the separate timed crossing controller intact.
    if not s.fight and not s.build.flying and arena.spikes then
        local reach=60+15*s.build.moveSpeed
        for _,tile in ipairs(arena.spikes) do
            if tile.kind==GridEntityType.GRID_SPIKES and not tile.blocked
                and (tile.x-s.p.x)^2+(tile.y-s.p.y)^2<reach^2 then
                s.fixedSpikes=true
                s.hazards[#s.hazards+1]={x=tile.x,y=tile.y,vx=0,vy=0,r=18,
                    weight=1.6,hazard="spike"}
            end
        end
    end
    Danger.prepare(s,mem,cfg)
    if door and not s.bombAlert and safeDoor(s,door,mx,my) then return mx,my end
    local best = evaluate(s,arena,mem,nil,point,mx,my,math.huge)
    local prefix={stop=2}
    for _,dir in ipairs(directions) do
        prefix.loss=nil
        local v = evaluate(s,arena,mem,nil,point,dir[1],dir[2],best,prefix)
        if prefix.loss and prefix.loss<best then
            v=min(v,evaluate(s,arena,mem,nil,point,0,0,min(best,v),nil,prefix))
        end
        if v < best then best,mx,my=v,dir[1],dir[2] end
    end
    return mx,my
end

-- Releasing the stick does not stop a slide. During the clear / reroll
-- delay no pedestal is authorized yet. Only brake if coasting would
-- cross one, then let normal planning select the actual pickup.
function Motion.hold(s,arena,mem,cfg,cost)
    local p=s.p
    if p.vx*p.vx+p.vy*p.vy<0.25 then return end
    local x,y=p.x+6.7*p.vx,p.y+6.7*p.vy
    local brake=false
    for _,h in ipairs(cost.guards) do
        if h.pedestal and Danger.separation(h,p.x,p.y,x,y,0,6)<(p.r+h.r+3)^2 then
            brake=true
            break
        end
    end
    if not brake then return end
    for _,h in ipairs(cost.guards) do
        if h.key then s.hazards[#s.hazards+1]=h end
    end
    return steer(s,arena,mem,cfg,{x=p.x,y=p.y},0,0)
end

-- A normal breakable may be red poop. Releasing the stick at the
-- firing square can coast into its edge. GLBR 7Z2Q also had a moving
-- spike block round the corner while the pilot was waiting for a shot.
local function holdClearance(s,a,m,g,cfg,cost)
    local p=s.p
    local block={x=g.rockX,y=g.rockY,vx=0,vy=0,r=22,weight=2,hazard="avoid"}
    local dx,dy=p.x-block.x,p.y-block.y
    local mx,my=0,0
    if dx*dx+dy*dy<(p.r+22)^2 then
        mx,my=unit(dx,dy)
    elseif dx*p.vx+dy*p.vy<0 and Danger.separation(block,p.x,p.y,
        p.x+6.7*p.vx,p.y+6.7*p.vy,0,6)<(p.r+24)^2 then
        mx,my=unit(-p.vx,-p.vy)
    end
    if (s.nearPatrol or s.urgent or s.incoming) and #s.hazards>0 then
        s.hazards[#s.hazards+1]=block
        return steer(s,a,m,cfg,g,mx,my)
    end
    return mx,my
end

function Motion.follow(s,arena,mem,goal,cfg,cost)
    local p = s.p
    Forecast.bombs(s)
    if goal.type=="breakGrid" and not goal.barrel and not goal.ranged and goal.rockX
        and (p.x-goal.x)^2+(p.y-goal.y)^2<13^2 then
        return holdClearance(s,arena,mem,goal,cfg,cost)
    end
    local dx,dy = goal.wx-p.x,goal.wy-p.y
    local distance = sqrt(dx*dx+dy*dy)
    local evade=s.bombAlert or goal.type=="escape" and s.incoming
    if not evade and (goal.type=="stageSpikes" or goal.type=="stepOff" or goal.barrel or goal.precise) and distance<68 then
        local x,y=dx-p.vx*6.8,dy-p.vy*6.8
        local scale=max(20,sqrt(x*x+y*y))
        return x/scale,y/scale
    end
    -- Brake on the approach to a pickup, a corner or a door centre.
    local brake = distance < 58 and 3.6 or 1.45
    local mx,my = unit(dx-p.vx*brake,dy-p.vy*brake)
    if goal.type=="cross" and mem.cross and mem.cross.power then
        mx,my=mx*mem.cross.power,my*mem.cross.power
    end
    if distance < 16 then
        mx,my = mx*max(0.32,distance/16),my*max(0.32,distance/16)
    end
    local door
    if goal.type == "door" or goal.type=="unlock" then
        local x,y = p.x-goal.x,p.y-goal.y
        local lateral = x*goal.ny-y*goal.nx
        local forward = x*goal.nx+y*goal.ny
        if forward > -17 and abs(lateral) < 12 then
            local correction = max(-0.75,min(0.75,lateral*0.07))
            mx,my=unit(goal.nx-correction*goal.ny,goal.ny+correction*goal.nx)
            if goal.type=="door" and s.clear and not goal.locked then door=goal end
        end
    end
    if goal.type == "escape" and not evade then return mx,my end
    if s.nearPatrol and goal.type~="cross" and not goal.barrel then
        local ax,ay=Patrol.steer(s,arena,mem,goal,cost,cfg)
        if ax then return ax,ay end
    end
    if mem.stuck>=6 and mem.stuck%21<14 and goal.type~="cross" then
        local side = mem.stuck%42<21 and 1 or -1
        local dx,dy=unit(mx-my*side*2,my+mx*side*2)
        if not arena:free(p.x+dx*18,p.y+dy*18,p.r) then
            dx,dy=unit(mx+my*side*2,my-mx*side*2)
        end
        if arena:free(p.x+dx*18,p.y+dy*18,p.r) then mx,my=dx,dy end
    end
    -- Braking distance matters when passing an unwanted choice. Check the
    -- actual footprint after inertia instead of only reserving grid centres.
    local guard=false
    if cost and cost.guards and #cost.guards>0 and goal.type~="cross" then
        local x,y=p.x+6.7*p.vx+2.7*s.build.moveSpeed*mx,p.y+6.7*p.vy+2.7*s.build.moveSpeed*my
        for _,h in ipairs(cost.guards) do
            if h.key~=goal.key and (h.x-goal.x)^2+(h.y-goal.y)^2>6^2 and
                Danger.separation(h,p.x,p.y,x,y,0,6)<(p.r+h.r+3)^2 then
                s.hazards[#s.hazards+1]=h
                guard=true
            end
        end
    end
    -- Give lingering shots and active explosions priority even after a clear.
    if (evade or guard or s.urgent) and #s.hazards > 0 then
        return steer(s,arena,mem,cfg,{x=goal.wx,y=goal.wy},mx,my,not guard and mem.stuck<6 and door)
    end
    return mx,my
end
return Motion
