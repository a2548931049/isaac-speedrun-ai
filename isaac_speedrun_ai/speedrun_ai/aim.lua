local Aim = {}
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
    return {x=f.x,y=f.y,vx=vx,vy=vy,type=f.type,stable=stable,hp=f.hp}
end

local function project(f,t)
    local x=f.x+max(-115,min(115,f.travelX*t))
    local y=f.y+max(-115,min(115,f.travelY*t))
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

local function predict(f,p,b)
    local dx, dy = f.x-p.x, f.y-p.y
    local speed = b.shotSpeed
    local d = sqrt(dx*dx+dy*dy)
    local lead = 1
    if not b.beam and not b.melee and not b.remote then
        if b.kind=="tears" and not b.focus then
            speed=speed+max(0,(dx*p.vx+dy*p.vy)/max(1,d))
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

-- Only ordinary, uncharged cardinal tears use this model. In particular
-- do not make an aim correction delay a charge, a shield or a familiar.
local function singleTear(s)
    local b=s.build
    return b.kind=="tears" and b.charge==0 and b.delay>=7 and not s.origin
        and not b.steady and not b.homing and not b.revelation and not b.analog
        and not b.wiz and not b.spread and not b.risky and not b.focus and not b.shield
        and not b.accurate
end

-- Estimate flight time along the firing axis. A shot fired while stepping
-- toward the enemy spends less time drifting sideways than a stationary one.
local function tearMiss(x,y,vx,vy,f,b,t,sx,sy)
    local cx,cy=project(f,t)
    local dx,dy=cx-x,cy-y
    local horizontal=abs(dx)>=abs(dy)
    if sx then horizontal=sx~=0 end
    local axis=horizontal and dx or dy
    local dir=(horizontal and sx or sy) or sign(axis)
    local drift=horizontal and vx or vy
    local along=horizontal and f.travelX or f.travelY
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

function Aim.select(s, arena, mem)
    local b,p = s.build,s.origin or s.p
    local target, best, hidden = nil,-math.huge,nil
    local history=mem.tracksAt==s.time-1 and mem.tracks or {}
    mem.tracks,mem.tracksAt={},s.time
    local progress=next(history)==nil
    for _,f in ipairs(s.foes) do
        if history[f.id] and f.hp<history[f.id].hp then progress=true end
        mem.tracks[f.id]=track(f,history[f.id],arena)
        if f.targetable then
            local tx,ty,lead = predict(f,p,b)
            local d, miss = f.d,Aim.miss(tx-p.x,ty-p.y,b)
            local clear = arena:line(p.x,p.y,f.x,f.y,b.spectral)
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
            if f.id == mem.target then score = score + (mem.stale > 105 and -45 or 19) end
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
    if not target and hidden then
        target = hidden
        target.tx,target.ty,target.lead = target.x,target.y,1
        -- A covered Host waits behind rocks until we offer it a line.
        -- Treat sight and vulnerability independently. Do not shoot a shell.
        target.bait=target.type==EntityType.ENTITY_HOST or (mem.dry>42 and not target.boss)
        target.clear=arena:line(p.x,p.y,target.x,target.y,false)
    end
    if target then
        if target.id ~= mem.target or target.hp < (mem.hp or math.huge) then
            mem.stale,mem.firingPoint = 0,nil
        else mem.stale = mem.stale+1 end
        mem.target,mem.hp = target.id,target.hp
        target.near = max(b.near, s.p.r + target.r + (b.melee and 5 or 15))
        if target.boom and not b.immune then target.near = max(109,target.near) end
        target.ideal = max(target.near+10,b.ideal)
        target.single=target.targetable and singleTear(s)
        if target.single and not b.fragile and not target.boss and (target.chaser or target.priority>0) then
            -- A slower player needs more time to get out of a shooter's line.
            local spacing=target.priority>0 and max(90,140-b.moveSpeed*4) or 100
            target.ideal=min(target.ideal,max(target.near+10,spacing))
        end
        if target.bait and not b.risky then target.ideal=max(target.near+10,min(target.ideal,116)) end
        local approach=(s.p.x-target.x)*target.vx+(s.p.y-target.y)*target.vy
        if target.chaser and approach>target.d and not b.risky and not b.fragile then
            target.ideal=max(target.near+6,min(target.ideal,94))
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
            if dx*dx+dy*dy<105^2 and dx*x+dy*y>0 and abs(dx*y-dy*x)<h.r+(b.kind=="ring" and 40 or 7) then return false end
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
    local single=f.targetable and singleTear(s)
    if single then
        miss=tearMiss(from.x,from.y,s.launchX or from.vx,s.launchY or from.vy,f,b,0,sx,sy)
    end
    local width = f.r + (b.beam and 10 or 6) + (b.homing and 44 or 0)
        + (b.kind == "ring" and 30 or 0) + (b.spread and not b.focus and 13 or 0)
    local inRange = f.d < b.range + f.r + 12
    local aligned = inRange and miss <= width and f.clear and f.targetable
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
    -- With slow single tears the cooldown for a certain miss can be much
    -- longer than the final adjustment. Limit the wait to a few ticks.
    local wait=0
    -- A briefly exposed, passive target may close again before we realign.
    local finish=not f.chaser and f.priority==0 and f.hp<=b.damage
    if single and not finish and f.d>52 and (not f.clear or not inRange or miss>width-2) then
        wait=min(8,b.delay-1)
    elseif not single and b.kind=="tears" and b.delay>=7 and not b.steady and not b.homing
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
    if f.targetable or b.shield or b.revelation or (s.mom and not b.risky) then return sx,sy end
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
        + max(0,f.near-d)*2.8 + max(0,d-b.range)*1.55
        + abs(d-f.ideal)*(b.melee and 0.95 or 0.38)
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
    if f.single then
        -- Movement prediction uses double velocity. At release the caller
        -- already blended velocities across the input change.
        local scale=f.fireAt==0 and 0.48 or 0.60
        local miss=tearMiss(x,y,vx*scale,vy*scale,f,b,f.fireAt)
        return min(100,0.25*miss+max(0,miss-f.r)*3+(miss>f.r+4 and 45 or 0))
    end
    local miss=Aim.miss(dx-vx*mark.drift,dy-vy*mark.drift,b)
    return min(74,0.38*miss+max(0,miss-f.r-1)*1.8)
end
return Aim
