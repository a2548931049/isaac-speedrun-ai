-- Case numbers fully determine the transformation, even on a one-case rerun.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K,R=GridEntityType,GridCollisionClass,RoomType
local speeds={0.65,1,1.3,2}

local function wave(seed,trace,spikes)
    local n=(seed-1)%296
    local speed,back,phase,mutation=1,false,0,"speed"
    local opts={}
    if n<136 then
        speed=(65+n)/100
    else
        n=n-136
        speed,back=speeds[1+n%4],n//4%2==1
        if n<32 then
            opts.flipX,opts.flipY=n//8%2==1,n//16==1
            mutation=({"base","flip-x","flip-y","flip-xy"})[1+n//8]
        elseif n<96 then
            -- Seed the draw by map, independently of approach direction.
            local state=((seed-1)//8*48271+137)%2147483647
            if n//8%2==0 then
                local add={17,18,26,27,107,108,116,117,33,101}
                opts.add=add[1+state%#add]
                mutation="add-"..opts.add
            else
                local remove={37,38,39,40,41,63,65,67,69,71,93,94,95,96,97}
                opts.remove=remove[1+state%#remove]
                mutation="remove-"..opts.remove
            end
        else
            local i=(n-96)//8
            opts.safe=({48,54,66,72,60,60,60,60})[i+1]
            opts.period=opts.safe+({48,66,54,72,60,60,60,60})[i+1]
            opts.radius=({10,10,10,10,8,10,12,14})[i+1]
            phase=(17+37*i)%opts.period
            mutation=("safe%d/%d phase%d r%d"):format(opts.safe,opts.period,phase,opts.radius)
        end
    end
    local ticks,hit,turns,first,wait=spikes(speed,phase,trace,back,opts)
    return {seed=seed,speed=speed,room=back and "staggered-back" or "staggered",loadout="standard",
        mutation=mutation,phase=phase,period=opts.period or SAMPLES.clock.period,
        safe=opts.safe or SAMPLES.clock.safe,radius=opts.radius or 10,ticks=ticks>0 and ticks or 600,
        clear=ticks>0 and turns==0,timeout=ticks==0,returns=turns,damage=hit and 1 or 0,
        contact=first,wait=wait,shots=0,hits=0}
end

local function keys(seed,trace,budget)
    local n=seed-1
    local speed=(65+5*(n//2%28))/100
    local base=1+n%2+12*(n//2%2)
    -- Keep the trace on the +1 run. The control is rerun even for a single ID.
    local saved=TRACE
    if trace then TRACE={} end
    local reference=budget(base,false,speed)
    if trace then TRACE=saved end
    local row=budget(base+1,trace,speed)
    row.seed,row.room=seed,row.phase==2 and "upper-rock" or "lower-rock"
    row.loadout,row.mutation="keys-"..row.variant.."+bomb-1","keys "..(row.variant-1).." -> "..row.variant
    row.referenceClear,row.keyViolation=reference.clear,reference.clear and not row.clear
    if trace then print(row.mutation,"control",reference.clear,"extra",row.clear) end
    return row
end

-- Three gates lead to the same door. The nearest opening can be the last
-- one to retract. Score collisions against the fixture's clock, not the AI.
local function lanes(seed,trace)
    local n=seed-1
    local speed,offset=speeds[1+n//12%4],n%12*10
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.Position,p.MoveSpeed,p.bombs=Vector(120,280),speed,0
    l:add(85,1,R.ROOM_BOSS,false)
    r:door(2,85,R.ROOM_BOSS,false)
    local gates={}
    for y=1,7 do
        if y%2==1 then r:put(7,y,G.GRID_PIT,K.COLLISION_PIT)
        else
            r:put(7,y,G.GRID_SPIKES_ONOFF,0)
            local gate=r.grids[7+r.w*y]
            gate.ToSpikes=function(self) return self end
            gate.y,gate.shift=120+40*y,(y-2)*20
            gates[#gates+1]=gate
        end
    end
    move.refresh(r)
    local ai,wait,contact,lane=Pilot.new(cfg),0
    local function result(t)
        return {seed=seed,speed=speed,room="three-gates",loadout="standard",phase=offset,wait=wait,
            lane=lane,contact=contact,shots=0,hits=0,damage=contact and 1 or 0,
            ticks=t or 360,clear=t~=nil,timeout=not t}
    end
    for t=1,360 do
        world.time,r.frame=t,t
        for _,g in ipairs(gates) do
            local phase=(t+offset+g.shift)%120
            g.State,g.Timeout=phase<60 and 1 or 0,60-phase%60
        end
        local c=ai:tick(Game(),p)
        if c.action=="waitSpikes" then wait=wait+1 end
        move.step(p,c,r)
        local x,y=p.Position.X,p.Position.Y
        for _,g in ipairs(gates) do
            if math.abs(x-320)<18+p.Size and math.abs(y-g.y)<18+p.Size then
                lane=g.y
                if g.State==0 then contact=contact or t end
            end
        end
        if trace and t%5==0 then print(t,x,y,c.action,contact) end
        if x>550 and math.abs(y-280)<18 and (c.mx or 0)>0 then return result(t) end
    end
    return result()
end

return function(scene,seed,trace,spikes,budget)
    if scene=="spike-lab" then return wave(seed,trace,spikes) end
    if scene=="key-lab" then return keys(seed,trace,budget) end
    return lanes(seed,trace)
end
