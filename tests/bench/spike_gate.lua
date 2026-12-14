-- XR76 7ZT1, 5/21 (1.447). Room geometry from the player's screenshot.
-- Cycle phase, tear travel and the four-hit break are controlled test inputs.
local Pilot=include("speedrun_ai.pilot")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local cfg=include("speedrun_ai.config")
local G,R=GridEntityType,RoomType

return function(speed,offset,back,shift)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.MoveSpeed,p.MaxFireDelay,p.bombs=speed,14.2,11
    p.items[CollectibleType.COLLECTIBLE_INNER_EYE]=true
    local sign=back and -1 or 1
    p.Position=Vector(320-sign*240,280)
    l.stage=5
    l:add(84-sign,20,R.ROOM_DEFAULT,true)
    l:add(84-2*sign,19,R.ROOM_DEFAULT,false) -- tempting exploration fallback
    l:add(84+sign,1,R.ROOM_BOSS,false)
    r:door(back and 2 or 0,84-sign,R.ROOM_DEFAULT,false)
    r:door(back and 0 or 2,84+sign,R.ROOM_BOSS,false)
    for _,row in ipairs({1,2,6,7}) do
        for col=2,12 do
            if (row~=1 and row~=7) or (col~=4 and col~=10) then r:put(col,row,G.GRID_PIT,1) end
        end
    end
    for _,row in ipairs({3,5}) do r:put(7,row,G.GRID_PIT,1) end
    for _,x in ipairs({200,440}) do
        for _,y in ipairs({160,400}) do
            world.entities[#world.entities+1]=fakeEntity(EntityType.ENTITY_FIREPLACE,x,y)
        end
    end
    local spikes={}
    for col=3,11 do
        if col~=7 then
            for row=3,5 do
                r:put(col,row,G.GRID_SPIKES_ONOFF,0)
                local tile=r.grids[col+row*r.w]
                tile.ToSpikes=function(self) return self end
                tile.x,tile.y=40+40*col,120+40*row
                spikes[#spikes+1]=tile
            end
        end
    end
    r:put(7,4,G.GRID_POOP,GridCollisionClass.COLLISION_OBJECT)
    move.refresh(r)
    local ai=Pilot.new(cfg)
    local nextShot,hits,breakAt=0,0,nil
    for t=1,500 do
        world.time,r.frame=t,t
        if t==breakAt then
            r.grids[67]=nil
            move.refresh(r)
        end
        for _,tile in ipairs(spikes) do
            local phase=(offset+t+(tile.x>320 and shift or 0))%120
            tile.State,tile.Timeout=phase<60 and 1 or 0,60-phase%60
        end
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        if c.use=="bomb" then return false,"spent bomb" end
        if r.grids[67] and c.sx==sign and math.abs(y-280)<12 and math.abs(x-320)<=224 and t>=nextShot then
            hits,nextShot=hits+1,t+16
            if hits==4 then breakAt=t+20 end
        end
        move.step(p,c,r)
        x,y=p.Position.X,p.Position.Y
        if r.grids[67] and math.abs(x-320)<190 then return false,"approached before breaking" end
        for _,tile in ipairs(spikes) do
            if tile.State==0 and math.abs(x-tile.x)<28 and math.abs(y-tile.y)<28 then
                return false,"spike contact at "..t
            end
        end
        if (x-320)*sign < -248 then return false,"returned to previous room" end
        if (x-320)*sign > 240 and math.abs(y-280)<18 then return breakAt and t>breakAt,t end
    end
    return false,"timeout"
end
