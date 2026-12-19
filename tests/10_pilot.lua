local C,T,W,RT,G,K,H,M,A = CollectibleType,TearFlags,WeaponType,RoomType,GridEntityType,PickupVariant,InputHook,ModCallbacks,ButtonAction
local Build,Arena,Aim,Motion = include("speedrun_ai.build"),include("speedrun_ai.arena"),include("speedrun_ai.aim"),include("speedrun_ai.motion")
local Items,R = include("speedrun_ai.items"),include("speedrun_ai.resources")
local Route,Pilot = include("speedrun_ai.route"),include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local function advance(pilot)
    world.time=world.time+1
    world.room.frame=world.room.frame+1
    return pilot:tick(Game(),world.p)
end
local function reset()
    world.p,world.level,world.room,world.entities = fakePlayer(),fakeLevel(),fakeRoom(),{}
    return world.p,world.level,world.room
end

do
    local p=reset()
    local base=Build.read(p)
    check("Isaac tears",base.kind=="tears" and base.charge==0 and not base.risky)
    p.TearFlags=T.TEAR_HOMING | T.TEAR_SPECTRAL | T.TEAR_PIERCING
    local b=Build.read(p)
    check("BitSet128 flag combination",b.homing and b.spectral and b.pierce)
    p.TearFlags=T.TEAR_NORMAL
    p.weapon=W.WEAPON_BRIMSTONE
    p.MaxFireDelay=30
    local brim=Build.read(p)
    check("Effective beam charges",brim.charge>=31 and brim.spectral and brim.pierce)
    p.char=PlayerType.PLAYER_AZAZEL
    check("Short beam range",Build.read(p).range<brim.range)
    p.items[C.COLLECTIBLE_SOY_MILK]=true
    check("Rapid fire interaction",Build.read(p).charge==0)
    p.items={}
    p.char=PlayerType.PLAYER_ISAAC
    p.weapon=W.WEAPON_BOMBS
    local risk=Build.read(p)
    check("Respect blast distance",risk.risky and risk.near>base.near)
    p.items[C.COLLECTIBLE_HOST_HAT]=true
    local safe=Build.read(p)
    check("Blast immunity overrides distance",not safe.risky and safe.near<risk.near)
    local info = {Quality=2}
    check("Immunity changes explosives value",Items.rate(C.COLLECTIBLE_IPECAC,safe,p,cfg,info)>Items.rate(C.COLLECTIBLE_IPECAC,base,p,cfg,info))
    p.items={}
    p.weapon=W.WEAPON_TEARS
    p.items[C.COLLECTIBLE_INNER_EYE]=true
    check("Tractor Beam spread synergy",Items.rate(C.COLLECTIBLE_TRACTOR_BEAM,Build.read(p),p,cfg,info)>Items.rate(C.COLLECTIBLE_TRACTOR_BEAM,base,p,cfg,info))
    check("Insufficient coins",Items.price(15,p,base,cfg)==nil)
    p.coins=15
    check("Affordable purchase",Items.price(15,p,base,cfg)>50)
    local originalDeals=cfg.allowDevilDeals
    cfg.allowDevilDeals=true
    check("Devil deal low safety reserve",Items.price(-1,p,base,cfg)==nil)
    p.soul=4
    check("Devil deal affordable",Items.price(-1,p,base,cfg)>60)
    check("Spike price is skipped",Items.price(PickupPrice.PRICE_SPIKES,p,base,cfg)==nil)
    cfg.allowDevilDeals=originalDeals
    local s={build=base,blind=true}
    check("Blind items are not inspected",R.collectible({sub=4,price=0},s,p,cfg)==nil)
    p.active=C.COLLECTIBLE_BIBLE
    p.charge=3
    s.fight,s.foes,s.boss,s.bibleTarget=true,{},true,false
    check("No Bible on another boss",R.use(s,p,cfg)==nil)
    s.bibleTarget=true
    check("Use Bible on Mom",R.use(s,p,cfg)=="item")
    p.charge=2
    check("Must have full charge",R.use(s,p,cfg)==nil)
end

do
    local p,l,r=reset()
    for row=1,6 do r:put(8,row,G.GRID_ROCK,3) end
    r:put(4,4,G.GRID_PIT,1)
    r:put(5,4,G.GRID_SPIKES,0)
    local ground,fly=Arena.new(r,false),Arena.new(r,true)
    check("Index includes offsets",ground:index(320,280)==67)
    check("Pit blocks walking",not ground:free(200,280,10) and fly:free(200,280,10))
    check("Spikes block walking",not ground:free(240,280,10) and fly:free(240,280,10))
    check("Radius protects corners",not ground:free(333,280,10))
    check("Spectral and regular line",not ground:line(320,280,480,280,false) and ground:line(320,280,480,280,true))
    check("Flying does not pass a wall",not fly:free(40,280,10))
    local tree=ground:flood(320,280,{})
    local dst=ground:index(440,280)
    check("Walk around wall",tree.dist[dst] and tree.dist[dst]>3)
    local x,y=ground:waypoint(tree,{x=320,y=280,r=10},dst)
    check("Path smoothing preserves wall",x<=330 and y>280)
    local restricted=ground:flood(320,280,{[ground:index(360,400)]=1000})
    check("Price and choice protection",not restricted.dist[dst])
    local route=Route.new(l)
    route:enter(l)
    check("No phantom door",#route:choices(r,p,{p={x=320,y=280},build=Build.read(p),time=1,stage=1},cfg)==0)
end

do
    local p,l,r=reset()
    l:add(85,1,RT.ROOM_DEFAULT) l:add(86,2,RT.ROOM_BOSS)
    l:add(71,3,RT.ROOM_TREASURE) l:add(72,3,RT.ROOM_TREASURE)
    r:door(2,85,RT.ROOM_DEFAULT,false) r:door(1,71,RT.ROOM_TREASURE,true)
    local s={p={x=320,y=280},stage=2,build=Build.read(p),time=1,clear=true}
    local route=Route.new(l) route:enter(l)
    check("Fold large room",route.cells[71]==route.cells[72])
    local choice=route:choices(r,p,s,cfg)[1]
    check("Skip locked door without key",choice.dest==1 and choice.action=="boss" and choice.depth==2)
    p.keys=1
    choice=route:choices(r,p,s,cfg)[1]
    check("Visit treasure when key found",choice.dest==3 and choice.action=="treasure")
    route:fail(choice.key,s.time)
    check("Recover after failed door",route:choices(r,p,s,cfg)[1].dest==1)
end

do
    local p,l,r=reset()
    local pilot=Pilot.new(cfg)
    r.clear=false
    local f=fakeEntity(EntityType.ENTITY_GAPER,500,280)
    local ally=fakeEntity(EntityType.ENTITY_GAPER,320,305)
    ally.HasEntityFlags=function(_,flag) return flag==EntityFlag.FLAG_FRIENDLY end
    local bullet=fakeEntity(EntityType.ENTITY_PROJECTILE,230,280)
    bullet.Velocity=Vector(10,0)
    world.entities={f,ally,bullet}
    local c=advance(pilot)
    check("Ignore friendly enemies",#pilot.frame.foes==1 and c.target.id==f.InitSeed)
    check("Aim on right axis",c.sx==1 and c.sy==0)
    check("Dodge incoming shot",math.abs(c.my)>0.1)
    check("Between-frame projectile collision",Motion.separation({x=-80,y=0,vx=100,vy=0,hazard="shot"},0,0,0,0,0,2)<0.01)
    check("Laser segment distance",Motion.separation({x=0,y=0,dx=100,dy=0,vx=0,vy=0,hazard="beam",len2=10000,turn=0},50,4,50,4,0,1)==16)
    check("Laser sweep between samples",Motion.separation({x=0,y=0,dx=100,dy=0,vx=0,vy=0,hazard="beam",len2=10000,turn=0},50,4,50,-4,0,1)==0)
    check("Ring is hollow",Motion.separation({x=0,y=0,vx=0,vy=0,hazard="ring",radius=60},0,0,0,0,0,1)==3600)
    f.IsInvincible=function() return true end
    check("No tears into invulnerable target",advance(pilot).sx==0)
    f.IsInvincible=function() return false end
    p.weapon=W.WEAPON_BRIMSTONE
    p.MaxFireDelay=27
    world.entities={f}
    pilot:resetRoom()
    local held,release=0,false
    for i=1,35 do
        c=advance(pilot)
        if c.sx==1 then held=held+1 elseif held>0 then release=true end
    end
    check("Charge then release",held>=28 and release)
    p.weapon=W.WEAPON_BOMBS
    p.MaxFireDelay=35
    f.Position=Vector(376,280)
    c=advance(pilot)
    check("Block self explosion",c.sx==0 and c.sy==0)
end

do
    local p,l,r=reset()
    local pilot=Pilot.new(cfg)
    r.kind=RT.ROOM_TREASURE
    local low,high=fakeEntity(5,240,280),fakeEntity(5,440,280)
    low.Variant,high.Variant=K.PICKUP_COLLECTIBLE,K.PICKUP_COLLECTIBLE
    low.SubType,high.SubType=C.COLLECTIBLE_SAD_ONION,C.COLLECTIBLE_SACRED_HEART
    world.quality[low.SubType],world.quality[high.SubType]=2,4
    low.OptionsPickupIndex,high.OptionsPickupIndex=1,1
    world.entities={low,high}
    local c
    for i=1,8 do c=advance(pilot) end
    check("Choices prefer higher synergy",c.action=="itemPickup" and c.mx>0 and pilot.mem.goal.entity==high.InitSeed)
    world.entities={}
    r.kind=RT.ROOM_BOSS
    r:put(7,2,G.GRID_TRAPDOOR,0)
    pilot:resetRoom()
    for i=1,55 do c=advance(pilot) end
    check("Take open trapdoor",c.action=="descend" and c.my<0)
    world.entities={fakeEntity(5,450,280)}
    world.entities[1].Variant=K.PICKUP_BIGCHEST
    for i=1,5 do c=advance(pilot) end
    check("Fast route prefers ending",c.action=="finish" and c.mx>0)
end

do
    local p,l,r=reset()
    r.clear=false
    world.entities={fakeEntity(EntityType.ENTITY_GAPER,500,280)}
    dofile(MOD_ROOT.."/main.lua")
    local render,update,input=callbacks[M.MC_POST_RENDER],callbacks[M.MC_POST_UPDATE],callbacks[M.MC_INPUT_ACTION]
    callbacks[M.MC_POST_GAME_STARTED](nil,false)
    update()
    check("Disabled means pass through",input(nil,p,2,A.ACTION_RIGHT)==nil)
    world.down=Keyboard.KEY_F7
    render() render() update()
    check("Pressed returns boolean",input(nil,p,H.IS_ACTION_PRESSED,A.ACTION_SHOOTRIGHT)==true)
    check("Value returns number",input(nil,p,H.GET_ACTION_VALUE,A.ACTION_SHOOTRIGHT)==1)
    check("Trigger rising edge",input(nil,p,H.IS_ACTION_TRIGGERED,A.ACTION_SHOOTRIGHT)==true)
    check("Repeated polls identical",input(nil,p,H.IS_ACTION_TRIGGERED,A.ACTION_SHOOTRIGHT)==true)
    update()
    check("No held repeat",input(nil,p,H.IS_ACTION_TRIGGERED,A.ACTION_SHOOTRIGHT)==false)
    check("No hijack of menu or other player",input(nil,p,2,A.ACTION_PAUSE)==nil and input(nil,fakePlayer(),2,0)==nil and input(nil,nil,2,0)==nil)
    world.paused=true
    check("Paused bypass",input(nil,p,2,A.ACTION_SHOOTRIGHT)==nil)
    world.paused=false
    world.down=nil render()
    world.tap=Keyboard.KEY_F8 render()
    check("Short tap releases immediately",input(nil,p,2,A.ACTION_SHOOTRIGHT)==nil)
    world.tap=nil render() world.tap=Keyboard.KEY_F8 render() update()
    callbacks[M.MC_POST_NEW_ROOM]()
    check("No stale room input",input(nil,p,2,A.ACTION_SHOOTRIGHT)==nil)
    update()
    check("Control resumes after entry",input(nil,p,2,A.ACTION_SHOOTRIGHT)==1)
    p.AreControlsEnabled=function() error("test error") end
    update()
    check("Fail open on update error",input(nil,p,2,A.ACTION_SHOOTRIGHT)==nil and world.log:find("test error"))
end
print(("Passed %d offline assertions."):format(testCount()))
