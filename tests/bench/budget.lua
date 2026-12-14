-- A shorter route through two locks competes with one breakable rock.
-- Commit a use only in range. This models access, not blast timing or damage.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local movement=dofile(TEST_ROOT.."/bench/movement.lua")
local G,R,K=GridEntityType,RoomType,GridCollisionClass

return function(seed,trace,speedOverride)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    local keys=(seed-1)%3
    local speed=speedOverride or ({1,0.65,1.3,2})[1+(seed-1)//3%4]
    local row=(seed-1)//12%2==0 and 2 or 6
    p.Position,p.keys,p.bombs,p.MoveSpeed=Vector(120,280),keys,1,speed
    l:add(85,1,R.ROOM_BOSS,false)
    r:door(2,85,R.ROOM_BOSS,false)
    for y=1,7 do
        for x=6,7 do r:put(x,y,G.GRID_PIT,K.COLLISION_PIT) end
    end
    for x=6,7 do r:put(x,4,G.GRID_LOCK,K.COLLISION_SOLID) end
    r:put(6,row,G.GRID_ROCK,K.COLLISION_SOLID)
    r.grids[7+r.w*row]=nil
    movement.refresh(r)
    local action,first,wait,unlocked=nil,nil,0,0
    local function result(t,reason)
        return {seed=seed,speed=speed,variant=keys,phase=row,ticks=t,clear=not reason,reason=reason,
            timeout=reason=="timeout",shots=0,hits=0,damage=0,first=first,wait=wait,
            keysSpent=keys-p.keys,bombsSpent=1-p.bombs}
    end
    for t=1,600 do
        world.time,r.frame=t,t
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        if c.action=="wait" then wait=wait+1 end
        if trace and (action~=c.action or c.use or t%30==0) then
            print(t,math.floor(x),math.floor(y),c.action,c.use or "-",p.keys,p.bombs)
        end
        action=c.action
        if c.use=="bomb" then
            local i=6+r.w*row
            local rock=r:GetGridPosition(i)
            if p.bombs<1 or not r.grids[i] or (x-rock.X)^2+(y-rock.Y)^2>60^2 then
                return result(t,"wasted_bomb")
            end
            p.bombs,first,r.grids[i]=p.bombs-1,first or "rock",nil
            movement.refresh(r)
        end
        movement.step(p,c,r)
        x,y=p.Position.X,p.Position.Y
        local lock=6+unlocked+4*r.w
        if unlocked<2 and p.keys>0 and math.abs(y-280)<24
            and math.abs(x-r:GetGridPosition(lock).X)<31 and (c.mx or 0)>0 then
            p.keys,unlocked,first,r.grids[lock]=p.keys-1,unlocked+1,first or "lock",nil
            movement.refresh(r)
            if keys<2 then return result(t,"wasted_key") end
        end
        if x>550 and math.abs(y-280)<18 and (c.mx or 0)>0 then return result(t) end
    end
    return result(600,"timeout")
end
