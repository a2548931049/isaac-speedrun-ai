-- A rock can be beside an otherwise clear lane. Reproduce both an
-- ordinary placement and one in which the blast centre drifts after use.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local E,G=EntityType,GridEntityType
return function(speed,shift,trace)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.time=p,r,l,{},0
    p.Position,p.MoveSpeed=Vector(320,240),speed
    r:put(7,2,G.GRID_ROCKT,GridCollisionClass.COLLISION_SOLID)
    local ai=Pilot.new(cfg)
    local bomb,placed,dx,dy
    for t=1,55 do
        if bomb then
            bomb.FrameCount=t-placed
            local f=math.min(1,bomb.FrameCount/13)
            bomb.Position=Vector(320+shift*dx*f,240+shift*dy*f)
            local v=f<1 and shift/13 or 0
            bomb.Velocity=Vector(dx*v,dy*v)
        end
        world.time=t
        local c=ai:tick(Game(),p)
        if c.use=="bomb" then
            assert(not placed,"duplicate bomb")
            placed=t
            local point=ai.mem.escape
            local len=math.sqrt((point.x-320)^2+(point.y-240)^2)
            dx,dy=(point.x-320)/len,(point.y-240)/len
            bomb=fakeEntity(E.ENTITY_BOMB,320,240)
            bomb.ToBomb=function(self) return self end
            bomb.FrameCount,bomb.RadiusMultiplier,bomb.IsFetus=0,1,false
            world.entities={bomb}
            p.bombs=0
        end
        local mx,my=c.mx or 0,c.my or 0
        local v=p.Velocity
        local drag=mx==0 and my==0 and 0.775 or 0.62
        local drive=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local vx,vy=drag*v.X+drive*mx,drag*v.Y+drive*my
        local x=p.Position.X+1.456*v.X+0.544*vx
        local y=p.Position.Y+1.456*v.Y+0.544*vy
        if x<70 or x>570 then x,vx=p.Position.X,0 end
        if y<150 or y>410 or (math.abs(x-320)<30 and y<230) then y,vy=p.Position.Y,0 end
        p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
        if bomb then
            local distance=math.sqrt((x-bomb.Position.X)^2+(y-bomb.Position.Y)^2)
            if trace then print(t,c.action,x,y,bomb.Position.X,bomb.Position.Y,distance) end
            if t-placed==40 then return distance end
        end
    end
    error("Expected a deliberate placement beside a tinted rock")
end
