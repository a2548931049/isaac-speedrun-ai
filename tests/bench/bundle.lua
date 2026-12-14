-- Purchase by physical contact, debit the wallet, and pass the resulting
-- player into a battle. The unchosen item cannot contribute to that fight.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local C=CollectibleType
local eyes,beam,damage=C.COLLECTIBLE_20_20,C.COLLECTIBLE_TRACTOR_BEAM,C.COLLECTIBLE_STEVEN
return function(seed,trace,legacy,simulate)
    local n=seed-1
    local arm=n//48%3
    local side=n%2==0 and 1 or -1
    local battle=({"pursuit","swarm","sidestep"})[n//2%3+1]
    local phase=6001+n%48//6+8*(n//144)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.room,world.level,world.p,world.entities=r,l,p,{}
    r.kind,l.stage=RoomType.ROOM_SHOP,2
    p.Position,p.coins=Vector(320,400),14
    p.MoveSpeed=({0.75,1,1.25,1.55})[1+phase%4]
    -- Deliberately raise the rival's fixture quality to make it win
    -- on individual scores. No claim about the actual item pool.
    world.quality={[eyes]=4,[beam]=3,[damage]=4}
    -- The two controls remove one offer, keeping layout and enemy RNG.
    for i,id in ipairs({eyes,damage,beam}) do
        if not (arm==1 and id==damage or arm==2 and id==beam) then
            local e=fakeEntity(EntityType.ENTITY_PICKUP,320+side*(i-2)*120,240)
            e.Variant,e.SubType,e.Price=PickupVariant.PICKUP_COLLECTIBLE,id,7
            world.entities[#world.entities+1]=e
        end
    end
    move.refresh(r)
    local taken={}
    local function finish(row,t)
        row.seed,row.room,row.phase=seed,battle,side
        row.loadout=({"shop 14","20/20 + tractor","20/20 + damage"})[arm+1]
        row.expected,row.taken=({"any two","245 + 397","245 + 50"})[arm+1],table.concat(taken,"/")
        row.buyTicks,row.fightTicks,row.ticks=t,row.ticks,t+row.ticks
        if #taken~=2 or p.coins~=0 or (arm==1 and not (p.items[eyes] and p.items[beam]))
            or (arm==2 and not (p.items[eyes] and p.items[damage])) then
            row.clear=false
            if not row.timeout then row.reason="wrong_bundle" end
        end
        return row
    end
    for t=1,180 do
        world.time,r.frame=t,t
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        for i,e in ipairs(world.entities) do
            if (p.Position.X-e.Position.X)^2+(p.Position.Y-e.Position.Y)^2<=25^2 then
                assert(p.coins>=e.Price)
                p.coins=p.coins-e.Price
                p.items[e.SubType]=true
                taken[#taken+1]=e.SubType
                table.remove(world.entities,i)
                p.Damage=(p.items[damage] and 4.5 or 3.5)*(p.items[eyes] and 0.8 or 1)
                -- Both paired pickups in the instrumented game raised
                -- TearRange to 360. Retain the older volley suite as-is.
                if p.items[beam] then p.MaxFireDelay,p.ShotSpeed,p.TearRange=30/(30/11+1)-1,1.16,360 end
                if trace then print("buy",t,e.SubType,p.coins,p.Damage,p.MaxFireDelay+1) end
                if #taken==2 then
                    p.Velocity=Vector(0,0)
                    return finish(simulate(battle,phase,trace,legacy,nil,nil,p),t)
                end
                break
            end
        end
    end
    return finish({ticks=0,speed=p.MoveSpeed,timeout=true,damage=0,shots=0,hits=0},180)
end
