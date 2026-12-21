local Aim = {}
local leadModel = include("speedrun_ai.lead")
local abs, min, max, sqrt = math.abs, math.min, math.max, math.sqrt
local function sign(x) return x < 0 and -1 or 1 end

-- A perpendicular miss is more important than range along a valid firing line.
function Aim.miss(dx,dy,b)
    if b.remote or b.analog or b.melee then return 0 end
    if b.wiz then return abs(abs(dx)-abs(dy))*0.7071 end
    return min(abs(dx),abs(dy))
end

-- Only consecutive observations count. A teleport or a sharp turn must not
-- be extrapolated like an enemy that has been walking in a straight line.
local function track(f,old,arena)
    local vx,vy=f.vx,f.vy
    local stable=0
    if old and old.type==f.type then
        local dx,dy=f.x-old.x,f.y-old.y
        if (dx-vx)^2+(dy-vy)^2 < 4 and (old.vx-vx)^2+(old.vy-vy)^2 < 1.5 then
            stable=min(8,old.stable+1)
        end
    end
    f.stable=stable
    local trust=0.68+0.04*stable
    f.travelX,f.travelY=vx*trust,vy*trust
    f.left,f.top=arena.x0+20+f.r,arena.y0+20+f.r
    f.right=arena.x0+(arena.width-1)*40-20-f.r
    f.bottom=arena.y0+(arena.size/arena.width-1)*40-20-f.r
    return {x=f.x,y=f.y,vx=vx,vy=vy,type=f.type,variant=f.variant,stable=stable,hp=f.hp,fastRoll=f.fastRoll}
end

local function project(f,t)
    if f.rollPath then
        local i=min(#f.pathX,math.floor(t))
        local x,y=f.pathX[i] or f.x,f.pathY[i] or f.y
        if not f.pathX[i+1] then return x,y end
        return x+(t-i)*(f.pathX[i+1]-x),y+(t-i)*(f.pathY[i+1]-y)
    end
    local vx,vy=f.travelX,f.travelY
    local curve=f.leadCurve
    if curve then
        -- Only the aim forecast is learned. Dodge and contact predictions
        -- still use measured velocities, including during a jump.
        local u=min(3,max(0,t/6))
        local scale
        if u<1 then scale=1+(curve[1]-1)*u
        elseif u<2 then scale=curve[1]+(curve[2]-curve[1])*(u-1)
        else scale=curve[2]+(curve[3]-curve[2])*(u-2) end
        vx,vy=f.vx*scale,f.vy*scale
    end
    local x=f.x+max(-115,min(115,vx*t))
    local y=f.y+max(-115,min(115,vy*t))
    -- Do not aim beyond the room. Allow a partial reversal for a steady
    -- patroller, but leave stationary wall enemies in their actual position.
    local k=f.stable>=4 and 0.65 or 0
    if f.x>=f.left and f.x<=f.right then
        if x<f.left then x=f.left+(f.left-x)*k
        elseif x>f.right then x=f.right-(x-f.right)*k end
    end
    if f.y>=f.top and f.y<=f.bottom then
        if y<f.top then y=f.top+(f.top-y)*k
        elseif y>f.bottom then y=f.bottom-(y-f.bottom)*k end
    end
    return x,y
end

-- Find where a cardinal tear catches a rolling enemy, including corners
-- crossed during cooldown AND flight. Stop at the measured path horizon.
local function intercept(f,b,t,x,y,vx,vy)
    local left,right=0,min(24,#f.pathX-t)
    for i=1,6 do
        local mid=(left+right)*0.5
        local u,v=project(f,t+mid)
        local dx,dy=u-x,v-y
        local speed=b.shotSpeed+max(0,abs(dx)>abs(dy) and vx*sign(dx) or vy*sign(dy))
        if max(abs(dx),abs(dy))>speed*mid then left=mid else right=mid end
    end
    local u,v=project(f,t+right)
    return u,v,right
end

local function predict(f,p,b,isolated)
    -- Tractor Beam moves tears with the player, even after release.
    -- Match the target at each future movement sample. Adding a second
    -- flight-time lead makes the whole stream pass in front of a runner.
    -- Keep the normal intercept when another target can redirect the beam.
    if isolated and b.focus and b.kind=="tears" and b.charge==0 and not b.remote and not b.risky then
        local x,y=f.x-p.x,f.y-p.y
        -- Only the transverse component shifts the stream off the target.
        if abs(x*f.vy-y*f.vx)>abs(x*f.vx+y*f.vy) then return f.x,f.y,0 end
    end
    if f.rollPath then return intercept(f,b,0,p.x,p.y,p.vx,p.vy) end
    local dx, dy = f.x-p.x, f.y-p.y
    local speed = b.shotSpeed
    local d = sqrt(dx*dx+dy*dy)
    local lead = 1
    if not b.beam and not b.melee and not b.remote then
        if b.kind=="tears" and not b.focus then
            speed=speed+max(0,(dx*p.vx+dy*p.vy)/max(1,d))
        end
        -- When Famine charges faster than a tear, aiming at his position
        -- after a stationary target's flight time overshoots the crossing.
        if f.riderIn and b.kind=="tears" and not b.focus and not b.homing
            and not b.risky and abs(f.vx)>8 and dx*f.vx<0 then
            local t=abs(dx)/(speed+abs(f.vx))
            return f.x+f.vx*t,f.y+f.vy*t,t+0.6
        end
        -- Intercept |relative position + v*t| = speed*t. Limit the horizon
        -- for bouncing, accelerating and simply unpredictable enemies.
        local a = speed*speed - f.travelX^2 - f.travelY^2
        local v = dx*f.travelX+dy*f.travelY
        local t = a > 0.01 and (v + sqrt(v*v+a*d*d))/a or d/speed
        lead = 0.6 + min(20,t) * (b.homing and 0.44 or 1)
    end
    local x,y=project(f,lead)
    return x,y,lead
end

local function drift(f,b)
    if b.beam or b.melee or b.focus or b.homing or b.remote then return 0 end
    if b.kind=="tears" then return min(21,max(0,f.lead-0.6)) end
    return min(7,max(0,f.lead-0.6)*0.38)
end

-- Score where the *next* shot will actually cross the target. Planning
-- every future position against today's intercept causes constant lag.
local function forecast(f,b,t)
    local x,y=project(f,t+f.lead)
    local cx,cy=project(f,t)
    return {x=x,y=y,cx=cx,cy=cy,drift=drift(f,b)*0.48}
end

-- Parallel 20/20 tears still share one firing axis. Keep their release
-- timing, including landing prefire, distinct from a fan of angled tears.
local function straightTears(s)
    local b=s.build
    return b.kind=="tears" and b.charge==0 and b.delay>=7 and not s.origin
        and not b.steady and not b.homing and not b.revelation and not b.analog
        and not b.wiz and not b.spread and not b.risky and not b.focus and not b.shield
        and not b.accurate
end

-- Estimate flight time along the firing axis. A shot fired while stepping
-- toward the enemy spends less time drifting sideways than a stationary one.
local function tearMiss(x,y,vx,vy,f,b,t,sx,sy)
    if f.rollPath and t<#f.pathX then
        local u,v,flight=intercept(f,b,t,x,y,vx,vy)
        local horizontal=abs(u-x)>=abs(v-y)
        if sx then horizontal=sx~=0 end
        return abs(horizontal and v-y-vy*flight or u-x-vx*flight)
    end
    local cx,cy=project(f,t)
    local dx,dy=cx-x,cy-y
    local horizontal=abs(dx)>=abs(dy)
    if sx then horizontal=sx~=0 end
    local axis=horizontal and dx or dy
    local dir=(horizontal and sx or sy) or sign(axis)
    local drift=horizontal and vx or vy
    local along=horizontal and f.travelX or f.travelY
    if sx and f.leech and f.variant==1 and not f.boom and dir*along<0 and dir*axis>0 then
        -- Time to cross a closing dash, including the lateral drift of
        -- the shot. The normal constant-speed lead can wait out the opening.
        local advance=-dir*(horizontal and f.vx or f.vy)
        local side=horizontal and f.vy or f.vx
        if advance>=3 and abs(side)<0.35*advance then
            local left=abs(axis)
            local shot=b.shotSpeed+max(0,dir*drift)
            for frame=1,16 do
                local step=shot+advance
                if left<=step then
                    local flight=frame-1+left/step
                    local offset=(horizontal and dy or dx)+side*min(2,flight)
                    return abs(offset-(horizontal and vy or vx)*flight)
                end
                left=left-step
                advance=0.91*advance+1.44
            end
        end
    end
    local speed=b.shotSpeed+max(0,dir*drift)-dir*along
    local flight=min(24,abs(axis)/max(2,speed))
    local tx,ty=project(f,t+flight)
    return abs(horizontal and ty-y-vy*flight or tx-x-vx*flight)
end

local function through(s,f)
    local bonus = 0
    if not (s.build.pierce or s.build.blast or s.build.spread) then return 0 end
    for _,other in ipairs(s.foes) do
        if f ~= other and other.targetable then
            local x, y = f.x-other.x, f.y-other.y
            if s.build.blast and x*x+y*y < 85*85 then bonus = bonus+13
            elseif s.build.pierce then
                local origin=s.origin or s.p
                local dx,dy=f.x-origin.x,f.y-origin.y
                local ax,ay=other.x-origin.x,other.y-origin.y
                if dx*ax+dy*ay>0 and abs(dx*ay-dy*ax)<(other.r+6)*sqrt(dx*dx+dy*dy)
                    and other.d<=s.build.range+other.r then bonus=bonus+9 end
            elseif s.build.spread and x*x+y*y < 100*100 then bonus = bonus+6 end
            if bonus >= 27 then break end
        end
    end
    return bonus
end

-- A moving, harmless solid can absorb the next tear. Penalise a blocked
-- lane only until the expected time of flight. Do not chase a shadow
-- behind the enemy or interrupt a piercing shot.
local function guarded(blockers,x,y,tx,ty,speed)
    local dx,dy=tx-x,ty-y
    local flight=max(1,sqrt(dx*dx+dy*dy)/speed)
    for _,h in ipairs(blockers) do
        local rx,ry=h.x-x,h.y-y
        local vx,vy=dx-h.vx*min(flight,7),dy-h.vy*min(flight,7)
        local t=(rx*vx+ry*vy)/max(1,vx*vx+vy*vy)
        if t>0 and t<1 and (rx-vx*t)^2+(ry-vy*t)^2<(h.r+2)^2 then return true end
    end
    return false
end

function Aim.select(s, arena, mem)
    local b,p = s.build,s.origin or s.p
    local target, best, hidden = nil,-math.huge,nil
    local blockers
    if s.attackWindows and not s.boss and straightTears(s) and not b.pierce then
        for _,h in ipairs(s.hazards) do
            if h.type==EntityType.ENTITY_STONEY and h.hazard=="slot" then
                blockers=blockers or {}
                blockers[#blockers+1]=h
            end
        end
    end
    local history=mem.tracksAt==s.time-1 and mem.tracks or {}
    mem.tracks,mem.tracksAt={},s.time
    local progress=next(history)==nil
    for _,f in ipairs(s.foes) do
        if history[f.id] and f.hp<history[f.id].hp then progress=true end
        local old=history[f.id]
        local tracked=track(f,old,arena)
        mem.tracks[f.id]=tracked
        if s.attackWindows and not s.boss and old and old.type==f.type then
            f.relocated=(f.x-old.x-f.vx)^2+(f.y-old.y-f.vy)^2>80^2
        end
        -- Short hops expose the body again within about 16 ticks. The
        -- longer leaps can spawn adds just outside the landing footprint.
        if f.type==EntityType.ENTITY_MONSTRO2 and f.variant==0 and not f.targetable then
            tracked.air=(old and old.type==f.type and old.sub==f.sub and old.air or 0)+1
            tracked.sub=f.sub
            if tracked.air>=18 and tracked.air<=34 then
                local lead=min(10,max(0,32-tracked.air))
                f.touchdown={x=f.x+lead*f.vx,y=f.y+lead*f.vy,left=34-tracked.air}
                s.touchdown=f.touchdown
            end
            -- The fast JumpDown (43.0.1) regains collision at animation
            -- frame 34, often after just 22 updates. Check rate and landing
            -- point continuity. Do not speed up the contact model.
            if f.downFrame and f.downFrame<34 then
                tracked.down,tracked.lx,tracked.ly=f.downFrame,f.landX,f.landY
                if old and old.down and tracked.air>1 and old.lx==f.landX and old.ly==f.landY
                    and f.downFrame>old.down and f.downFrame-old.down<=2 then
                    tracked.startFrame=old.startFrame or old.down
                    tracked.elapsed=(old.elapsed or 0)+1
                    local rate=(f.downFrame-tracked.startFrame)/tracked.elapsed
                    if tracked.elapsed>=4 and rate>=1.3 and rate<=1.7 then
                        local left=math.ceil((34-f.downFrame)/rate)
                        local reach=left*max(6,sqrt(f.vx*f.vx+f.vy*f.vy))+f.r
                        if left<=10 and (f.x-f.landX)^2+(f.y-f.landY)^2<=reach*reach then
                            f.touchdown={x=f.landX,y=f.landY,left=left}
                        end
                    end
                end
            end
        end
        if f.targetable then
            f.rollPath=f.roll and f.pathX and b.kind=="tears" and b.charge==0
                and not (b.remote or b.risky or b.homing or b.wiz or b.analog or s.origin)
            local model=leadModel[f.type]
            if model and b.kind=="tears" and b.charge==0 and not b.risky and not b.remote
                and not b.homing and not s.origin then
                local speed2=f.vx*f.vx+f.vy*f.vy
                if speed2>=1 and speed2<=100 then f.leadCurve=model[f.variant] end
            end
            local tx,ty,lead = predict(f,p,b,#s.foes==1)
            local d, miss = f.d,Aim.miss(tx-p.x,ty-p.y,b)
            f.lineX,f.lineY=f.rollPath and tx or f.x,f.rollPath and ty or f.y
            local clear = arena:line(p.x,p.y,f.lineX,f.lineY,b.spectral)
            local score = -0.11*d + 13*f.priority + (f.boss and 9 or 0)
            if b.remote and s.cursor then
                local distance = sqrt((s.cursor.x-f.x)^2 + (s.cursor.y-f.y)^2)
                score=score-0.16*distance+(distance<28 and 40 or 0)
                if b.kind=="ludo" then
                    lead=min(10,0.8+distance/9)
                    tx,ty=f.x+f.vx*lead,f.y+f.vy*lead
                end
            end
            if f.prefire then score=score+17 end
            if f.sideBeam and clear and d<=b.range+f.r and not b.melee and not b.risky then
                -- Damage the summoner while exposed. Nearby threats still
                -- participate in avoidance and can take the immediate shot.
                score=score+48
            end
            if f.spawner and #s.foes>1 then
                score=score+(clear and 33 or 14)+min(18,#s.foes*3)
            end
            if f.chaser then score=score+max(0,99-0.5*d) end
            if f.type==EntityType.ENTITY_GLOBIN or f.type==EntityType.ENTITY_BLACK_GLOBIN then
                score=score+42
            end
            if clear then score = score + 35 end
            if d <= b.range + f.r then score = score + 22 end
            if f.hp <= b.damage * 1.02 then score = score+(clear and d<b.range and 34 or 14) end
            if d < b.near + f.r then score = score + (b.risky and -34 or 29) end
            if miss <= f.r + 6 and clear then score = score+29 end
            if f.id == mem.target and not f.relocated then score = score + (mem.stale > 105 and -45 or 19) end
            -- In 1.1076 the closest enemy is sealed in a side pocket.
            -- Aligning with the one behind the breakable barrier instead
            -- opens the whole group. Keep moving and exposed targets live.
            if s.attackWindows and not s.boss and #s.foes>1 and not clear
                and (mem.exposedDry or 0)>=max(35,3*b.delay) and f.stable>=5
                and f.vx^2+f.vy^2<0.25 and not (b.melee or b.spectral or b.remote or b.wiz or b.risky)
                and not arena:hasAxis(f,b) then score=score-160 end
            if blockers and not f.erratic and clear and guarded(blockers,p.x,p.y,tx,ty,b.shotSpeed) then
                f.guarded=true
                score=score-48
            end
            score = score - min(40,miss*0.31) + through(s,f)
            f.tx,f.ty,f.lead,f.clear = tx,ty,lead,clear
            if score > best then
                best,target = score,f
            end
        elseif not hidden or hidden.d > f.d then hidden = f end
    end
    -- A defeated target can disappear before we sample its final HP.
    -- Do not penalize the next firing lane for that target's history.
    if mem.target and history[mem.target] and not mem.tracks[mem.target] then progress=true end
    mem.dry=progress and 0 or (mem.dry or 0)+1
    -- Waiting through an invulnerable animation is not a failed lane.
    -- Keep the original elapsed counter for diagnostics and baiting.
    mem.exposedDry=target and not progress and (mem.exposedDry or 0)+1 or 0
    if not target and hidden then
        target = hidden
        target.tx,target.ty,target.lead = target.x,target.y,1
        target.lineX,target.lineY=target.x,target.y
        -- A Host waits for line of sight. A closed Cod Worm needs a
        -- direct stimulus first (MDCS 4Y7R, 1.187). Keep its observed
        -- vulnerability false until it really opens.
        target.wake=s.attackWindows and target.type==EntityType.ENTITY_COD_WORM
            and target.variant==0 and target.collides
        target.bait=target.wake or target.type==EntityType.ENTITY_HOST or (mem.dry>42 and not target.boss)
        target.clear=arena:line(p.x,p.y,target.x,target.y,false)
        if target.sees then target.clear=target.clear and target.sees(s.p.x,s.p.y) end
    end
    if target then
        target.blockers=not target.erratic and blockers
        if target.relocated then mem.badLane=nil end
        if target.id ~= mem.target or target.relocated or target.hp < (mem.hp or math.huge) then
            mem.stale,mem.firingPoint = 0,nil
        else mem.stale = mem.stale+1 end
        mem.target,mem.hp = target.id,target.hp
        target.near = max(b.near, s.p.r + target.r + (b.melee and 5 or 15))
        if target.boom and not b.immune then target.near = max(109,target.near) end
        target.ideal = max(target.near+10,b.ideal)
        target.straight=target.targetable and straightTears(s)
        target.single=target.straight and not b.multi
        -- A low-HP Lump can reappear several hundred units away. If a
        -- long clear shot has not worked for several cooldowns, close the
        -- gap instead of assuming the stat range is effective in practice.
        if s.attackWindows and not s.boss and not s.urgent and target.straight and target.clear and target.stable>=6
            and target.vx^2+target.vy^2<1 and target.d>220 and target.d<=b.range
            and min(mem.exposedDry,mem.stale)>=max(3*b.delay,target.d/b.shotSpeed) then
            target.engageRange=210
        end
        if target.straight and not b.fragile and not target.boss and (target.chaser or target.priority>0) then
            -- A slower player needs more time to get out of a shooter's line.
            local spacing=target.priority>0 and max(90,140-b.moveSpeed*4) or 100
            target.ideal=min(target.ideal,max(target.near+10,spacing))
            if target.chaser and not s.urgent and not s.boss and not s.rush then
                local close=true
                for _,e in ipairs(s.foes) do
                    if not e.chaser or e.boom or e.priority>0 then close=false break end
                end
                for _,h in ipairs(s.hazards) do
                    if h.hazard~="body" then close=false break end
                end
                if close then
                    target.near=s.p.r+target.r+25
                    target.ideal=min(target.ideal,target.near+10)
                end
            end
        end
        if target.sideBeam and target.straight and not b.fragile then
            target.ideal=max(target.near+15,min(118,target.ideal))
        end
        if target.bait and not b.risky then target.ideal=max(target.near+10,min(target.ideal,116)) end
        local approach=(s.p.x-target.x)*target.vx+(s.p.y-target.y)*target.vy
        if target.chaser and approach>target.d and not b.risky and not b.fragile then
            target.ideal=max(target.near+6,min(target.ideal,94))
        end
        if s.attackWindows and not b.melee and b.range>160
            and (target.type==EntityType.ENTITY_GURDY_JR or target.type==EntityType.ENTITY_GURGLING
                or target.type==EntityType.ENTITY_DINGLE or target.type==EntityType.ENTITY_MEGA_FATTY) then
            -- At low move speed even a perfect reaction to a charge
            -- beginning at 120 units can be too late. Space out before it.
            target.near=max(target.near,min(b.range-24,152-4*(b.moveSpeed-7)))
            target.ideal=max(target.ideal,target.near+14)
        end
        if target.thrower then
            target.near=max(target.near,min(145,b.range-18))
            target.ideal=max(target.ideal,target.near+12)
        end
        if target.erratic and not b.melee and b.range>140 then
            target.near=max(target.near,98)
            target.ideal=max(target.ideal,min(136,b.range-12))
        end
        if b.melee then target.ideal = min(target.ideal,b.range + target.r*0.6) end
        if target.targetable and not b.remote and not b.melee and not b.analog then
            target.mid=forecast(target,b,6)
            target.far=forecast(target,b,14)
            local ready=b.charge>0 and max(0,b.charge-mem.held) or s.p.fireDelay
            if ready and ready<=12 and not b.homing then
                target.fireAt=ready>=9.5 and 11 or min(8,max(2,math.floor((ready+1)/2)*2))
                if ready<1 and b.kind=="tears" and b.charge==0 then target.fireAt=0 end
                target.nextShot=forecast(target,b,target.fireAt)
            end
        end
    end
    return target
end

-- Movement can pursue a dangerous enemy while tears exploit a different
-- open line. A brief shot at an exposed eye need not reset the route.
function Aim.opportunity(s,focus)
    local b,p=s.build,s.origin or s.p
    if s.clearBlock then return focus end
    if not focus or b.remote or b.analog or b.melee or b.steady or b.risky then return focus end
    local best,target=-math.huge,focus
    for _,f in ipairs(s.foes) do
        if f.targetable and f.clear and f.d <= b.range+f.r+8 then
            local dx,dy=f.tx-p.x,f.ty-p.y
            local shift=drift(f,b)
            if abs(dx)>abs(dy) then dy=dy-(s.launchY or p.vy)*shift else dx=dx-(s.launchX or p.vx)*shift end
            local miss = Aim.miss(dx,dy,b)
            if miss < f.r+5+(b.homing and 28 or 0)+(b.kind=="ring" and 24 or 0) then
                local score = (f==focus and 25 or 0) + (f.boss and 32 or 0) - miss*0.32 - f.d*0.04
                if f.d<90 and f.chaser then score=score+52 end
                if f.hp<=b.damage then score=score+28 end
                if f.guarded then score=score-90 end
                if score>best then best,target=score,f end
            end
        end
    end
    return target
end

local function direction(x,y,b)
    local d = sqrt(x*x+y*y)
    if b.remote or b.analog then
        if d < (b.remote and 6 or 0.1) then return 0,0 end
        return x/d,y/d
    end
    if abs(x) >= abs(y) then return sign(x),0 end
    return 0,sign(y)
end

-- Reject a blast if the first rock or an intervening enemy is too close.
local function safe(s,arena,x,y)
    local b,p = s.build,s.p
    if not b.immune and not b.remote and s.tnt and s.p.inv<8 then
        for _,h in ipairs(s.tnt) do
            local dx,dy=h.x-p.x,h.y-p.y
            local along=dx*x+dy*y
            if dx*dx+dy*dy<105^2 and along>0 then
                local cross=dx*y-dy*x
                local width=h.r+(b.kind=="ring" and 40 or 7)
                if abs(cross)<width then return false end
                -- A straight tear inherits transverse motion. Check the
                -- swept line up to the barrel, not just the input axis.
                if s.attackWindows and b.kind=="tears" and not b.focus then
                    local vx,vy=s.launchX or p.vx,s.launchY or p.vy
                    local speed=max(1,b.shotSpeed+max(0,vx*x+vy*y))
                    local drift=(vx*y-vy*x)/speed
                    if abs(cross-along*drift)<width*sqrt(1+drift*drift) then return false end
                end
            end
        end
    end
    if not b.risky or b.remote or (b.fireMindOnly and p.inv>=16) then return true end
    local limit = b.blast and 103 or 73
    if not arena:line(p.x,p.y,p.x+x*limit,p.y+y*limit,b.spectral) then return false end
    for _,f in ipairs(s.foes) do
        local dx,dy = f.x-p.x,f.y-p.y
        local along = dx*x+dy*y
        if f.collides and along > -f.r and along < limit+f.r and abs(dx*y-dy*x) < f.r+12 then return false end
    end
    return true
end

function Aim.fire(s, arena, mem, f)
    local b = s.build
    if not f then return 0,0 end
    local from = (b.remote and s.cursor) or s.origin or s.p
    if s.clearBlock then
        local c=s.clearBlock
        local u,v=direction(c.x-from.x,c.y-from.y,b)
        if not safe(s,arena,u,v) then return 0,0 end
        if b.charge>0 then
            if mem.held>=b.charge then mem.held=0 return 0,0 end
            mem.held=mem.held+1
        end
        return u,v
    end
    if s.seekingLane and not f.clear and b.kind=="tears" and b.charge==0 then return 0,0 end
    local x,y = f.tx-from.x,f.ty-from.y
    local sx,sy=direction(x,y,b)
    if not (b.focus or b.homing or b.remote or b.beam or b.melee) then
        -- Aim uses velocity at release. The axis is chosen before applying
        -- drift, so a near miss cannot flip a horizontal shot to vertical.
        local shift=drift(f,b)
        if abs(x)>abs(y) then y = y - (s.launchY or s.p.vy)*shift else x = x - (s.launchX or s.p.vx)*shift end
    end
    if b.analog then sx,sy=direction(x,y,b) end
    local miss = Aim.miss(x,y,b)
    local straight=f.targetable and straightTears(s)
    if straight then
        miss=tearMiss(from.x,from.y,s.launchX or from.vx,s.launchY or from.vy,f,b,0,sx,sy)
    end
    local width = f.r + (b.beam and 10 or 6) + (b.homing and 44 or 0)
        + (b.kind == "ring" and 30 or 0) + (b.spread and not b.focus and 13 or 0)
    local inRange = f.d < b.range + f.r + 12
    local aligned = inRange and miss <= width and f.clear and (f.targetable or f.wake)
    local allowed = safe(s,arena,sx,sy)
    if not b.immune and not b.melee and not b.remote and f.boom and f.d<98 and b.range>=120
        and s.p.inv<6 and mem.dry<64 then
        allowed=false
    end
    if b.remote then
        if b.kind == "rocket" and not b.immune and not s.cursor and f.d < 110 then return 0,0 end
        return sx,sy
    end
    if b.tap then
        if f.d <= b.range + f.r + 14 and s.time % 3 ~= 0 then return sx,sy end
        return 0,0
    end
    if b.charge > 0 then
        -- Airborne time is not usable charge time for the next knife.
        if b.kind=="knife" and s.knifeFlying then
            mem.held=0
            return sx,sy
        end
        if mem.held >= b.charge and allowed and (aligned or (mem.held > b.charge+27 and f.targetable and inRange)) then
            mem.held = 0
            return 0,0
        end
        mem.held = mem.held+1
        return sx,sy
    end
    if not allowed or (b.risky and not aligned) or (b.accurate and not aligned and not b.shield) then return 0,0 end
    -- Fire into the end of a long leap only if the tear will arrive
    -- after touchdown and the same firing axis still has a clear line.
    if f.touchdown and straightTears(s) and f.touchdown.left<=10 and s.p.fireDelay<1 then
        local dx,dy=f.touchdown.x-from.x,f.touchdown.y-from.y
        local along=dx*sx+dy*sy
        local vx,vy=s.launchX or from.vx,s.launchY or from.vy
        local flight=along/(b.shotSpeed+max(0,vx*sx+vy*sy))
        local miss=abs((dx-vx*flight)*sy-(dy-vy*flight)*sx)
        if along>0 and dx*dx+dy*dy<=b.range^2 and flight>=f.touchdown.left and miss<=f.r
            and arena:line(from.x,from.y,f.touchdown.x,f.touchdown.y,b.spectral) then
            return sx,sy
        end
    end
    -- With slow single tears the cooldown for a certain miss can be much
    -- longer than the final adjustment. Limit the wait to a few ticks.
    local wait=0
    -- A briefly exposed, passive target may close again before we realign.
    local finish=not f.chaser and f.priority==0 and f.hp<=b.damage
    if straight and not finish and f.d>52 and (not f.clear or not inRange or miss>width-2) then
        wait=min(8,b.delay-1)
        -- Save the cooldown while rounding cover. Never apply this to
        -- short exposure windows, mobile targets or an active volley.
        if f.priority>0 and not f.boss and #s.foes==1 and not s.urgent and f.vx==0 and f.vy==0
            and (not f.clear or (s.launchX or 0)^2+(s.launchY or 0)^2>0.1)
            and (not f.clear or not inRange or miss>width) then
            wait=min(9,b.delay-1)
        end
    elseif not straight and b.kind=="tears" and b.delay>=7 and not b.steady and not b.homing
        and not b.revelation and not b.shield and not b.spread and not b.risky and f.targetable
        and (not f.chaser or (s.p.x-f.x)*f.vx+(s.p.y-f.y)*f.vy<f.d)
        and f.clear and inRange and not aligned and miss<width+33 and f.d>68 then
        wait=3
    end
    if wait>0 and s.p.fireDelay<1 then
        mem.waitAim=(mem.waitAim or 0)+1
        if mem.waitAim<=wait then return 0,0 end
    end
    mem.waitAim=0
    if b.revelation and mem.held >= 78 and aligned then
        mem.held = 0
        return 0,0
    end
    mem.held = mem.held+1
    if b.steady and not aligned and mem.lastShotX and (mem.lastShotX ~= 0 or mem.lastShotY ~= 0)
        and not b.risky then return mem.lastShotX, mem.lastShotY end
    if f.targetable or (f.wake and aligned) or b.shield or b.revelation or (s.mom and not b.risky) then
        return sx,sy
    end
    return 0,0
end

-- Cost of occupying a firing position, shared by the short horizon dodge
-- controller and the room-wide search for a line around obstacles.
function Aim.cost(x,y,f,b,mark,vx,vy)
    local dx,dy = x-f.tx,y-f.ty
    if mark then dx,dy=x-mark.cx,y-mark.cy end
    local d = sqrt(dx*dx+dy*dy)
    local miss
    if mark then
        miss=Aim.miss(x-mark.x+vx*mark.drift,y-mark.y+vy*mark.drift,b)
    else miss=Aim.miss(dx,dy,b) end
    local k = (b.homing and 0.52 or 1.18)
    local tolerance = min(26, f.r * 0.55)
    local value = (miss*0.22 + max(0,miss-tolerance)*0.78)*k + max(0,miss-f.r-5)*0.58
        + max(0,f.near-d)*2.8 + max(0,d-(f.engageRange or b.range))*1.55
        + abs(d-f.ideal)*(b.melee and 0.95 or 0.38)
    if f.blockers and guarded(f.blockers,x,y,f.tx,f.ty,b.shotSpeed) then value=value+140 end
    if f.sideBeam and not b.melee and not b.remote then
        -- Set up a vertical shot before the next sideways attack.
        value=value+min(180,abs(dx))*1.15
    end
    if f.knight then
        local speed = sqrt(f.vx*f.vx+f.vy*f.vy)
        if speed > 0.3 then value = value + 0.55*(d+(dx*f.vx+dy*f.vy)/speed) end
    end
    return value
end

function Aim.shotCost(x,y,vx,vy,f,b)
    local mark=f.nextShot
    local dx,dy=mark.x-x,mark.y-y
    if dx*dx+dy*dy>(b.range+f.r+18)^2 then return 45 end
    if f.straight then
        -- Movement prediction uses double velocity. At release the caller
        -- already blended velocities across the input change.
        local scale=f.fireAt==0 and 0.48 or 0.60
        local miss=tearMiss(x,y,vx*scale,vy*scale,f,b,f.fireAt)
        return min(100,0.25*miss+max(0,miss-f.r)*3+(miss>f.r+4 and 45 or 0))
    end
    local miss=Aim.miss(dx-vx*mark.drift,dy-vy*mark.drift,b)
    return min(74,0.38*miss+max(0,miss-f.r-1)*1.8)
end

-- At the end of a dodge, estimate the next two ordinary shots while
-- braking. Use the real cooldown and stop counting once the target dies.
function Aim.followUp(s,a,f,x,y,vx,vy)
    if not f or not f.straight or not f.fireAt then return 0 end
    local b=s.build
    local nextShot=max(0,s.p.fireDelay)
    nextShot=nextShot+max(0,math.ceil((21-nextShot)/b.delay))*b.delay
    local hits=0
    for k=0,1 do
        local at=nextShot+k*b.delay
        local drag=0.775^(at-21)
        local coast=(1-drag)*(0.728+0.272*0.775)/0.225
        local u,v=x+vx*coast,y+vy*coast
        local tx,ty=project(f,at)
        if (u-tx)^2+(v-ty)^2<=(b.range+f.r)^2 and a:free(u,v,s.p.r)
            and tearMiss(u,v,0.6*vx*drag,0.6*vy*drag,f,b,at)<=f.r+4
            and a:line(u,v,tx,ty,b.spectral) then
            hits=hits+1
            if hits*b.damage>=f.hp then break end
        end
    end
    return hits
end
return Aim
