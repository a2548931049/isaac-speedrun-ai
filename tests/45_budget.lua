local C,K,E,H=CollectibleType,PickupVariant,EntityType,HeartSubType
local cfg=include("speedrun_ai.config")
local Pilot,Build=include("speedrun_ai.pilot"),include("speedrun_ai.build")
local Items,R=include("speedrun_ai.items"),include("speedrun_ai.resources")

local function shop()
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    r.kind,p.coins=RoomType.ROOM_SHOP,15
    return ai,p,r,l
end
local function offer(x,variant,sub,price,quality)
    local pick=fakeEntity(E.ENTITY_PICKUP,x,280)
    pick.Variant,pick.SubType,pick.Price=variant,sub,price
    if quality then world.quality[sub]=quality end
    world.entities[#world.entities+1]=pick
    return pick
end
local function choose(ai,ticks)
    for i=1,ticks or 6 do
        world.time=world.time+1
        ai:tick(Game(),world.p)
    end
    return ai.mem.goal and ai.mem.goal.entity
end

-- ZMHF V1LT and NTDK R0AN: an active we will leave on the floor
-- should not prevent a D6 roll. Protect worthwhile alternatives.
do
    local original=Isaac.GetItemConfig
    Isaac.GetItemConfig=function()
        local config=original()
        local get=config.GetCollectible
        function config:GetCollectible(id)
            local info=get(self,id)
            if id==C.COLLECTIBLE_HOURGLASS or id==C.COLLECTIBLE_PRAYER_CARD then
                info.Type=ItemType.ITEM_ACTIVE
            elseif id==C.COLLECTIBLE_DINNER then info.AddMaxHearts=2 end
            return info
        end
        return config
    end
    for _,id in ipairs({C.COLLECTIBLE_PRAYER_CARD,C.COLLECTIBLE_HOURGLASS}) do
        local ai,p,r=shop()
        r.kind,p.active,p.charge=RoomType.ROOM_TREASURE,C.COLLECTIBLE_D6,6
        offer(440,K.PICKUP_COLLECTIBLE,id,0,2)
        choose(ai)
        check("Roll a redundant active "..id,ai.mem.rolled)
        ai:resetRoom()
        local keep=offer(200,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_SAD_ONION,0,3)
        check("Keep the better option next to "..id,choose(ai)==keep.InitSeed and not ai.mem.rolled)
    end
    local ai,p,r=shop()
    r.kind,p.active,p.charge,p.red=RoomType.ROOM_BOSS,C.COLLECTIBLE_D6,6,4
    local dinner=offer(440,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_DINNER,0,1)
    check("Keep a free container with two red hearts",choose(ai,22)==dinner.InitSeed and not ai.mem.rolled)
    ai:resetRoom()
    p.red=6
    choose(ai,22)
    check("At full health a low-scoring Dinner can still roll",ai.mem.rolled)
    ai:resetRoom()
    local photo=offer(200,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_NEGATIVE,0,2)
    check("A second pedestal cannot reroll the exit photo",choose(ai,22)==photo.InitSeed and not ai.mem.rolled)
    Isaac.GetItemConfig=original
end

-- A projected second purchase can only use the remaining money and
-- must not count another member of the first item's option group.
do
    local ai,p,r,l=shop()
    p.coins,l.stage=14,2
    local eyes=offer(200,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_20_20,7,3)
    local beam=offer(440,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_TRACTOR_BEAM,7,3)
    local belt=offer(320,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BELT,1,3)
    p.Position=Vector(320,400)
    -- The discounted belt beats either item alone on utility, but
    -- buying it first leaves only 13 coins, one short of the pair.
    check("Buy a multi-shot component before the beam",choose(ai)==eyes.InitSeed)
    check("Preview does not grant a real item",not p.items[eyes.SubType] and p.coins==14)
    ai:resetRoom()
    p.coins=7
    world.quality[eyes.SubType]=2
    check("No bonus beyond the wallet",choose(ai)==belt.InitSeed)
    ai:resetRoom()
    p.coins=14
    eyes.OptionsPickupIndex,beam.OptionsPickupIndex=4,4
    check("No bonus for exclusive choices",choose(ai)==belt.InitSeed)
    ai:resetRoom()
    eyes.OptionsPickupIndex,beam.OptionsPickupIndex=0,0
    world.quality[eyes.SubType]=3
    local onion=offer(500,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_SAD_ONION,7,3)
    check("Do not overpay for a speculative pair",choose(ai)==onion.InitSeed)
end

-- RKQ2 KXE8: a free Consolation Prize should survive a D6/Perthro
-- decision, even if health is full and the room has just cleared.
do
    local ai,p,r,l=shop()
    r.kind,l.stage=RoomType.ROOM_BOSS,5
    p.active,p.charge,p.keys,p.bombs,p.coins=C.COLLECTIBLE_D6,6,3,10,7
    local prize=offer(400,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_CONSOLATION_PRIZE,0,1)
    check("Save a D6 charge on a free stat and resource drop",choose(ai,22)==prize.InitSeed and not ai.mem.rolled)
    ai:resetRoom()
    p.active,p.card=0,Card.RUNE_PERTHRO
    check("Save the pocket reroll too",choose(ai,22)==prize.InitSeed and not ai.mem.rolled)
    ai:resetRoom()
    p.card,p.coins,r.kind,prize.Price=0,15,RoomType.ROOM_SHOP,15
    check("The free bonus cannot fund a shop purchase",choose(ai)==nil and ai.mem.ratings[1].score==33)
    ai:resetRoom()
    world.entities={}
    r.kind,l.stage=RoomType.ROOM_TREASURE,4
    p.Position=Vector(320,160)
    for x=3,5 do for y=3,5 do
        if x~=4 or y~=4 then r:put(x,y,GridEntityType.GRID_SPIKES,0,0) end
    end end
    offer(200,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_MOMS_RAZOR,0,2)
    local safe=offer(440,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_DEAD_EYE,0,3)
    check("Take Dead Eye without crossing the spike ring",choose(ai)==safe.InitSeed)
end

-- ZMHF V1LT t6689..6751. The missing page was on open ground with
-- 20 ticks of pickup delay. It remained after the angel room visit.
do
    local ai,p,r,l=shop()
    p.maxRed,p.red,p.soul,p.Position=6,6,11,Vector(156,376)
    r.kind,l.stage=RoomType.ROOM_BOSS,3
    local getConfig=Isaac.GetItemConfig
    local id=C.COLLECTIBLE_MISSING_PAGE_2
    Isaac.GetItemConfig=function()
        local config=getConfig()
        local get=config.GetCollectible
        function config:GetCollectible(item)
            local info=get(self,item)
            if item==id then info.AddBlackHearts=2 end
            return info
        end
        return config
    end
    local page=offer(320,K.PICKUP_COLLECTIBLE,id,0,0)
    page.Position,page.Wait=Vector(320,360),20
    p.active,p.charge=C.COLLECTIBLE_D6,6
    check("Take the reachable free black heart before leaving",choose(ai,22)==page.InitSeed
        and ai.mem.ratings[1].score>=48 and not ai.mem.rolled)
    ai:resetRoom()
    p.active,p.soul=0,18
    check("No bonus at the heart cap",choose(ai,22)==nil and ai.mem.ratings[1].score==24)
    ai:resetRoom()
    p.soul,p.CanPickBlackHearts=11,function() return false end
    check("Respect blocked black heart pickup",choose(ai,22)==nil)
    ai:resetRoom()
    page.Price,p.CanPickBlackHearts=5,function() return true end
    check("Do not inflate paid offers",choose(ai,22)==nil and ai.mem.ratings[1].score==24)
    Isaac.GetItemConfig=getConfig
end

do
    local ai,p,r=shop()
    r.kind=RoomType.ROOM_TREASURE
    local puppy=offer(400,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BLOOD_PUPPY,0,1)
    check("Fast route declines Blood Puppy even when free",choose(ai)==nil and ai.mem.ratings[1].score==0)
    ai:resetRoom()
    p.active,p.charge=C.COLLECTIBLE_D6,6
    choose(ai,22)
    check("An available charge may reroll Blood Puppy",ai.mem.rolled)
    ai:resetRoom()
    local strong=offer(240,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_CRICKETS_HEAD,0,4)
    check("Do not reroll away a better pedestal",choose(ai)==strong.InitSeed and not ai.mem.rolled)
    world.entities={puppy}
    ai:resetRoom()
    p.active,p.charge,cfg.route=0,0,"light"
    check("Other routes keep the previous valuation",choose(ai)==puppy.InitSeed)
    cfg.route="fast"
end

-- CGWC 868X. The first deal offered Dark Matter for one red container.
-- The fifth-floor pedestal traded movement speed for health.
do
    local ai,p,r,l=shop()
    p.items[C.COLLECTIBLE_20_20],p.Damage=true,2.8
    p.maxRed,p.red,p.soul=8,8,1
    r.kind,l.stage=RoomType.ROOM_DEVIL,2
    local dark=offer(360,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_DARK_MATTER,PickupPrice.PRICE_ONE_HEART,3)
    local originalDeals=cfg.allowDevilDeals
    cfg.allowDevilDeals=false
    check("Decline even an affordable damage upgrade without health trades",choose(ai)==nil)
    cfg.allowDevilDeals=true
    ai:resetRoom()
    check("Count Dark Matter damage in an affordable deal",choose(ai)==dark.InitSeed)
    p.maxRed,p.red,p.soul=6,6,0
    ai:resetRoom()
    check("The damage upgrade cannot spend the heart reserve",choose(ai)==nil)
    cfg.allowDevilDeals=originalDeals
    world.entities={}
    r.kind,l.stage=RoomType.ROOM_TREASURE,5
    p.maxRed,p.red,p.soul=8,8,2
    ai:resetFloor()
    local lard=offer(400,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BUCKET_OF_LARD,0,1)
    check("Keep normal speed when health is ample",choose(ai)==nil and ai.mem.ratings[1].estimate.net<0)
    p.red,p.soul=2,0
    ai:resetRoom()
    check("Prefer emergency health over movement speed",choose(ai)==lard.InitSeed)
end

do
    local ai,p,r,l=shop()
    p.Position,p.coins=Vector(480,280),3
    l.stage,r.kind=6,RoomType.ROOM_DEFAULT
    l:add(85,1,RoomType.ROOM_BOSS)
    r:door(2,85,RoomType.ROOM_BOSS,false)
    local coin=offer(120,K.PICKUP_COIN,CoinSubType.COIN_PENNY,0)
    check("Skip the late one-penny round trip",choose(ai)==nil and ai.mem.goal.action=="boss")
    p.coins=14
    ai:resetRoom()
    check("A distant penny can complete the shopping budget",choose(ai)==coin.InitSeed)
    p.coins=3
    coin.Position=Vector(520,280)
    ai:resetRoom()
    check("Pick up the same penny on the way",choose(ai)==coin.InitSeed)
end

do
    local ai,p,r,l=shop()
    local id=C.COLLECTIBLE_STEVEN
    local b=Build.read(p)
    -- Keep the original short-save regression separate from a Cathedral run.
    b.goalStage=6
    ai.cfg=setmetatable({fastGoalStage=6},{__index=cfg})
    local early=Items.estimate(id,b,1,0,40,0)
    local late=Items.estimate(id,b,6,0,40,0)
    check("A damage upgrade has a shorter payback window before Mom",early.net>0 and late.net<0)
    local paid=Items.estimate(id,b,1,10,40,12)
    check("Spend and risk reduce the estimated saving",early.net-paid.net==42)
    b.damage,b.delay=20,4
    check("High output reduces the time saved by more damage",Items.estimate(id,b,1,0,40,0).net<early.net)
    b.fragile=true
    check("Survival counts even very late",Items.estimate(C.COLLECTIBLE_HOLY_MANTLE,b,6,0,40,0).net>0)
    r.kind,l.stage=RoomType.ROOM_DEFAULT,6
    p.Position=Vector(320,280)
    l:add(85,1,RoomType.ROOM_BOSS)
    r:door(2,85,RoomType.ROOM_BOSS,false)
    local item=offer(120,K.PICKUP_COLLECTIBLE,id,0,2)
    check("Skip the late round trip",choose(ai)==nil and ai.mem.goal.action=="boss" and ai.mem.ratings[1].estimate.skip)
    item.Position=Vector(440,280)
    ai:resetRoom()
    check("Take the same item en route",choose(ai)==item.InitSeed and ai.mem.ratings[1].estimate.detour==0)
    item.Position=Vector(120,280)
    l.stage=1
    ai:resetFloor()
    check("The same detour pays early",choose(ai)==item.InitSeed)
    l.stage=6
    ai.cfg=cfg
    ai:resetFloor()
    check("A run continuing past Mom still benefits from the detour",choose(ai)==item.InitSeed)
end
do
    local ai,p,r,l=shop()
    r.kind,l.stage,p.coins=RoomType.ROOM_BOSS,1,3
    r:put(7,2,GridEntityType.GRID_TRAPDOOR,0)
    local prize=offer(360,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_PAGEANT_BOY,0,0)
    prize.Wait=20
    check("Take the free coin reward before descending",choose(ai,20)==prize.InitSeed)
    world.entities={}
    local coin=offer(80,K.PICKUP_COIN,CoinSubType.COIN_PENNY,0)
    p.Position,p.coins=Vector(560,280),14
    check("Collect the coin that reaches the shop budget",choose(ai)==coin.InitSeed)
    world.entities={}
    ai:resetRoom()
    offer(240,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_STRANGE_ATTRACTOR,0,0)
    check("Do not take every zero-quality item",choose(ai,20)==nil)
end
do
    local ai,p,r,l=shop()
    l.stage,r.kind,p.coins,p.keys=5,RoomType.ROOM_DEFAULT,20,7
    l:add(83,1,RoomType.ROOM_DEFAULT)
    l:add(82,2,RoomType.ROOM_SHOP)
    l:add(85,3,RoomType.ROOM_BOSS)
    r:door(0,83,RoomType.ROOM_DEFAULT,false)
    r:door(2,85,RoomType.ROOM_BOSS,false)
    choose(ai)
    check("Spend a late upgrade budget via a short branch",ai.mem.goal.action=="shop")
    p.keys=1
    ai:resetRoom()
    choose(ai)
    check("Keep the next treasure key",ai.mem.goal.action=="boss")
    p.keys,p.coins=7,7
    ai:resetRoom()
    choose(ai)
    check("Do not detour without purchasing power",ai.mem.goal.action=="boss")
    p.items[C.COLLECTIBLE_STEAM_SALE]=true
    ai:resetRoom()
    choose(ai)
    check("Plan around the discount",ai.mem.goal.action=="shop")
end
do
    local ai,p,r,l=shop()
    p.coins,l.stage=20,5
    local upgrade=offer(400,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BELT,15,2)
    check("Use spare cash on a useful late upgrade",choose(ai)==upgrade.InitSeed)
    p.coins=14
    ai:resetRoom()
    check("Actual listed price is still mandatory",choose(ai)==nil)
end
do
    local ai,p,r,l=shop()
    p.Position,l.stage,r.kind=Vector(280,280),6,RoomType.ROOM_DEFAULT
    local reward=offer(480,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BUTT_BOMBS,0,2)
    for row=1,7 do
        r:put(7,row,GridEntityType.GRID_SPIKES_ONOFF,0,1)
        local tile=r.grids[7+15*row]
        tile.Timeout=55
        tile.ToSpikes=function(self) return self end
    end
    choose(ai)
    check("Use a timed crossing for a blocked free upgrade",ai.mem.goal and ai.mem.goal.action=="cross")
    p.Position=Vector(360,280)
    check("Resume collecting the reward across the lane",choose(ai)==reward.InitSeed)
end
do
    local ai,p,r,l=shop()
    r.kind,l.stage=RoomType.ROOM_ANGEL,5
    p.active=C.COLLECTIBLE_TAMMYS_HEAD
    local original=Isaac.GetItemConfig
    Isaac.GetItemConfig=function() return {GetCollectible=function()
        return {Type=ItemType.ITEM_ACTIVE,Quality=1,MaxCharges=4}
    end} end
    local book=offer(440,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BIBLE,0)
    book.Wait=45
    check("Approach a delayed Bible before Mom",choose(ai)==book.InitSeed)
    check("State why Bible is useful",ai.mem.ratings[1].reason=="保留首领速杀")
    local b=Build.read(p)
    b.stage=9
    check("After the Heart keep a better active",not R.collectible(
        {sub=C.COLLECTIBLE_BIBLE,price=0},{build=b},p,cfg))
    b.stage=6
    check("Respect manually controlled active slot",not R.collectible(
        {sub=C.COLLECTIBLE_BIBLE,price=0},{build=b},p,{autoActive=false}))
    Isaac.GetItemConfig=original
end
do
    local ai,p=shop()
    local heart=offer(280,K.PICKUP_HEART,H.HEART_SOUL,5)
    local item=offer(520,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_STOP_WATCH,15,3)
    check("Do not spend the main upgrade budget on a close supply",choose(ai)==item.InitSeed)
    p.red=1
    check("Health change immediately reprioritizes survival",choose(ai)==heart.InitSeed)
    local free=offer(200,K.PICKUP_HEART,H.HEART_FULL,0)
    check("Prefer reachable free healing before a sale",choose(ai)==free.InitSeed)
end
do
    local ai,p=shop()
    p.coins=14
    offer(280,K.PICKUP_KEY,KeySubType.KEY_NORMAL,5)
    local item=offer(480,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_HOLY_MANTLE,15,4)
    local coin=offer(160,K.PICKUP_COIN,CoinSubType.COIN_PENNY,0)
    check("Collect the missing coin before buying",choose(ai)==coin.InitSeed)
    p.coins=15
    table.remove(world.entities,3)
    check("Replan shop budget after collecting money",choose(ai)==item.InitSeed)
end
do
    local ai,p=shop()
    local big=offer(240,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BELT,15,4)
    local a=offer(400,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_PENTAGRAM,7,3)
    local b=offer(480,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_STAPLER,7,3)
    check("Buy either of two affordable upgrades over one weaker bundle",choose(ai)~=big.InitSeed and ai.mem.goal)
    a.OptionsPickupIndex,b.OptionsPickupIndex=5,5
    check("Mutually exclusive bargains do not count twice",choose(ai)==big.InitSeed)
end
do
    local ai,p,r,l=shop()
    l.stage,p.keys=6,1
    r.kind=RoomType.ROOM_DEFAULT
    l:add(85,1,RoomType.ROOM_TREASURE)
    local chest=offer(440,K.PICKUP_LOCKEDCHEST,ChestSubType.CHEST_CLOSED,0)
    check("Keep the key for an unvisited treasure room",choose(ai)==nil)
    ai.route.nodes[1].seen=true
    check("Release the key after the final treasure room",choose(ai)==chest.InitSeed)
end
do
    local ai,p,r,l=shop()
    r.kind=RoomType.ROOM_TREASURE
    local item=offer(440,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_IPECAC,0,4)
    p.red=1
    check("Low health can reject even high quality self damage",choose(ai)==nil)
    p.items[C.COLLECTIBLE_PYROMANIAC]=true
    check("Reassess after obtaining immunity",choose(ai)==item.InitSeed)
    p.items={[C.COLLECTIBLE_THE_WIZ]=true,[C.COLLECTIBLE_TRACTOR_BEAM]=true}
    check("Converged shots use a straight aiming axis",not Build.read(p).wiz)
    local b=Build.read(p)
    b.stage=1
    local early=Items.rate(C.COLLECTIBLE_STEAM_SALE,b,p,cfg,{Quality=3})
    b.stage=7
    check("Early and late economy value differ",early>Items.rate(C.COLLECTIBLE_STEAM_SALE,b,p,cfg,{Quality=3}))
end
do
    local ai,p,r=shop()
    p.char,p.red,p.maxRed=PlayerType.PLAYER_KEEPER,2,6
    r.clear=false
    world.entities={fakeEntity(E.ENTITY_GAPER,500,280)}
    offer(220,K.PICKUP_COIN,CoinSubType.COIN_PENNY,0)
    check("Keeper recovers with a coin under fire",ai:tick(Game(),p).action=="heal")
    local s={stage=3,build=Build.read(p)}
    check("Keeper does not buy a red heart",not R.pickup({variant=K.PICKUP_HEART,sub=1,price=3},s,p,cfg))
end
-- The unwanted choice is displaced toward the walking lane. It is legal
-- to cross the neighbouring tile but touching the wrong pedestal loses both.
for _,speed in ipairs({0.75,1,1.45,2}) do
    local ai,p,r=shop()
    r.kind=RoomType.ROOM_TREASURE
    p.MoveSpeed,p.Position=speed,Vector(120,280)
    local low=offer(305,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BELT,0,1)
    local high=offer(480,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_SACRED_HEART,0,4)
    low.OptionsPickupIndex,high.OptionsPickupIndex=1,1
    low.Position.Y=257
    local reached,wrong=false,false
    for i=1,150 do
        world.time=world.time+1
        local c=ai:tick(Game(),p)
        local mx,my=c.mx or 0,c.my or 0
        local v=p.Velocity
        local scale=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local nextV=Vector(v.X*0.62+mx*scale,v.Y*0.62+my*scale)
        local x=p.Position.X+1.456*v.X+0.544*nextV.X
        local y=p.Position.Y+1.456*v.Y+0.544*nextV.Y
        p.Position,p.Velocity=Vector(x,y),nextV
        if (x-305)^2+(y-257)^2<25^2 then wrong=true break end
        if (x-480)^2+(y-280)^2<25^2 then reached=true break end
    end
    check("Approach the right off-centre choice at speed "..speed,reached and not wrong)
end
