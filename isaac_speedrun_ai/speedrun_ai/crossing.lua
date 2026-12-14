-- A straight stretch of timed spikes is one edge between two safe tiles.
-- Waiting is only legal at its entrance. The ordinary flood never sees it.
local Crossing={}
local Patrol=include("speedrun_ai.patrol")
local min,max,abs,ceil=math.min,math.max,math.abs,math.ceil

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
                        if #tiles>1 then
                            add(before,tiles,a.cells[at.i-side],true)
                            add(before,tiles,a.cells[at.i+side],true)
                        end
                        at=a.cells[at.i+step]
                    end
                    add(before,tiles,at)
                end
            end
        end
    end
    return edges
end
return Crossing
