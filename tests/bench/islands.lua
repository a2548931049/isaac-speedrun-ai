-- 2BZB RRR9, 1.703. Both plates are on peninsulas. A 60-frame common
-- safe interval was measured in the game. Pits block the player.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K=GridEntityType,GridCollisionClass
local map="################~~~~~...~~~~~##~~tttt.tttt.~##~~ttttttttt~~##..tt.ttt.tt..##~~ttttttttt~~##~.tttt.tttt~~##~~~~~...~~~~~################"
return function(seed,trace)
    local n=seed-1
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,{}
    local speed=({1.2,1,0.8,1.6})[1+n//4%4]
    local offset=(32+10*(n//16%12))%120
    local entry=n%4+1
    p.Position=({Vector(80,280),Vector(560,280),Vector(320,160),Vector(320,400)})[entry]
    p.MoveSpeed,r.clear,l.stage=speed,false,4
    local spikes={}
    for i=0,#map-1 do
        local key=map:sub(i+1,i+1)
        if key=="~" then r:put(i%15,i//15,G.GRID_PIT,K.COLLISION_PIT)
        elseif key=="t" then
            r:put(i%15,i//15,G.GRID_SPIKES_ONOFF,0)
            local tile=r.grids[i]
            tile.ToSpikes=function(self) return self end
            tile.pos=r:GetGridPosition(i)
            spikes[#spikes+1]=tile
        end
    end
    r:put(12,2,G.GRID_PRESSURE_PLATE,0,0)
    r:put(2,6,G.GRID_PRESSURE_PLATE,0,0)
    move.refresh(r)
    local damage,contact,plates=0,nil,0
    local function result(t,clear)
        return {seed=seed,room="1.703",ticks=t,speed=speed,phase=offset,variant=entry,
            clear=clear,timeout=not clear,damage=damage,contact=contact,shots=0,hits=0,plates=plates}
    end
    for t=1,680 do
        world.time,r.frame=t,t
        local cycle=(t-1+offset)%120
        for _,tile in ipairs(spikes) do
            tile.State=cycle>=60 and 1 or 0
            tile.Timeout=60-cycle%60
        end
        local c=ai:tick(Game(),p)
        if trace and (t%6==1 or ai.mem.stuck>=4) then print(t,math.floor(p.Position.X),math.floor(p.Position.Y),c.action,ai.mem.key,ai.mem.goal and ai.mem.goal.wi,cycle,plates) end
        move.step(p,c,r)
        for _,i in ipairs({42,92}) do
            local pos=r:GetGridPosition(i)
            if r.grids[i].State==0 and (pos.X-p.Position.X)^2+(pos.Y-p.Position.Y)^2<16^2 then
                plates=plates+1
                r.grids[i].State=3
            end
        end
        if cycle<60 then
            for _,tile in ipairs(spikes) do
                if math.abs(tile.pos.X-p.Position.X)<28 and math.abs(tile.pos.Y-p.Position.Y)<28 then
                    damage,contact=1,contact or t
                end
            end
        end
        if plates==2 then return result(t,true) end
    end
    return result(680,false)
end