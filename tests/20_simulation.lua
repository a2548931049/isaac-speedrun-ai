-- Repeatable movement experiments based on the observed speed-1 step response.
-- They exercise the real planner, not damage or enemy logic from the game.
local Arena=include("speedrun_ai.arena")
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local function scene()
    world.p,world.level,world.room,world.entities=fakePlayer(),fakeLevel(),fakeRoom(),{}
    world.paused=false
    return Pilot.new(cfg),world.p,world.room
end
local function step(ai,arena,allowRetracted)
    local p=world.p
    world.time,world.room.frame=world.time+1,world.room.frame+1
    local c=ai:tick(Game(),p)
    local mx,my=c.mx or 0,c.my or 0
    assert(mx==mx and my==my and math.max(math.abs(mx),math.abs(my))<=1.001,"invalid motion")
    local nx,ny=0.78*p.Velocity.X+0.96*mx*p.MoveSpeed,0.78*p.Velocity.Y+0.96*my*p.MoveSpeed
    local x,y=p.Position.X,p.Position.Y
    local tx=x+1.5*p.Velocity.X+0.5*nx
    local ty=y+1.5*p.Velocity.Y+0.5*ny
    if arena:free(tx,y,10,nil,allowRetracted) then x=tx else nx=0 end
    if arena:free(x,ty,10,nil,allowRetracted) then y=ty else ny=0 end
    p.Position,p.Velocity=Vector(x,y),Vector(nx,ny)
    return c
end

local dodged,total=0,0
for _,speed in ipairs({6,10,14}) do
    for i=0,15 do
        local ai,p,r=scene()
        local arena=Arena.new(r,false)
        r.clear=false
        local ux,uy=math.cos(i*math.pi/8),math.sin(i*math.pi/8)
        local threat=fakeEntity(EntityType.ENTITY_PROJECTILE,320+ux*105,280+uy*105)
        threat.Velocity,threat.Size=Vector(-ux*speed,-uy*speed),5
        local target=fakeEntity(EntityType.ENTITY_GAPER,500,280)
        world.entities={threat,target}
        local hit=false
        for tick=1,math.ceil(180/speed) do
            local x,y=p.Position.X,p.Position.Y
            local bx,by=threat.Position.X,threat.Position.Y
            step(ai,arena)
            threat.Position=Vector(bx-ux*speed,by-uy*speed)
            for j=0,3 do
                local dx=x-bx+(p.Position.X-x+ux*speed)*j/3
                local dy=y-by+(p.Position.Y-y+uy*speed)*j/3
                if dx*dx+dy*dy<(p.Size+threat.Size)^2 then hit=true end
            end
        end
        total=total+1
        if not hit then dodged=dodged+1 end
    end
end
print(("Simulated direct shots avoided: %d/%d."):format(dodged,total))
check("Avoid at least 90% of deterministic solitary shots",dodged/total>=0.9)

local arrived=0
for _,gap in ipairs({1,2,3,5,6,7}) do
    local ai,p,r=scene()
    p.Position=Vector(120,280)
    for row=1,7 do if row~=gap then r:put(7,row,GridEntityType.GRID_ROCK,3) end end
    local arena=Arena.new(r,false)
    local pick=fakeEntity(EntityType.ENTITY_PICKUP,520,280)
    pick.Variant,pick.SubType=PickupVariant.PICKUP_COLLECTIBLE,CollectibleType.COLLECTIBLE_SACRED_HEART
    world.entities={pick}
    for frame=1,180 do
        step(ai,arena)
        if (p.Position.X-520)^2+(p.Position.Y-280)^2 < 20^2 then
            arrived=arrived+1
            break
        end
    end
end
print(("Simulated single-gap rooms traversed: %d/6."):format(arrived))
check("Path following crosses each gap",arrived==6)

-- These maps are generated only in the offline harness. In-game planning
-- does not reseed or consume any of the game's RNG streams.
math.randomseed(3401)
for _,speed in ipairs({0.65,1.0,1.45,2.0}) do
 local arrivals,unreachable,frames,examples=0,0,0,{}
 for n=1,40 do
    local ai,p,r=scene()
    p.MoveSpeed=speed
    p.Position=Vector(80,280)
    for row=1,7 do for col=2,12 do if math.random()<0.26 then r:put(col,row,GridEntityType.GRID_ROCK,3) end end end
    local arena=Arena.new(r,false)
    local pick=fakeEntity(EntityType.ENTITY_PICKUP,560,280)
    pick.Variant,pick.SubType=PickupVariant.PICKUP_COLLECTIBLE,CollectibleType.COLLECTIBLE_SACRED_HEART
    world.entities={pick}
    if not arena:flood(80,280,{}).dist[arena:index(560,280)] then unreachable=unreachable+1 else
     for frame=1,250 do
        local c=step(ai,arena)
        if (p.Position.X-560)^2+(p.Position.Y-280)^2 < 20^2 then
            arrivals=arrivals+1
            frames=frames+frame
            break
        end
        if frame==250 then examples[#examples+1]=('%d@%.0f,%.0f/%s'):format(n,p.Position.X,p.Position.Y,c.action) end
     end
    end
 end
 print(string.format("Speed %.2f: %d/%d reachable, %d disconnected",speed,arrivals,40-unreachable,unreachable))
 check("Navigate reachable maps at speed "..speed.." "..table.concat(examples,","),arrivals==40-unreachable)
end
-- Depths I, YQ0G BYR6, grid 80. The whole middle is a pit. Both
-- walkable edges alternate between 60 raised and 60 retracted ticks.
for _,speed in ipairs({0.65,1,1.55,2}) do
    for _,offset in ipairs({0,23,47,69,96,112}) do
        local ai,p,r=scene()
        local l=world.level
        p.Position,p.MoveSpeed=Vector(560,280),speed
        l.stage=5
        l:add(85,1,RoomType.ROOM_DEFAULT,true)
        l:add(83,2,RoomType.ROOM_DEFAULT)
        l:add(82,3,RoomType.ROOM_BOSS)
        r:door(2,85,RoomType.ROOM_DEFAULT,false)
        r:door(0,83,RoomType.ROOM_DEFAULT,false)
        local spikes={}
        for row=1,7 do
            local edge = row==1 or row==7
            local wide = row>=3 and row<=5
            for col=wide and 4 or 5,wide and 10 or 9 do
                if edge then
                    r:put(col,row,GridEntityType.GRID_SPIKES_ONOFF,0)
                    local grid=r.grids[row*15+col]
                    grid.ToSpikes=function(self) return self end
                    spikes[#spikes+1]=grid
                else r:put(col,row,GridEntityType.GRID_PIT,1) end
            end
        end
        local arena=Arena.new(r,false)
        local arrived,injured,returned=false,false,false
        for frame=1,240 do
            local time=(frame+offset)%120
            for _,tile in ipairs(spikes) do tile.State,tile.Timeout=math.floor(time/60),60-time%60 end
            local c=step(ai,arena,"timed")
            if time < 60 and p.Position.X>212 and p.Position.X<428 then injured=true end
            if c.action=="return" then returned=true end
            if p.Position.X<93 and math.abs(p.Position.Y-280)<19 then arrived=true break end
        end
        check(("Spike corridor speed=%.2f offset=%d arrival=%s damage=%s turnback=%s"):format(
            speed,offset,tostring(arrived),tostring(injured),tostring(returned)),arrived and not injured and not returned)
    end
end
print("Timed spike crossings: 24/24.")
print(("Total assertions passed: %d."):format(testCount()))
