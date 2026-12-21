-- A straight stretch of timed spikes is one edge between two safe tiles.
-- Waiting is only legal at its entrance. The ordinary flood never sees it.
local Crossing={}
local Patrol=include("speedrun_ai.patrol")
local min,max,abs,ceil=math.min,math.max,math.abs,math.ceil

-- In 1.950 the last plate locks every timed spike down. Some timeouts
-- freeze at a positive value, others at -1. Require the cleared room,
-- the plate and three consecutive identical observations of every
-- retracted tile. A countdown, a raised tile or a gap restores blocking.
function Crossing.observeClear(s,a,room,m)
    if not (a.hasTimed or a.retracted) then m.retraction=nil return end
    if #a.plates>0 then m.hadPlate=true end
    local previous=m.retraction
    m.retraction=nil
    local stable=false
    if s.clear and #a.plates==0 and (m.hadPlate or a.pressedPlate) then
        local same=previous and previous.last==s.time-1
        local current={last=s.time,age=1}
        for _,c in ipairs(a.spikes) do
            if c.timed then
                local e=room:GetGridEntity(c.i)
                local z=e and e:GetType()==GridEntityType.GRID_SPIKES_ONOFF and e:ToSpikes()
                if not z or e.State~=1 or not z.Timeout then current=nil break end
                current[c.i]=z.Timeout
                same=same and previous[c.i]==z.Timeout
            end
        end
        if current then
            if same then current.age=previous.age+1 end
            m.retraction=current
            stable=current.age>=3
        end
    end
    if stable~=(a.retracted==true) then
        a.hasTimed,a.retracted=not stable,stable
        for _,c in ipairs(a.spikes) do if c.timed then c.spikes=not stable end end
        m.waiting,m.planAt,m.cross=nil,0,nil
        if m.goal and m.goal.type=="timedBend" then m.goal=nil end
    end
end

-- Timeout points at the next transition. Two successive transitions give
-- the duration even if we observed them several ticks after the change.
local function clocks(s,a,room,m)
    local clock=m.spikeClock or {tiles={}}
    m.spikeClock=clock
    for _,c in ipairs(a.spikes) do
        if c.timed then
            local tile=room:GetGridEntity(c.i)
            local spikes=tile and tile:GetType()==GridEntityType.GRID_SPIKES_ONOFF and tile:ToSpikes()
            local left=spikes and spikes.Timeout
            local old=clock.tiles[c.i]
            if left and left>0 then
                local open=tile.State==1
                local stop=s.time+left
                if old and old.open~=open and s.time>=old.stop and s.time-old.stop<12 then
                    local duration=stop-old.stop
                    if open then clock.safe=duration else clock.raised=duration end
                end
                clock.tiles[c.i]={open=open,stop=stop}
            else clock.tiles[c.i]=nil end
        end
    end
    return clock
end

-- Integrate the same acceleration as walking, with overlapping footprint
-- intervals on adjacent tiles. Use live velocity for the final launch.
local function window(s,clock,before,tiles,ready,power,bend)
    local p=s.p
    local dx,dy=(tiles[1].x-before.x)/40,(tiles[1].y-before.y)/40
    local v=ready and p.vx*dx+p.vy*dy or 0
    local travel=ready and (p.x-before.x)*dx+(p.y-before.y)*dy or 0
    local progress=#s.patrols>0 and {[0]=travel}
    local horizon=0
    if progress then
        for _,h in ipairs(s.patrols) do horizon=max(horizon,h.pathX and #h.pathX or 0) end
    end
    local tick=0
    local function reach(distance)
        while travel<distance and tick<360 do
            local nextV=(0.62+0.155*power^2)*v+0.1125*s.build.moveSpeed*power
            travel=travel+1.456*v+0.544*nextV
            v,tick=nextV,tick+1
            if progress then progress[tick]=travel end
        end
        return tick
    end
    local radius=20+min(18,max(8,p.r))
    local enter,leave={},{}
    for k=1,#tiles do
        enter[k]=reach(k*40-radius)
        if k>=2 then leave[k-1]=reach((k-1)*40+radius) end
    end
    leave[#tiles]=reach(#tiles*40+radius)
    local duration=reach((#tiles+1)*40)
    if bend then duration=ceil(40*(#tiles+1)/s.build.moveSpeed)+10 end
    if duration>=360 then return end
    local safe,raised=clock.safe or 60,clock.raised or 60
    local periods={}
    for k,c in ipairs(tiles) do
        local state=clock.tiles[c.i]
        if not state then return end
        local left=state.stop-s.time
        local open=state.open and left-max(left,safe) or left
        local lo=open+3-enter[k]
        local hi=(state.open and left or open+safe)-4-leave[k]
        if bend then
            -- Braking through a corner is less predictable. Reserve the
            -- entire turn in a common window instead of timing the apex.
            lo=open+2
            hi=(state.open and left or open+safe)-duration
        end
        if lo>hi then return end
        periods[k]={lo=lo,hi=hi}
    end
    local period=safe+raised
    local function occupied(depart)
        if not progress then return false end
        for _,h in ipairs(s.patrols) do
            local radius2=(h.r+p.r+4)^2
            for j=1,min(duration,(h.pathX and #h.pathX or 0)-depart) do
                local t=depart+j
                if bend then
                    for k=1,#periods do
                        local tile=tiles[k]
                        if Patrol.gap2(h,t,tile.x,tile.y,tile.x,tile.y)<radius2 then return true end
                    end
                else
                    local a,b=progress[j-1],progress[j]
                    if Patrol.gap2(h,t,before.x+a*dx,before.y+a*dy,
                        before.x+b*dx,before.y+b*dy)<radius2 then return true end
                end
            end
        end
        return false
    end
    -- Jump to the start of the next admissible interval of any conflicting
    -- tile. Beyond the patrol forecast one full period covers all phases.
    local function earliest(at)
        local t=at
        while t<max(at,horizon)+period do
            local prev=t
            for _,w in ipairs(periods) do
                local shift=max(0,ceil((t-w.hi)/period))*period
                t=max(t,w.lo+shift)
            end
            if t==prev then
                if not occupied(t) then return t end
                t=t+1
            end
        end
    end
    if earliest(0) then return earliest,duration end
end

local function edge(s,clock,before,tiles,after,bend)
    local p=s.p
    local distance2=(p.x-before.x)^2+(p.y-before.y)^2
    local speed2=p.vx^2+p.vy^2
    local ready=distance2<=8^2 and speed2<=0.7
    local power=1
    local earliest,duration=window(s,clock,before,tiles,ready,power,bend)
    -- Fast builds can outrun the retracting wave. Try a slower constant
    -- input only when there is no full-speed window in the entire cycle.
    if not earliest and not bend and #tiles>1 and s.build.moveSpeed>8 then
        for _,u in ipairs({0.8,0.65}) do
            earliest,duration=window(s,clock,before,tiles,ready,u)
            if earliest then power=u break end
        end
    end
    if not earliest then return end
    local stride=40/s.build.moveSpeed
    local function arrival(d)
        local at=ready and 0 or ceil(d*stride+8)
        -- Already on the staging tile, only finishing the braking step.
        -- Charging the whole approach again can abandon an open gate.
        if not ready and d==0 then
            at=min(at,ceil(1+max(0,math.sqrt(distance2)-8)*0.4+math.sqrt(speed2)))
        end
        local departure=earliest(at)
        if departure then return (departure+duration)/stride end
    end
    return {kind="cross",after=after,ready=ready,wait=earliest(0),arrival=arrival,
        power=power,duration=duration}
end

function Crossing.edges(s,a,room,m,cost)
    local clock=clocks(s,a,room,m)
    local edges={}
    local function add(before,tiles,after,bend)
        if not after or after.spikes or after.blocked or #tiles==0 then return end
        local lane=edge(s,clock,before,tiles,after,bend)
        if lane then
            local list=edges[before.i] or {}
            list[#list+1]=lane
            edges[before.i]=list
        end
    end
    for _,c in ipairs(a.spikes) do
        if c.timed then
            for _,step in ipairs(a.dirs) do
                local before=a.cells[c.i-step]
                if before and not before.blocked and not before.trap and not before.spikes
                    and (cost[before.i] or 0)<1000 and abs(c.x-before.x)<=40 then
                    local tiles,at={},c
                    local side=abs(step)==1 and a.width or 1
                    while at and at.timed and not at.blocked and (cost[at.i] or 0)<1000 do
                        tiles[#tiles+1]=at
                        -- A single raised tile can be the junction between
                        -- two bridges (1.471). Include its turns in the
                        -- same timed graph as the straight approach.
                        add(before,tiles,a.cells[at.i-side],true)
                        add(before,tiles,a.cells[at.i+side],true)
                        at=a.cells[at.i+step]
                    end
                    add(before,tiles,at)
                end
            end
        end
    end
    return edges
end

-- A wave can be longer than its safe interval (YRTN SRSC, 1.950).
-- Reserve the two legs touching each spike, not all legs at once.
-- Use this only between dry cells, with no moving obstacles. Synchronous
-- tiles and straight stretches retain their existing planners.
function Crossing.bend(s,a,m,route,cost)
    local clock=m.spikeClock
    if not clock or #s.patrols>0 or s.incoming or s.urgent or #route<4 then return end
    local safe,raised=clock.safe or 60,clock.raised or 60
    local period=safe+raised
    local offsets,staggered={},false
    for i=2,#route do
        local prev,c=route[i-1],route[i]
        if not a:walkable(prev.x,prev.y,c.x,c.y,s.p.r+1,cost,nil,"timed") then return end
        if i<#route then
            local state=clock.tiles[c.i]
            if not state or state.stop<=s.time then return end
            local start=state.stop-(state.open and safe or 0)
            offsets[i-1]=(s.time-start)%period
            if offsets[i-1]~=offsets[1] then staggered=true end
        end
    end
    if not staggered then return end
    -- For each cruise pace, move the opening intervals into departure
    -- time. Centre a launch in their intersection to allow for drift.
    local stride,wait,best=nil,nil,-1
    for step=max(5,ceil(62/s.build.moveSpeed)),min(20,math.floor(safe/2)-4) do
        local lo,hi
        for k,offset in ipairs(offsets) do
            local open=-offset-k*step
            if lo then
                open=open+ceil((lo-open-safe+step)/period)*period
            end
            lo=max(lo or -math.huge,open+step)
            hi=min(hi or math.huge,open+safe-step)
            if hi-lo<8 then break end
        end
        if hi-lo>=8 and hi-lo>best then
            stride,best=step,hi-lo
            wait=math.floor((lo+hi)*0.5)%period
        end
    end
    if not stride then return end
    local key="stageSpikes:"..route[1].i
    if wait>0 then return {type="waitSpikes",key=key,action="waitSpikes"} end
    local last=route[#route]
    return {type="timedBend",key=key,action="cross",route=route,stride=stride,
        start=s.time,finish=(#route-1)*stride,x=last.x,y=last.y}
end

-- Interpolate along each straight leg. Use zero tangent at the ends
-- and at turns, continuous cruise velocity between collinear cells.
local function position(g,t)
    if t>=g.finish then return g.x,g.y end
    local n=1+t//g.stride
    local prev,u,v,nextCell=g.route[n-1],g.route[n],g.route[n+1],g.route[n+2]
    local dx,dy=v.x-u.x,v.y-u.y
    local w=(t%g.stride)/g.stride
    local f=w*w*(3-2*w)
    if prev and u.x-prev.x==dx and u.y-prev.y==dy then f=f+w*(1-w)^2 end
    if nextCell and nextCell.x-v.x==dx and nextCell.y-v.y==dy then f=f-w*w*(1-w) end
    return u.x+dx*f,u.y+dy*f
end

-- Invert the same acceleration model used by the dodge controller.
-- Correct position error every update, including during braking.
function Crossing.drive(s,g)
    local t=s.time-g.start
    if t<0 or t>=g.finish+4 or s.urgent or s.incoming or #s.patrols>0 then return end
    local p=s.p
    local x,y=position(g,t+1)
    local u,v=position(g,t+2)
    local vx,vy=2*p.vx,2*p.vy
    local dx=u-x+0.48*(x-p.x-vx)-0.62*vx
    local dy=v-y+0.48*(y-p.y-vy)-0.62*vy
    local norm=math.sqrt(dx*dx+dy*dy)
    if norm<0.01 then return {action="cross"} end
    dx,dy=dx/norm,dy/norm
    local base=0.225*s.build.moveSpeed
    local dot=0.155*(vx*dx+vy*dy)
    local power=min(1,2*norm/(base+math.sqrt(max(0,base*base+4*dot*norm))))
    return {action="cross",mx=dx*power,my=dy*power}
end
return Crossing
