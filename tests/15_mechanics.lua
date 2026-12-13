local C,RT,E,K=CollectibleType,RoomType,EntityType,PickupVariant
local cfg=include("speedrun_ai.config")
local Pilot=include("speedrun_ai.pilot")
local Build=include("speedrun_ai.build")
local Resources=include("speedrun_ai.resources")
local Items=include("speedrun_ai.items")
local function init()
    world.p,world.level,world.room,world.entities=fakePlayer(),fakeLevel(),fakeRoom(),{}
    return Pilot.new(cfg),world.p,world.room,world.level
end
local function run(ai,ticks)
    local c
    for i=1,ticks or 1 do
        world.time=world.time+1
        world.room.frame=world.room.frame+1
        c=ai:tick(Game(),world.p)
    end
    return c
end
local function pickup(v,sub,x,y,price)
    local result=fakeEntity(E.ENTITY_PICKUP,x,y)
    result.Variant,result.SubType,result.Price=v,sub,price or 0
    world.entities[#world.entities+1]=result
    return result
end

do
    local ai,p,r=init()
    r.kind=RT.ROOM_BOSS
    r:put(7,2,GridEntityType.GRID_TRAPDOOR,0)
    local prize=pickup(K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_CRICKETS_HEAD,320,360)
    prize.Wait=20
    local c=run(ai,20)
    check("New boss drop beats trapdoor",c.action=="itemPickup" and c.my>0)
    local config=Isaac.GetItemConfig():GetCollectible(C.COLLECTIBLE_BOX)
    config.Quality=0
    check("Low-quality Box still gives resources",Items.rate(C.COLLECTIBLE_BOX,ai.build,p,cfg,config)>25)
end
do
    local ai,p,r=init()
    r.kind=RT.ROOM_SHOP
    p.coins,p.red=15,2
    world.quality[C.COLLECTIBLE_HUMBLEING_BUNDLE]=3
    pickup(K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_HUMBLEING_BUNDLE,400,280,15)
    local heart=pickup(K.PICKUP_HEART,HeartSubType.HEART_SOUL,240,280,5)
    local c=run(ai,8)
    check("Low health reserves coins for healing",ai.mem.goal.entity==heart.InitSeed and c.mx<0)
end
do
    local ai,p,r=init()
    r.kind=RT.ROOM_TREASURE
    p.active,p.charge=C.COLLECTIBLE_D6,3
    local id=C.COLLECTIBLE_MY_REFLECTION
    world.quality[id]=1
    pickup(K.PICKUP_COLLECTIBLE,id,400,280)
    local triggered=0
    for i=1,35 do if run(ai).use=="item" then triggered=triggered+1 end end
    check("D6 pulse only once per poor offer",triggered==1)
end
do
    local ai,p,r=init()
    r.clear=false
    p.red=1
    local f=fakeEntity(E.ENTITY_GAPER,500,280)
    world.entities={f}
    pickup(K.PICKUP_HEART,HeartSubType.HEART_FULL,230,280)
    local c=run(ai)
    check("Recover during fight while still shooting",c.action=="heal" and c.mx<0 and c.sx>0)
    world.entities[2].Price=5
    check("Do not buy during combat",run(ai).action~="heal")
end
do
    local ai,p,r=init()
    r.kind=RT.ROOM_TREASURE
    p.Position=Vector(160,280)
    for row=1,7 do r:put(8,row,GridEntityType.GRID_PIT,1) end
    r:put(8,4,GridEntityType.GRID_ROCK,3)
    pickup(K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_SACRED_HEART,480,280)
    world.quality[C.COLLECTIBLE_SACRED_HEART]=4
    local c=run(ai,8)
    check("Single bomb unlocks reward path",c.action=="bomb" and ai.mem.goal.rock==68 and ai.mem.goal.escape)
    p.bombs=0
    ai:resetRoom()
    check("No phantom bombs",run(ai,8).action~="bomb")
    p.bombs=1
    r:put(8,4,GridEntityType.GRID_PIT,1)
    r:put(4,5,GridEntityType.GRID_ROCK,3)
    ai:resetRoom()
    check("Skip rock disconnected from reward",run(ai,8).action~="bomb")
    p.card=Card.CARD_HANGED_MAN
    ai:resetRoom()
    local flight=run(ai,4)
    check("Use Hanged Man to cross a pit for a good reward",flight.use=="pocket" and flight.action=="flight")
    p.card,p.CanFly=0,true
    check("Refresh navigation after gaining flight",run(ai,12).action=="itemPickup")
end
do
    local ai,p,r,l=init()
    p.keys,p.bombs=1,0
    l:add(85,1,RT.ROOM_BOSS)
    r:door(2,85,RT.ROOM_BOSS,false)
    for row=1,7 do r:put(8,row,GridEntityType.GRID_PIT,1) end
    r:put(8,4,GridEntityType.GRID_LOCK,3)
    local c=run(ai,6)
    check("Unlock a blocking grid square with an available key",c.action=="unlock" and c.mx>0)
    p.keys=0
    ai:resetRoom()
    check("Do not attempt a lock without a key",run(ai,6).action~="unlock")
end
do
    local ai,p,r=init()
    r.clear,r.kind=false,RT.ROOM_BOSS
    local foot=fakeEntity(E.ENTITY_MOM,320,280)
    foot.Variant,foot.EntityCollisionClass=10,0
    foot.IsVulnerableEnemy=function() return false end
    foot.GetSprite=function() return {IsPlaying=function(_,n) return n=="Stomp" end,GetFrame=function() return 5 end} end
    world.entities={foot}
    local c=run(ai)
    check("React before stomp collision",ai.frame.urgent and ai.frame.hazards[1].hazard=="landing" and c.mx^2+c.my^2>0.5)
    check("Stomp bomb requires a retreat path",c.use=="bomb" and ai.frame.withdraw)
    check("One bomb per locked shadow",run(ai).use~="bomb")
    p.items[C.COLLECTIBLE_ROCKET_IN_A_JAR]=true
    ai:resetRoom()
    check("No ordinary timing assumption with rocket bombs",run(ai).use~="bomb")
    p.items={}
    p.active,p.charge=C.COLLECTIBLE_BIBLE,3
    r.frame=30
    ai:resetRoom()
    check("Use a charged Bible before spending bombs",run(ai).use=="item")
    local leaper=fakeEntity(E.ENTITY_LEAPER,500,260)
    leaper.TargetPosition,leaper.EntityCollisionClass=Vector(320,280),0
    leaper.GetSprite=function() return {GetAnimation=function() return "BigJumpDown" end} end
    world.entities={leaper}
    run(ai)
    check("Read landing target for airborne enemy",ai.frame.urgent and ai.frame.hazards[1].x==320)
    local vis=fakeEntity(E.ENTITY_VIS,160,280)
    vis.GetSprite=function() return {GetAnimation=function() return "Attack01Horiz" end,GetFrame=function() return 17 end} end
    vis.ToNPC=function() return {V1=Vector(1,0)} end
    world.entities={vis}
    local response=run(ai)
    check("Leave the Vis firing line in advance",ai.frame.hazards[1].hazard=="beam" and math.abs(response.my)>0.2)
    local hand=fakeEntity(E.ENTITY_MOM,55,280)
    hand.EntityCollisionClass=0
    world.entities={hand}
    p.Position=Vector(118,280)
    run(ai)
    check("Avoid inactive Mom doors",ai.frame.hazards[1].hazard=="hand")
end
do
    local ai,p,r=init()
    r.clear=false
    local f=fakeEntity(E.ENTITY_GAPER,400,280)
    local knife=fakeEntity(E.ENTITY_KNIFE,373,280)
    knife.ToKnife=function(self) return self end
    knife.IsFlying=function() return true end
    world.entities={f,knife}
    p.weapon=WeaponType.WEAPON_KNIFE
    run(ai,30)
    check("No knife charge credit in flight",ai.mem.held==0)
    knife.IsFlying=function() return false end
    run(ai,8)
    check("Resume charging only after return",ai.mem.held==8)
end
do
    local ai,p,r=init()
    r.kind=RT.ROOM_BOSS
    p.items[C.COLLECTIBLE_NEGATIVE]=true
    r:put(7,2,GridEntityType.GRID_TRAPDOOR,0)
    local light=fakeEntity(E.ENTITY_EFFECT,320,360)
    light.Variant=EffectVariant.HEAVEN_LIGHT_DOOR
    world.entities={light}
    check("Fast ending with Negative prefers light",run(ai,50).action=="ascend")
    p.items={[C.COLLECTIBLE_POLAROID]=true}
    ai:resetRoom()
    check("Fast ending with Polaroid prefers trapdoor",run(ai,50).action=="descend")
end
do
    local ai,p,r,l=init()
    l.stage=6
    l:add(85,1,RT.ROOM_BOSS)
    l:add(83,2,RT.ROOM_DEFAULT)
    l:add(82,3,RT.ROOM_DEFAULT)
    l:add(81,4,RT.ROOM_DEFAULT)
    l:add(80,5,RT.ROOM_TREASURE)
    r:door(0,83,RT.ROOM_DEFAULT,false)
    r:door(2,85,RT.ROOM_BOSS,false)
    p.keys=2
    local c=run(ai,7)
    check("Skip long detour on a fast route",c.action=="boss" and c.mx>0)
end
