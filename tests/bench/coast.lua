-- Start with momentum as the last foe dies. Touching an unwanted pedestal
-- at any time (including the wait for room clear) fails the trial.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
cfg.allowDevilDeals=true -- A safe trade must remain reachable past a rejected one.
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local C=CollectibleType

return function(seed,trace)
    local n=seed-1
    local side=n%2==0 and 1 or -1
    local deal=n//2%2==0
    local speed=({1,1.3,1.65,2})[1+n//4%4]
    -- First row uses the observed V9JE 2M9B t22930 pose. The dash here
    -- is only an initial velocity, subject to normal drag thereafter.
    local start=({{92,49,13.3,6.9},{63,16,10,2},{50,0,7.5,0},{42,-8,5,0}})[1+n//16%4]
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.room,world.level,world.p,world.entities,world.quality=r,l,p,{},{}
    r.kind,l.stage=deal and RoomType.ROOM_DEVIL or RoomType.ROOM_TREASURE,deal and 7 or 3
    p.maxRed,p.red,p.MoveSpeed=8,7,speed
    p.Position,p.Velocity=Vector(320-side*(40+start[1]),320-start[2]),Vector(side*start[3],start[4])
    local wanted=deal and C.COLLECTIBLE_MARK or C.COLLECTIBLE_TRACTOR_BEAM
    local unwanted=deal and C.COLLECTIBLE_DEAD_CAT or C.COLLECTIBLE_MARS
    if not deal then p.Damage,p.items[C.COLLECTIBLE_20_20]=2.8,true end
    for i,id in ipairs({unwanted,wanted}) do
        local e=fakeEntity(EntityType.ENTITY_PICKUP,320+side*(i==1 and -40 or 40),320)
        e.Variant,e.SubType=PickupVariant.PICKUP_COLLECTIBLE,id
        e.OptionsPickupIndex,e.Price=deal and 0 or 1,deal and (i==1 and -2 or -1) or 0
        world.quality[id]=id==C.COLLECTIBLE_MARS and 2 or 3
        world.entities[i]=e
    end
    move.refresh(r)
    local function result(t,id)
        return {seed=seed,speed=speed,room=deal and "deal" or "treasure",phase=side,
            loadout=deal and "standard" or "20/20",mutation="inertia "..start[3],
            ticks=t,damage=0,hits=0,shots=0,clear=id==wanted,timeout=not id,
            taken=id or "none",expected=wanted,reason=id and id~=wanted and "wrong_choice" or nil}
    end
    for t=1,100 do
        world.time,r.frame,r.clear=t,t+158,t>=3
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        move.step(p,c,r)
        local dx,dy=p.Position.X-x,p.Position.Y-y
        if trace then print(t,x,y,c.action,c.mx,c.my,ai.mem.key) end
        for _,e in ipairs(world.entities) do
            local u,v=x-e.Position.X,y-e.Position.Y
            local f=math.max(0,math.min(1,-(u*dx+v*dy)/math.max(1e-8,dx*dx+dy*dy)))
            if (u+f*dx)^2+(v+f*dy)^2<=25^2 then return result(t,e.SubType) end
        end
    end
    return result(100)
end
