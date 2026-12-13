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
local function choose(ai)
    for i=1,6 do
        world.time=world.time+1
        ai:tick(Game(),world.p)
    end
    return ai.mem.goal and ai.mem.goal.entity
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
