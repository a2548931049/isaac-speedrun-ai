-- Installed only in an isolated recording copy. Capture the inputs at the
-- Motion boundary, BEFORE Aim and Danger update the pilot's per-room memory.
-- A frame never retains an engine object. Each decision runs exactly once.
local Capture={}
local LIMIT,WIDTH=60,720
local function copy(v,seen)
    if type(v)~="table" then
        local kind=type(v)
        if kind~="string" and kind~="boolean" and kind~="number" and kind~="nil" then
            error("non-data input "..kind)
        end
        return v
    end
    if seen[v] then return seen[v] end
    local t={}
    seen[v]=t
    for k,x in pairs(v) do
        if not (k=="sees" and type(x)=="function") then
            t[k]=copy(x,seen)
        end
    end
    return t
end

-- JSON array of tables, each alternating key/value. [n] is a one-based
-- reference, preserving aliases (the same enemy in foes and hazards), holes,
-- zero-based grid keys, and large integer entity IDs. Logs are data, never Lua.
local function quote(s)
    return '"'..s:gsub('[%c\\"]',function(c)
        return ("\\u%04x"):format(string.byte(c))
    end)..'"'
end
local function encode(root)
    local list,ids,parts,keys={root},{[root]=1},{},{}
    local function atom(x)
        local k=type(x)
        if k=="table" then
            if not ids[x] then list[#list+1]=x ids[x]=#list end
            return "["..ids[x].."]"
        elseif k=="string" then
            if not keys[x] then keys[x]=quote(x) end
            return keys[x]
        elseif k=="number" then
            if x==math.huge then return '["+"]' end
            if x==-math.huge then return '["-"]' end
            assert(x==x,"NaN input")
            if math.type(x)=="integer" then return tostring(x) end
            return ("%.17g"):format(x)
        elseif k=="boolean" then return tostring(x) end
        error("unsupported atom "..k)
    end
    local i=1
    while i<=#list do
        local t={}
        for k,v in pairs(list[i]) do
            t[#t+1]=atom(k)
            t[#t+1]=atom(v)
        end
        parts[i]="["..table.concat(t,",").."]"
        i=i+1
    end
    return "["..table.concat(parts,",").."]"
end

-- Sprite phase, collision and parentage are diagnostic-only. In particular
-- these extra observations are not substituted into the controller's inputs.
local function actors()
    local out={}
    for _,e in ipairs(Isaac.GetRoomEntities()) do
        local t=e.Type
        if (t>=10 and t<1000) or t==4 or t==7 or t==9 or t==1000 then
            local p,v=e.Position,e.Velocity
            local a={id=e.InitSeed,type=t,variant=e.Variant,sub=e.SubType,age=e.FrameCount,
                x=p.X,y=p.Y,vx=v.X,vy=v.Y,r=e.Size,collision=e.EntityCollisionClass,
                damage=e.CollisionDamage,source=e.SpawnerType,sourceVariant=e.SpawnerVariant,
                parent=e.Parent and e.Parent.InitSeed,dead=e:IsDead()}
            if t>=10 and t<1000 then
                local npc=e:ToNPC()
                if npc then
                    local sp=e:GetSprite()
                    a.anim,a.frame,a.state,a.stateFrame=sp:GetAnimation(),sp:GetFrame(),npc.State,npc.StateFrame
                    -- An enemy can still exist for a tick after a lethal tear.
                    -- Sense already suppresses new attack forecasts on that tick.
                    a.mortal=e:HasMortalDamage()
                    a.v1x,a.v1y=npc.V1.X,npc.V1.Y
                    a.tx,a.ty,a.hp=npc.TargetPosition.X,npc.TargetPosition.Y,e.HitPoints
                end
            elseif t==9 then
                local q=e:ToProjectile()
                a.height,a.fall,a.accel,a.flags=q.Height,q.FallingSpeed,q.FallingAccel,tostring(q.ProjectileFlags)
            end
            out[#out+1]=a
        end
    end
    return out
end

local function output(mode,x,y)
    if mode=="combat" then
        return {mx=x.mx or 0,my=x.my or 0,sx=x.sx or 0,sy=x.sy or 0,action=x.action,
            focus=x.target and x.target.id,aim=x.aim and x.aim.id}
    end
    return {mx=x or 0,my=y or 0}
end

function Capture.attach(motion,policy)
    local ring,index,lastMem,lastTime,arena,terrain={},0
    local events,stalls,marked,failed=0,0,false,false
    local function note(err)
        if not failed then
            failed=true
            pcall(Isaac.DebugString,"[IR2] ERROR "..tostring(err))
        end
    end
    local function emit(tag,event,tick)
        local text=encode(event)
        local count=math.ceil(#text/WIDTH)
        Isaac.DebugString(("%s BEGIN %d %d %d %d %d"):format(tag,event.event,tick,#event.rows,#text,count))
        for i=1,count do
            Isaac.DebugString(("%s DATA %d %d "):format(tag,event.event,i)..text:sub((i-1)*WIDTH+1,i*WIDTH))
        end
        Isaac.DebugString(("%s END %d"):format(tag,event.event))
    end
    local function history()
        local rows={}
        for j=math.max(1,index-LIMIT+1),index do rows[#rows+1]=ring[1+(j-1)%LIMIT] end
        return rows
    end
    local function before(mode,s,a,m,cost,cfg,goal)
        -- No bridging a room boundary, an idle frame or a break in control.
        if m~=lastMem then marked=false end
        if m~=lastMem or lastTime~=s.time-1 then ring,index={},0 end
        lastMem,lastTime=m,s.time
        if a~=arena then
            terrain=copy(a,{})
            arena=a
        end
        local row=copy({mode=mode,s=s,mem=m,cost=cost,cfg=cfg,goal=goal},{})
        row.arena=terrain
        row.actors=actors()
        -- Record only real engine visibility queries. Never predict the
        -- result of a new CheckLine for a different candidate controller.
        for i,f in ipairs(s.foes) do
            if f.sees then
                local sees,queries=f.sees,{}
                row.s.foes[i].sightQueries=queries
                f.sees=function(x,y)
                    local visible=sees(x,y)
                    queries[#queries+1]={x=x,y=y,visible=visible and true or false}
                    return visible
                end
            end
        end
        return row
    end
    local function remember(row,x,y)
        row.expected=output(row.mode,x,y)
        index=index+1
        ring[1+(index-1)%LIMIT]=row
        -- A room can hang without ever invoking the damage callback.
        -- This is one diagnostic sample per visit, not a timeout verdict.
        local dry,stuck=row.mem.dry or 0,row.mem.stuck or 0
        if not marked and (stuck>=90 or (row.s.fight and dry>=450)) then
            marked=true
            stalls=stalls+1
            emit("[IR2S]",{version=2,policy=policy,event=stalls,rows=history(),
                stall={time=row.s.time,dry=dry,stuck=stuck}},row.s.time)
        end
    end
    local function wrap(mode,fn)
        return function(s,a,m,u,v,w)
            if failed then return fn(s,a,m,u,v,w) end
            local cost,cfg,goal=u,v
            if mode=="follow" then goal,cost=u,w
            elseif mode=="hold" then cfg,cost=u,v end
            local ok,row=pcall(before,mode,s,a,m,cost,cfg,goal)
            if not ok then note(row) end
            local x,y=fn(s,a,m,u,v,w)
            if ok then
                local saved,err=pcall(remember,row,x,y)
                if not saved then note(err) end
            end
            return x,y
        end
    end
    for _,mode in ipairs({"combat","follow","hold"}) do
        motion[mode]=wrap(mode,motion[mode])
    end
    local function flush(tick,player,source,flags,pilot)
        local rows={}
        if pilot and pilot.mem==lastMem and lastTime and tick-lastTime>=0 and tick-lastTime<=1 then
            rows=history()
        end
        local e=source and source.Entity
        local info={time=tick,x=player.Position.X,y=player.Position.Y,flags=tostring(flags),
            type=source and source.Type or 0,variant=source and source.Variant or 0}
        if e then
            info.id,info.ex,info.ey,info.r=e.InitSeed,e.Position.X,e.Position.Y,e.Size
            info.vx,info.vy=e.Velocity.X,e.Velocity.Y
        end
        events=events+1
        emit("[IR2]",{version=2,policy=policy,event=events,hit=info,rows=rows},tick)
    end
    return function(...)
        if failed then return end
        local ok,err=pcall(flush,...)
        if not ok then note(err) end
    end
end
return Capture
