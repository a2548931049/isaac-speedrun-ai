-- Synthetic outline like the moving-block room on floor 3 of Q4MA 88PZ.
-- This uses an independently specified path and checks the actual swept
-- distance between the centres; it does not call the AI's path predictor.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local G,E=GridEntityType,EntityType
local abs,sqrt,max,min=math.abs,math.sqrt,math.max,math.min
local corners={{520,160},{640,160},{640,240},{720,240},{720,320},{640,320},
    {640,400},{520,400},{520,320},{440,320},{440,240},{520,240}}
local positions={}
for i,c in ipairs(corners) do
    local n=corners[i%12+1]
    local dx,dy=n[1]-c[1],n[2]-c[2]
    local len=abs(dx)+abs(dy)
    local duration=len==120 and 18 or 12
    for k=0,duration-1 do
        local fraction=min(1,7.5*(k-1.5*(1-0.6^k))/len)
        positions[#positions+1]={c[1]+dx*fraction,c[2]+dy*fraction}
    end
end
local function at(t)
    return positions[t%#positions+1]
end
local function blocked(x,y)
    return x<70 or x>1090 or y<150 or y>690 or x>570 and y>410
        or x>530 and x<630 and y>170 and y<390
        or x>450 and x<710 and y>250 and y<310
        or (x>290 and x<430 or x>730 and x<870) and y>250 and y<310
end
return function(speed,phase,reverse,trace)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.time=p,r,l,{},0
    local tx,ty=reverse and 320 or 840,reverse and 680 or 160
    p.Position,p.MoveSpeed=reverse and Vector(840,160) or Vector(320,680),speed
    r.w,r.h=28,16
    function r:IsPositionInRoom(v) return not blocked(v.X,v.Y) end
    for j=1,14 do for i=1,26 do
        local x,y=40+i*40,120+j*40
        if blocked(x,y) and not (x>570 and y>410) then r:put(i,j,G.GRID_ROCK,3) end
    end end
    l:add(85,1,RoomType.ROOM_BOSS)
    local slot=reverse and 3 or 5
    r:door(slot,85,RoomType.ROOM_BOSS,false)
    r.doors[slot].Position=Vector(tx,ty+(reverse and 40 or -40))
    local function no() return false end
    for j,offset in ipairs({0,42,78,120}) do
        local e=fakeEntity(E.ENTITY_WALL_HUGGER,0,0)
        e.CanShutDoors,e.IsVulnerableEnemy=no,no
        e.InitSeed,e.Size,e.offset=134+j,16,offset
        world.entities[j]=e
    end
    local closest=math.huge
    for frame=1,320 do
        world.time=frame
        local t=frame+phase
        for _,e in ipairs(world.entities) do
            local a,b=at(t+e.offset-1),at(t+e.offset)
            e.Position,e.Velocity=Vector(b[1],b[2]),Vector(b[1]-a[1],b[2]-a[2])
        end
        local c=ai:tick(Game(),p)
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        local k=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local drag=mx==0 and my==0 and 0.775 or 0.62
        local vx,vy=v.X*drag+mx*k,v.Y*drag+my*k
        local u,w=x+v.X*1.456+vx*0.544,y+v.Y*1.456+vy*0.544
        if blocked(u,y) then u,vx=x,0 end
        if blocked(u,w) then w,vy=y,0 end
        for _,e in ipairs(world.entities) do
            local q=at(t+e.offset+1)
            local ax,ay=x-e.Position.X,y-e.Position.Y
            local dx,dy=u-q[1]-ax,w-q[2]-ay
            local f=max(0,min(1,-(ax*dx+ay*dy)/max(0.001,dx*dx+dy*dy)))
            closest=min(closest,sqrt((ax+f*dx)^2+(ay+f*dy)^2))
        end
        p.Position,p.Velocity=Vector(u,w),Vector(vx,vy)
        if trace and frame%3==0 then print(frame,math.floor(u),math.floor(w),mx,my,closest,c.action) end
        if (u-tx)^2+(w-ty)^2<24^2 then return frame,closest end
    end
    return 0,closest
end
