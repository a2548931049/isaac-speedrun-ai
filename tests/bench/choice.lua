-- A score is insufficient. Check the first actual contact against an
-- independent expected pedestal, including mirrored approaches at four speeds.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
cfg.allowDevilDeals=true -- The deal fixtures exercise the opt-in trade policy.
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local C=CollectibleType
-- Preferred item, fixture quality, alternative, quality, starting inventory.
local pairsToTest={
    {397,3,50,3,245}, {494,3,50,3,245}, {374,3,50,3,245}, {524,3,50,3,245},
    {2,2,28,3,245,preferSpeed=true}, {153,3,50,3,245}, {28,2,414,3,shop=true},
    {219,1,593,2}, {397,3,50,3,153}, {50,3,565,1,reroll=true},
    {79,3,81,3,deal=true}, {593,2,565,1,reroll=true,rollBoth=true},
}
return function(seed,trace)
    local n=seed-1
    local test=pairsToTest[n%#pairsToTest+1]
    local side=n//#pairsToTest%2==0 and 1 or -1
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local ai=Pilot.new(cfg)
    p.MoveSpeed=({0.75,1,1.45,2})[1+n//(2*#pairsToTest)%4]
    p.Position,p.coins=Vector(320,400),15
    r.kind,l.stage=RoomType.ROOM_TREASURE,2
    if test.shop then
        r.kind,l.stage=RoomType.ROOM_SHOP,6
        l:add(85,1,RoomType.ROOM_BOSS,false)
        r:door(2,85,RoomType.ROOM_BOSS,false)
    end
    if test.deal then r.kind,l.stage,p.maxRed,p.red=RoomType.ROOM_DEVIL,7,8,7 end
    if test[5] then p.items[test[5]]=true end
    if test[5]==245 then p.Damage=2.8 end
    if test[5]==153 then p.MaxFireDelay=25 end
    if test.reroll then p.active,p.charge=C.COLLECTIBLE_D6,6 end
    world.room,world.p,world.level,world.entities,world.quality=r,p,l,{},{}
    for i=1,2 do
        local offset=(test.deal and 40 or 80)*(i==1 and side or -side)
        local e=fakeEntity(EntityType.ENTITY_PICKUP,320+offset,test.deal and 320 or 240)
        e.Variant,e.SubType=PickupVariant.PICKUP_COLLECTIBLE,test[2*i-1]
        e.Price=test.deal and -i or test.shop and 15 or 0
        e.OptionsPickupIndex=(test.shop or test.deal) and 0 or 1
        world.quality[e.SubType]=test[2*i]
        world.entities[i]=e
    end
    move.refresh(r)
    local expected=test.rollBoth and "reroll" or test[1]
    -- In the slowest fixture the high-quality mobility offer takes
    -- priority. At the cap neither a belt nor an exhausted shop perk pays.
    if test.preferSpeed and p.MoveSpeed==0.75 then expected=test[3] end
    if test.shop and p.MoveSpeed==2 then expected="leave" end
    local function result(t,taken)
        return {seed=seed,speed=p.MoveSpeed,room=test.shop and "shop" or test.deal and "deal" or "treasure",
            loadout=tostring(test[5] or (test.reroll and "D6" or "standard")),
            mutation=test[1].."/"..test[3].." expect "..expected,phase=side,
            clear=taken==expected,ticks=t,damage=0,hits=0,shots=0,timeout=taken==nil,
            taken=taken or "none",expected=expected,reason=taken and taken~=expected and "wrong_choice" or nil}
    end
    for t=1,120 do
        world.time,r.frame=t,t
        local c=ai:tick(Game(),p)
        if c.action=="reroll" and c.use=="item" then return result(t,"reroll") end
        move.step(p,c,r)
        local x,y=p.Position.X,p.Position.Y
        if trace then print(t,x,y,c.action,ai.mem.key) end
        for _,item in ipairs(world.entities) do
            if (x-item.Position.X)^2+(y-item.Position.Y)^2<=25^2 then return result(t,item.SubType) end
        end
        if test.shop and x>=556 and math.abs(y-280)<20 and (c.mx or 0)>0 then return result(t,"leave") end
    end
    return result(120)
end
