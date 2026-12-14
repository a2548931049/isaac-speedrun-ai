-- CLJ8 KLJ2, room 1.240. A new falling projectile replaces the last
-- one every 29 ticks. The door is open even while shots continue.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local cells="################~~.~~~~~~~x~~##~~~~~~~~~~~~~##~x.........x~##.............##.............##.............##.x.........x.################"
return function(seed,trace)
    local n=seed-1
    local side=n%2==0 and 1 or -1
    local phase=n//2%29
    local speed=({1,0.8,1.35,2})[1+n//58%4]
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.room,world.level,world.p=r,l,p
    r.openSide,l.stage=side,3
    local dest=84+side
    l:add(dest,1,RoomType.ROOM_BOSS,false)
    r:door(side==1 and 2 or 0,dest,RoomType.ROOM_BOSS,false)
    for i=0,#cells-1 do
        local tile=cells:sub(i+1,i+1)
        local x,y=7+side*(i%15-7),i//15
        if tile=="x" then r:put(x,y,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
        elseif tile=="~" then r:put(x,y,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    end
    move.refresh(r)
    p.MoveSpeed,p.Position,p.Velocity=speed,Vector(320+side*96,281),Vector(side*4.3*speed,0)
    local damage,contact=0,nil
    local function result(t,why)
        return {seed=seed,speed=speed,room="1.240",loadout="standard",phase=phase,
            mutation=side==1 and "east" or "west",ticks=t,damage=damage,contact=contact,
            clear=not why,reason=why,timeout=why=="timeout",hits=0,shots=0}
    end
    for t=1,160 do
        local age=(phase+t-1)%29
        local shot=fakeEntity(EntityType.ENTITY_PROJECTILE,320+side*160,160+7.5*age)
        shot.InitSeed,shot.Size,shot.FrameCount,shot.Velocity=100+(phase+t-1)//29,5,age,Vector(0,7.5)
        world.time,r.frame,world.entities=t,160+t,{shot}
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        move.step(p,c,r)
        local dx,dy=p.Position.X-x,p.Position.Y-y-7.5
        local u,v=x-shot.Position.X,y-shot.Position.Y
        local f=math.max(0,math.min(1,-(u*dx+v*dy)/math.max(1e-8,dx*dx+dy*dy)))
        if (u+f*dx)^2+(v+f*dy)^2<(p.Size+shot.Size)^2 then damage,contact=1,contact or t end
        if trace then print(t,x,y,c.action,c.mx,c.my,shot.Position.Y) end
        if side*(p.Position.X-320)>=260 then return result(t) end
        if c.action=="replan" then return result(t,"replan") end
    end
    return result(160,"timeout")
end
