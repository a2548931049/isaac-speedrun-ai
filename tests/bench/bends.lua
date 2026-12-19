-- YRTN SRSC, Necropolis 1.950. Each successive spike retracts
-- 12 ticks later. No common safe interval covers the bottom row.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K=GridEntityType,GridCollisionClass
local map="################~~~~~.tttt~~~##~~~~~~~~~.~~~##~~~ttttttt~~~##.~~.~~~~~~~~.##.....~~~~~~..##.......~~~...##.............################"
return function(seed,trace)
    local n=seed-1
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    local speed=({1.2,1,0.8,1.6})[1+n//4%4]
    local offset=(10*(n//16%12))%120
    local side=n%2==0 and 1 or -1
    local function col(i) return 7+side*(i%15-7) end
    p.Position=Vector(320+240*side*(n//2%2==0 and 1 or -1),280)
    p.MoveSpeed,r.clear,l.stage=speed,false,5
    local spikes={}
    for i=0,#map-1 do
        local key=map:sub(i+1,i+1)
        if key=="~" then r:put(col(i),i//15,G.GRID_PIT,K.COLLISION_PIT)
        elseif key=="t" then
            local idx=col(i)+i//15*15
            r:put(col(i),i//15,G.GRID_SPIKES_ONOFF,0)
            local tile=r.grids[idx]
            tile.ToSpikes=function(self) return self end
            tile.pos=r:GetGridPosition(idx)
            tile.phase=i>=49 and 50-12*(i-49) or 38+12*(i-22)
            spikes[#spikes+1]=tile
        end
    end
    r:put(col(21),1,G.GRID_PRESSURE_PLATE,0,0)
    local goal=r:GetGridPosition(15+col(21))
    move.refresh(r)
    local row={seed=seed,room="1.950",speed=speed,phase=offset,variant=n%4,
        clear=false,timeout=true,ticks=640,damage=0,contact=nil,shots=0,hits=0}
    local coin=fakeEntity(EntityType.ENTITY_PICKUP,320-120*side,320)
    coin.Variant,coin.SubType=PickupVariant.PICKUP_COIN,CoinSubType.COIN_PENNY
    for t=1,row.ticks do
        world.time,r.frame=t,t
        for _,tile in ipairs(spikes) do
            if not row.plate then
                local cycle=(t-1+offset+tile.phase)%120
                tile.State=cycle<60 and 1 or 0
                tile.Timeout=60-cycle%60
            elseif tile.State~=1 then tile.State,tile.Timeout=1,-1 end
        end
        if row.plate and t-row.plate>=8 then r.clear,world.entities=true,{coin} end
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        if trace and (t%3==1 or c.action=="cross") then
            print(t,p.Position.X,p.Position.Y,c.action,ai.mem.goal and ai.mem.goal.key)
        end
        for _,tile in ipairs(spikes) do
            if tile.State~=1 and math.abs(tile.pos.X-p.Position.X)<30 and math.abs(tile.pos.Y-p.Position.Y)<30 then
                row.damage,row.contact=1,row.contact or t
            end
        end
        if not row.plate and (goal.X-p.Position.X)^2+(goal.Y-p.Position.Y)^2<14^2 then
            row.plate=t
            r.grids[15+col(21)].State=3
        end
        if r.clear and (coin.Position.X-p.Position.X)^2+(coin.Position.Y-p.Position.Y)^2<14^2 then
            row.clear,row.timeout,row.ticks=true,false,t
            return row
        end
    end
    return row
end
