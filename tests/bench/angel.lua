-- YAEN XV27, 15.7. The log has the four pedestal coordinates and
-- obstruction mask but not the grid entity types. Vary both approaches.
local G,R,E,K=GridEntityType,RoomType,EntityType,PickupVariant
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
return function(seed,trace)
    local n=seed-1
    local keys=n%4
    local golden=keys==3
    if golden then keys=0 end
    local collision=n//4%2==0 and GridCollisionClass.COLLISION_WALL or GridCollisionClass.COLLISION_SOLID
    local side=n//8%2==0
    local entry=n//16%4
    local speed=({0.8,1,1.3})[1+n//64%3]
    local row={seed=seed,room="angel",speed=speed,phase=entry,variant=collision,
        mutation=side and "horizontal" or "vertical",keys=keys,golden=golden,damage=0,hits=0,shots=0}
    local function result(item,opened,t,left)
        row.taken,row.opened,row.ticks,row.keysSpent=item,opened,t,keys-left
        row.clear=(keys==0 and not golden and item==0 and opened==0 and t<140)
            or ((keys>0 or golden) and item>0 and opened==1 and row.keysSpent==(golden and 0 or 1))
        return row
    end
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    l.stage,r.kind,r.clear=4,R.ROOM_ANGEL,true
    p.keys,p.bombs,p.MoveSpeed=keys,4,speed
    p.HasGoldenKey=function() return golden end
    r:door(entry,85,R.ROOM_BOSS,false)
    local door=r.doors[entry].Position
    local dx,dy=entry==0 and 40 or entry==2 and -40 or 0,entry==1 and 40 or entry==3 and -40 or 0
    p.Position=Vector(door.X+dx,door.Y+dy)
    local ids={390,101,498,579}
    local count=0
    for _,y in ipairs({1,7}) do
        for _,x in ipairs({1,13}) do
            local ax,ay=x==1 and 2 or 12,y==1 and 2 or 6
            local lx,ly=side and ax or x,side and y or ay
            local bx,by=side and x or ax,side and ay or y
            r:put(bx,by,G.GRID_PILLAR,side and GridCollisionClass.COLLISION_SOLID or GridCollisionClass.COLLISION_WALL)
            r:put(lx,ly,G.GRID_LOCK,collision)
            count=count+1
            local e=fakeEntity(E.ENTITY_PICKUP,40+40*x,120+40*y)
            e.Variant,e.SubType,e.OptionsPickupIndex=K.PICKUP_COLLECTIBLE,ids[count],1
            world.quality[e.SubType]=({3,2,1,3})[count]
            world.entities[count]=e
        end
    end
    local heart=fakeEntity(E.ENTITY_PICKUP,320,320)
    heart.Variant,heart.SubType=K.PICKUP_HEART,HeartSubType.HEART_SOUL
    world.entities[5]=heart
    r:put(7,3,G.GRID_PILLAR,GridCollisionClass.COLLISION_SOLID)
    move.refresh(r)
    local opened=0
    for t=1,140 do
        world.time,r.frame=t,t
        local c=ai:tick(Game(),p)
        if trace and (t%10==0 or t==4) then print(t,c.action,ai.mem.goal and ai.mem.goal.key,p.Position.X,p.Position.Y,c.mx,c.my) end
        move.step(p,c,r)
        if p.keys>0 or golden then
            for i,g in pairs(r.grids) do
                local pt=r:GetGridPosition(i)
                local ux,uy=pt.X-p.Position.X,pt.Y-p.Position.Y
                if g:GetType()==G.GRID_LOCK and ux^2+uy^2<38^2
                    and ux*(c.mx or 0)+uy*(c.my or 0)>0 then
                    r.grids[i]=nil
                    move.refresh(r)
                    if not golden then p.keys=p.keys-1 end
                    opened=opened+1
                    break
                end
            end
        end
        if world.entities[5] and (p.Position.X-320)^2+(p.Position.Y-320)^2<19^2 then
            p.soul=p.soul+2
            world.entities[5]=nil
        end
        for i=1,4 do
            local e=world.entities[i]
            if (e.Position.X-p.Position.X)^2+(e.Position.Y-p.Position.Y)^2<22^2 then
                return result(e.SubType,opened,t,p.keys)
            end
        end
        if c.action=="return" or c.action=="boss" then return result(0,opened,t,p.keys) end
    end
    return result(0,opened,140,p.keys)
end
