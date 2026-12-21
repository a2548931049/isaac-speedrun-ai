-- Decisions get only the captured inputs. Expected commands and later
-- observations are deliberately outside the Motion function's arguments.
local Motion=include("speedrun_ai.motion")
local Arena=include("speedrun_ai.arena")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local Forecast=REPLAY_FORECAST and include("speedrun_ai.forecast")

-- Recreate newly consumed sensor fields using only actors visible at this
-- tick. Older archives have no forecast module and keep their exact inputs.
local function observe(row)
    local s=row.s
    local byId={}
    for _,a in ipairs(row.actors) do byId[a.id]=a end
    local function sample(f)
        local a=byId[f.id]
        if a and not a.dead and not a.mortal and a.type==f.type and a.variant==f.variant and Forecast.needs(a.type,a.variant) then
            -- Old IR2 only recorded IsDead. Preserve a missing centre on a
            -- non-targetable ring fly rather than inventing an orbital path.
            if a.mortal==nil and f.type==EntityType.ENTITY_RING_OF_FLIES
                and f.targetable==false and not f.ringX then return end
            Forecast.observe(f,a.anim,a.frame,a.tx,a.ty,a.parent~=nil,a.v1x,a.v1y)
        end
    end
    for _,f in ipairs(s.foes) do sample(f) end
    for _,h in ipairs(s.hazards) do
        if h.hazard=="body" then sample(h)
        elseif h.hazard=="landing" and h.pathX and Forecast.hop then
            local a=byId[h.sourceId]
            if a and a.type==EntityType.ENTITY_HOPPER and a.variant<=1 and a.anim=="Hop"
                and a.frame and a.tx and a.ty and a.tx>0 and a.ty>0 then
                Forecast.hop(h,a,a.tx,a.ty,a.frame)
            end
        elseif h.hazard=="shot" and Forecast.projectile then
            local a=byId[h.id]
            if a and a.type==h.type and a.variant==h.variant then
                Forecast.projectile(h,a.source,tonumber(a.flags),a.age)
            end
        end
    end
end

-- Navigation, resource choices, animation timing and enemy motion are
-- observations. Only the movement/aim controller owns this history.
local function resume(row,state)
    local a,m,p=row.arena,row.mem,row.s.p
    if state.p then
        p.x,p.y=state.p.Position.X,state.p.Position.Y
        p.vx,p.vy=state.p.Velocity.X,state.p.Velocity.Y
        row.s.nearest=math.huge
        for _,f in ipairs(row.s.foes) do
            f.d=math.sqrt((f.x-p.x)^2+(f.y-p.y)^2)
            row.s.nearest=math.min(row.s.nearest,f.d)
        end
        for _,h in ipairs(row.s.hazards) do
            if h.d then h.d=math.sqrt((h.x-p.x)^2+(h.y-p.y)^2) end
            if h.hunter then h.d2=(h.x-p.x)^2+(h.y-p.y)^2 end
        end
    end
    if state.mem then
        local old=state.mem
        if state.kind~=row.s.build.kind or state.fight and not row.s.fight then old.held=0 end
        for _,key in ipairs({"escape","cross","traps","flow"}) do old[key]=m[key] end
        if state.p then
            local stopped=math.abs(old.mx)+math.abs(old.my)>0.45 and (p.x-old.px)^2+(p.y-old.py)^2<0.42
            old.stuck=stopped and old.stuck+1 or math.max(0,old.stuck-2)
        else old.stuck=m.stuck end
        m=old
    end
    state.kind,state.fight,state.mem=row.s.build.kind,row.s.fight,m
    m.px,m.py=p.x,p.y
    return m
end

local function advance(row,state,c)
    local s,a=row.s,row.arena
    local p=s.p
    state.mem.mx,state.mem.my=c.mx,c.my
    if not state.simulate then return end
    local body={Position=Vector(p.x,p.y),Velocity=Vector(p.vx,p.vy),Size=p.r,MoveSpeed=s.build.moveSpeed/8.7}
    local r={w=a.width,h=a.size/a.width,blocks={},measured=state.measured}
    for i=0,a.size-1 do
        local tile=a.cells[i]
        if tile.blocked then r.blocks[#r.blocks+1]=Vector(tile.x,tile.y) end
    end
    move.step(body,c,r)
    state.p=body
    c.x,c.y,c.nextX,c.nextY=p.x,p.y,body.Position.X,body.Position.Y
end

return function(row,state)
    local s,a,m,cfg,cost=row.s,setmetatable(row.arena,Arena),row.mem,row.cfg,row.cost
    if Forecast and s.attackWindows then observe(row) end
    if state then m=resume(row,state) end
    for _,f in ipairs(s.foes) do
        local queries=f.sightQueries
        if queries then
            f.sightQueries=nil
            f.sees=function(x,y)
                for _,q in ipairs(queries) do
                    if math.abs(x-q.x)<1e-6 and math.abs(y-q.y)<1e-6 then return q.visible end
                end
                error("Unobserved line of sight at t"..s.time)
            end
        end
    end
    local result
    if row.mode=="combat" then
        local c=Motion.combat(s,a,m,cost,cfg)
        result={mx=c.mx or 0,my=c.my or 0,sx=c.sx or 0,sy=c.sy or 0,action=c.action,
            focus=c.target and c.target.id,aim=c.aim and c.aim.id}
    else
        local x,y
        if row.mode=="hold" then x,y=Motion.hold(s,a,m,cfg,cost)
        elseif row.mode=="follow" then x,y=Motion.follow(s,a,m,row.goal,cfg,cost)
        else error("Unknown decision mode") end
        result={mx=x or 0,my=y or 0}
    end
    if state then advance(row,state,result) end
    return result
end
