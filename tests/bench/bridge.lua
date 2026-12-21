-- EDGE XQ16, 1.471. The centre of the cross is itself a timed tile.
-- Vary the entrance, exit, initial phase and speed independently.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K,R=GridEntityType,GridCollisionClass,RoomType
local doors={-1,-13,1,13}
local entries={Vector(80,280),Vector(320,160),Vector(560,280),Vector(320,400)}
return function(seed,trace,blind)
    local n=seed-1
    local from=n%4
    local dest=(from+3-n//4%3)%4
    local speed=({1,0.8,1.2,1.6})[1+n//12%4]
    local phase=(32+n//48)%120
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,{}
    p.Position,p.MoveSpeed,l.stage=entries[from+1],speed,3
    local goal=entries[dest+1]
    local i,j=84+doors[from+1],84+doors[dest+1]
    l:add(i,2,R.ROOM_DEFAULT,true)
    l:add(j,1,R.ROOM_BOSS,false)
    r:door(from,i,R.ROOM_DEFAULT,false)
    r:door(dest,j,R.ROOM_BOSS,false)
    for y=1,7 do
        for x=1,13 do
            if x~=7 and y~=4 then r:put(x,y,G.GRID_PIT,K.COLLISION_PIT) end
        end
    end
    local spikes={}
    for _,x in ipairs({3,4,7,10,11}) do
        r:put(x,4,G.GRID_SPIKES_ONOFF,0)
        local tile=r.grids[60+x]
        tile.ToSpikes=function(self) return self end
        tile.x=40+x*40
        spikes[#spikes+1]=tile
    end
    move.refresh(r)
    local contact,wait=nil,0
    local function result(t,clear)
        return {seed=seed,room="1.471",ticks=t,speed=speed,phase=phase,variant=from*4+dest,
            clear=clear,timeout=not clear,damage=contact and 1 or 0,contact=contact,wait=wait,shots=0,hits=0}
    end
    for t=1,420 do
        world.time,r.frame=t,t
        local cycle=(t-1+phase)%120
        for _,tile in ipairs(spikes) do
            tile.State=cycle>=60 and 1 or 0
            tile.Timeout=blind and t<=blind and -1 or 60-cycle%60
        end
        local c=ai:tick(Game(),p)
        if c.action=="waitSpikes" then wait=wait+1 end
        move.step(p,c,r)
        local x,y=p.Position.X,p.Position.Y
        if trace then print(t,math.floor(x),math.floor(y),c.action,ai.mem.key,cycle) end
        if cycle<60 then
            for _,tile in ipairs(spikes) do
                if math.abs(tile.x-x)<28 and math.abs(y-280)<28 then contact=contact or t end
            end
        end
        if (x-goal.X)^2+(y-goal.Y)^2<10^2 then return result(t,true) end
    end
    return result(420,false)
end
