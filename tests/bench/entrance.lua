local R,G=RoomType,GridEntityType
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")

-- Simulate an entrance which remains disabled until the character has
-- moved away. Re-entering the adjacent room must never count as a fix.
return function(speed,previous,position,trace)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.time=p,r,l,{},0
    local sample=SAMPLES.exit
    local index=sample.grid
    local target=r:GetGridPosition(index)
    l.stage=sample.stage
    p.MoveSpeed=speed
    if position==160 then p.Position=Vector(sample.x,sample.y)
    elseif position==200 then p.Position=target
    else p.Position=Vector(target.X,target.Y<=280 and 400 or 160) end
    if previous then
        r.kind,l.index=previous,-1
        ai:tick(Game(),p)
        ai:resetRoom()
    end
    r.kind,l.index=R.ROOM_BOSS,84
    l.rooms[84].Data.Type=R.ROOM_BOSS
    l:add(83,1,R.ROOM_DEFAULT,true)
    r:put(index%r.w,index//r.w,G.GRID_TRAPDOOR,0)
    r:door(0,83,R.ROOM_DEFAULT,false)
    local cleared,stepped=false,false
    local closest=math.huge
    for t=1,190 do
        world.time,r.frame=t,t
        local c=ai:tick(Game(),p)
        if trace then print(t,p.Position.X,p.Position.Y,c.action,cleared) end
        if c.action=="return" or c.action=="replan" then return 0,stepped,closest,c.action end
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        local drag=mx==0 and my==0 and 0.775 or 0.62
        local k=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local vx,vy=drag*v.X+mx*k,drag*v.Y+my*k
        x,y=x+v.X*1.456+vx*0.544,y+v.Y*1.456+vy*0.544
        p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
        if c.action=="stepOff" then stepped=true end
        local distance=(x-target.X)^2+(y-target.Y)^2
        if distance>=90^2 then cleared=true end
        if previous and position==160 and not cleared then closest=math.min(closest,distance) end
        if cleared and distance<18^2 and c.action=="descend" then return t,stepped,closest end
    end
    return 0,stepped,closest,"timeout"
end
