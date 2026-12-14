-- GZA0 BMWS: the ending chest remained in the room under the player.
-- Treat stepping clear as a hypothesis. Ordinary chests in the control
-- group accept the first contact. Neither group allows a room detour.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
return function(seed,trace)
    local n=seed-1
    local speed=({0.75,1,1.45,2})[1+n%4]
    local side=n//4%2==0 and 1 or -1
    local guarded=n//8%2==0
    local center=n//16%2==0
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.room,world.level,world.p=r,l,p
    r.kind,l.rooms[84].Data.Type,l.stage=RoomType.ROOM_BOSS,RoomType.ROOM_BOSS,10
    l:add(97,1,RoomType.ROOM_DEFAULT,true)
    r:door(3,97,RoomType.ROOM_DEFAULT,false)
    local chest=fakeEntity(EntityType.ENTITY_PICKUP,center and 320 or 320+side*200,280)
    chest.Variant=PickupVariant.PICKUP_BIGCHEST
    world.entities={chest}
    p.MoveSpeed=speed
    p.Position=Vector(chest.Position.X-side*(guarded and 5 or 145),280)
    move.refresh(r)
    local armed,stepped=not guarded,false
    local function result(t,reason)
        return {seed=seed,speed=speed,room=center and "center" or "edge",phase=side,loadout="standard",
            mutation=guarded and "guarded" or "ready",ticks=t,clear=not reason,reason=reason,
            timeout=reason=="timeout",damage=0,hits=0,shots=0,stepped=stepped}
    end
    for t=1,150 do
        world.time,r.frame=t,t+700
        local c=ai:tick(Game(),p)
        if c.action=="stepOff" then stepped=true end
        if c.action=="replan" or ai.mem.goal and ai.mem.goal.type=="door" then return result(t,"left_chest") end
        move.step(p,c,r)
        local d=(p.Position.X-chest.Position.X)^2+(p.Position.Y-280)^2
        if d>=90^2 then armed=true end
        if trace then print(t,c.action,math.sqrt(d),armed) end
        if armed and d<=22^2 then return result(t,not guarded and stepped and "unneeded_detour" or nil) end
    end
    return result(150,"timeout")
end
