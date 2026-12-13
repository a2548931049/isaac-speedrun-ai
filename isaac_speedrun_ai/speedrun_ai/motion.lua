local Aim = include("speedrun_ai.aim")
local Patrol = include("speedrun_ai.patrol")
local Motion = {}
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

local function pickFiringPoint(s,arena,mem,f,cost)
    if not f then return nil end
    local p,b = s.p,s.build
    if mem.dry==0 then mem.badLane=nil end
    local stalled = mem.dry > max(58,b.charge+28,3*b.delay+16)
        and (not mem.badLane or mem.badLane.untilTime>s.time or s.time>mem.badLane.untilTime+25)
    if stalled and (not mem.badLane or s.time>mem.badLane.untilTime) then
        mem.badLane={x=p.x,y=p.y,untilTime=s.time+33}
    end
    local needPath = not f.clear or mem.stuck > 6 or stalled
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
    if fp and fp.time+7 > s.time and fp.id == f.id and mem.stuck<5
        and (p.x-fp.x)^2 + (p.y-fp.y)^2 > 12^2 then return fp end
    if mem.stuck>=4 then cost.tight=true end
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
                if not arena:line(c.x,c.y,f.x,f.y,b.spectral and not f.bait) then score=score+345 end
                if score < best then best,idx=score,i end
            end
        end
    end
    mem.firingPoint = nil
    if idx and idx ~= tree.start then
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

-- Under converging fire, keep room to turn at both the midpoint and
-- the end of the plan. Cap the pull toward the middle in larger rooms.
local function spaceCost(a,x,y,r,vx,vy)
    local dx=x-(a.x0+20*(a.width-1))
    local dy=y-(a.y0+20*(a.size/a.width-1))
    local d2=min(180^2,dx*dx+dy*dy)
    if not vx then return 0.018*d2+3*wallCost(a,x,y,r) end
    return 0.012*d2+2*wallCost(a,x,y,r)+0.02*max(0,dx*vx+dy*vy)
end

-- A command is evaluated for up to 14 ticks. Only its first tick is ever
-- executed. The next decision starts from the real position and velocity.
local stops = Danger.times
local function evaluate(s,arena,mem,f,point,ax,ay,best,save,resume)
    local p,b = s.p,s.build
    local surrounded=s.surrounded
    local aimWeight=surrounded and 0.06 or 1
    if surrounded then point=nil end
    -- Player.Velocity is sampled after friction. For a speed-1 player the
    -- observed cruise values were 4.36 velocity and 8.7 units per logic tick.
    -- Enemy and projectile velocities already use the full tick.
    local x,y,vx,vy,t0 = p.x,p.y,2*p.vx,2*p.vy,0
    if abs(ax)<0.025 then ax=0 end
    if abs(ay)<0.025 then ay=0 end
    local radius = min(15,max(8,p.r+0.6))
    local loss = ((ax-mem.mx)^2+(ay-mem.my)^2)*1.65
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
        local surface = s.fight and true or nil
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
        if loss > best + 20 then return loss end
        x,y,t0 = u,v,t
        if j == 3 then
            if surrounded then loss=loss+spaceCost(arena,x,y,p.r)
            elseif s.volley then loss=loss+wallCost(arena,x,y,p.r) end
            if point then scoreAtMid = sqrt((x-point.x)^2+(y-point.y)^2)
            elseif f then scoreAtMid = Aim.cost(x,y,f,b,f.mid,vx,vy) end
        end
        if f and not point and t==f.fireAt then
            loss=loss+aimWeight*Aim.shotCost(x,y,vx,vy,f,b)
        end
        if save and j==save.stop then
            save.x,save.y,save.vx,save.vy=x,y,vx,vy
            save.wall,save.loss=hitWall,loss
            if save.stop==1 then return loss end
        end
    end
    -- Prefer a sidestep over outrunning a bullet straight into a dead end.
    -- The endpoint should still be safe if we stop there to fire.
    if #s.steps[7]>0 then loss=loss+(surrounded and 0.01 or 0.09)*Danger.loss(s.steps[7],x,y,x,y) end
    if point then
        loss = loss + scoreAtMid*0.76 + sqrt((x-point.x)^2+(y-point.y)^2)*1.23
    elseif f then
        loss = loss + aimWeight*(scoreAtMid*0.74 + Aim.cost(x,y,f,b,f.far,vx,vy))
        if surrounded then
            loss=loss+spaceCost(arena,x,y,p.r,vx,vy)
        elseif f.clear and not arena:line(x,y,f.x,f.y,b.spectral) then loss=loss+70 end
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
                            turn={x=x,y=y,tx=tx,ty=ty,nx=nx,ny=ny,count=#s.bombs}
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

function Motion.combat(s,arena,mem,cost,cfg)
    local dash=wallTurn(s,arena,mem,cost)
    if dash then return dash end
    Danger.prepare(s,mem,cfg)
    local f = Aim.select(s,arena,mem)
    local point = s.withdraw or escapeChaser(s,arena,mem,cost) or s.recovery or pickFiringPoint(s,arena,mem,f,cost)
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
            if s.crossfire and loss>prefix.loss+18 then
                loss=min(loss,5+evaluate(s,arena,mem,f,point,y,-x,min(loss,best),nil,prefix))
                loss=min(loss,5+evaluate(s,arena,mem,f,point,-y,x,min(loss,best),nil,prefix))
            end
        end
        if loss < best then best,mx,my = loss,dir[1],dir[2] end
    end
    -- The ordinary four-tick lead-in can already put us on a collision
    -- course. Only expand earlier turns when all ordinary plans look bad.
    if s.surrounded and best>350 then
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
        if evaluate(s,arena,mem,f,point,x,y,best)<best then mx,my=x,y end
    elseif f and not s.build.remote then
        local p = s.p
        local dx,dy = f.tx-p.x,f.ty-p.y
        if f.mid then dx,dy=f.mid.x-p.x,f.mid.y-p.y end
        local x,y = 0,0
        if abs(dx)>abs(dy) then y=dy else x=dx end
        local drift=f.mid and f.mid.drift or 0
        local scale=max(10,s.build.moveSpeed*(2.67+0.775*drift))
        x,y = (x-p.vx*(6.65+0.45*drift))/scale,(y-p.vy*(6.65+0.45*drift))/scale
        if x*x+y*y < 1 and evaluate(s,arena,mem,f,nil,x,y,best) < best then mx,my=x,y end
    end
    local nx,ny=accelerate(2*s.p.vx,2*s.p.vy,mx,my,s.build.moveSpeed)
    s.launchX,s.launchY=s.p.vx*0.54+nx*0.33,s.p.vy*0.54+ny*0.33
    local sx,sy = Aim.fire(s,arena,mem,Aim.opportunity(s,f))
    mem.lastShotX,mem.lastShotY = sx,sy
    local action = (s.withdraw or s.hunter) and "escape" or s.recovery and "heal" or (point and "flank" or (s.urgent and "dodge" or "fight"))
    return {mx=mx,my=my,sx=sx,sy=sy,action=action,target=f}
end

function Motion.follow(s,arena,mem,goal,cfg,cost)
    local p = s.p
    local dx,dy = goal.wx-p.x,goal.wy-p.y
    local distance = sqrt(dx*dx+dy*dy)
    if (goal.type=="stageSpikes" or goal.type=="stepOff" or goal.barrel or goal.precise) and distance<68 then
        local x,y=dx-p.vx*6.8,dy-p.vy*6.8
        local scale=max(20,sqrt(x*x+y*y))
        return x/scale,y/scale
    end
    -- Brake on the approach to a pickup, a corner or a door centre.
    local brake = distance < 58 and 3.6 or 1.45
    local mx,my = unit(dx-p.vx*brake,dy-p.vy*brake)
    if distance < 16 then
        mx,my = mx*max(0.32,distance/16),my*max(0.32,distance/16)
    end
    if goal.type == "door" or goal.type=="unlock" then
        local x,y = p.x-goal.x,p.y-goal.y
        local lateral = x*goal.ny-y*goal.nx
        local forward = x*goal.nx+y*goal.ny
        if forward > -17 and abs(lateral) < 12 then
            local steer = max(-0.75,min(0.75,lateral*0.07))
            mx,my=unit(goal.nx-steer*goal.ny,goal.ny+steer*goal.nx)
        end
    end
    if goal.type == "escape" then return mx,my end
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
    if (guard or s.urgent) and #s.hazards > 0 then
        Danger.prepare(s,mem,cfg)
        local point = {x=goal.wx,y=goal.wy}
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
    end
    return mx,my
end
return Motion
