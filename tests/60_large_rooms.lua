-- Far side of an L-shaped room. Walking east first leads to a solid
-- quadrant. The route has several reversing corners and is >40 tiles long.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local function travel(speed,item)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.Position,p.MoveSpeed=Vector(80,240),speed
    r.w,r.h=28,16
    function r:IsPositionInRoom(v)
        return v.X>40 and v.X<1120 and v.Y>120 and v.Y<720 and not (v.X>=600 and v.Y<440)
    end
    local function blocked(i,j)
        return (i==5 and j~=11) or (i==10 and j~=3) or (i==15 and j~=13)
            or (i==20 and j~=9) or (i==24 and j~=13)
    end
    for j=1,14 do for i=1,26 do
        if blocked(i,j) then r:put(i,j,GridEntityType.GRID_ROCK,3) end
    end end
    if item then
        local reward=fakeEntity(EntityType.ENTITY_PICKUP,1080,560)
        reward.Variant,reward.SubType=PickupVariant.PICKUP_COLLECTIBLE,CollectibleType.COLLECTIBLE_SACRED_HEART
        world.entities={reward}
    else
        l:add(85,1,RoomType.ROOM_BOSS)
        r:door(6,85,RoomType.ROOM_BOSS,false)
        r.doors[6].Position=Vector(1120,560)
    end
    local function free(x,y)
        if x<70 or x>1090 or y<150 or y>690 or (x>570 and y<430) then return false end
        local i,j=math.floor((x-20)/40),math.floor((y-100)/40)
        for dx=-1,1 do for dy=-1,1 do
            if blocked(i+dx,j+dy) then
                local ex=math.max(0,math.abs(x-40-(i+dx)*40)-20)
                local ey=math.max(0,math.abs(y-120-(j+dy)*40)-20)
                if ex*ex+ey*ey<100 then return false end
            end
        end end
        return true
    end
    for t=1,770 do
        world.time=world.time+1
        local c=ai:tick(Game(),p)
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        local k=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local drag=mx==0 and my==0 and 0.775 or 0.62
        local vx,vy=v.X*drag+mx*k,v.Y*drag+my*k
        local u,w=x+v.X*1.456+vx*0.544,y+v.Y*1.456+vy*0.544
        if free(u,y) then x=u else vx=0 end
        if free(x,w) then y=w else vy=0 end
        p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
        if (item and (x-1080)^2+(y-560)^2<20^2) or
            (not item and x>1080 and math.abs(y-560)<18 and mx>0) then return t end
    end
    return nil
end
for _,speed in ipairs({0.65,1,1.45,2}) do
    check("Large L room second exit at speed "..speed,travel(speed,false))
    check("Far upgrade beyond forty grid steps at speed "..speed,travel(speed,true))
end
