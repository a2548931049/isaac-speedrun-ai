local Build=include("speedrun_ai.build")
local Items=include("speedrun_ai.items")
local C=CollectibleType
local p=fakePlayer()
local base=Build.read(p)
p.items[C.COLLECTIBLE_20_20],p.Damage=true,2.8
local pair=Build.read(p)
check("Parallel tears do not require a short spread distance",
    pair.multi and pair.parallel and pair.shots==2 and not pair.spread and pair.ideal==base.ideal)
check("Damage reduction on each tear is already in the engine stat",
    Items.output(pair)>Items.output(base) and Items.output(pair)<2*Items.output(base))
p.items[C.COLLECTIBLE_TRACTOR_BEAM]=true
local combined=Build.read(p)
check("Converged volley increases expected hits",Items.output(combined)>Items.output(pair))
p.weapon=WeaponType.WEAPON_KNIFE
check("Do not apply normal double tear damage to an override",Build.read(p).shots==1)
local last
for _,stage in ipairs({5,6,7,8,10}) do
    local gain=Items.estimate(C.COLLECTIBLE_STEVEN,base,stage,0,40,0).net
    check("Fixed final goal has no increase on stage "..stage,not last or gain<last)
    last=gain
end
local choice=dofile(TEST_ROOT.."/bench/choice.lua")
local saved=world.quality
for _,seed in ipairs({1,5,7,8,10,11,12,38,79,83,95}) do
    local r=choice(seed)
    check("Closed-loop choice #"..seed.." got "..r.taken,r.clear)
end
local coast=dofile(TEST_ROOT.."/bench/coast.lua")
for _,seed in ipairs({1,2,3,4,17,22,38,56,63,64}) do
    local r=coast(seed)
    check("Clear-room inertia #"..seed.." got "..r.taken,r.clear and not r.timeout)
end
world.quality=saved

-- Venus can charm a vulnerable enemy without making it friendly or
-- opening the doors. A genuine ally and player-owned creep stay ignored.
do
    local Sense=include("speedrun_ai.sense")
    local E,F=EntityType,EntityFlag
    local r,p,l=fakeRoom(),fakePlayer(),fakeLevel()
    r.clear,p.items[C.COLLECTIBLE_VENUS]=false,true
    world.p,world.level,world.room=p,l,r
    local b=fakeEntity(E.ENTITY_BRAIN,420,280)
    local pool=fakeEntity(E.ENTITY_EFFECT,324,280)
    pool.Variant,pool.SpawnerEntity,pool.SpawnerType=EffectVariant.CREEP_RED,b,b.Type
    pool.Scale,pool.ToEffect=1,function(self) return self end
    world.entities={b,pool}
    local function see(ally,block)
        b.HasEntityFlags=function(_,flag) return flag==F.FLAG_CHARM or (ally and flag==F.FLAG_FRIENDLY) end
        b.CanShutDoors=function() return block end
        return Sense.read(Game(),r,p,Build.read(p),{})
    end
    local s=see(false,true)
    check("Charmed Brain is still a target",s.fight and #s.foes==1)
    check("Do not stand in its red creep",#s.avoid==1 and s.urgent)
    local ally=see(true,true)
    check("Friendly overrides charm",#ally.hazards==0 and #ally.foes==0)
    check("Ignore non-blocking charm",#see(false,false).foes==0)
    pool.SpawnerType=E.ENTITY_PLAYER
    check("Player-owned creep remains friendly",#see(false,true).avoid==0)
    local charm=dofile(TEST_ROOT.."/bench/charm.lua")
    for _,seed in ipairs({1,12,15,21,35,48}) do
        local result=charm(seed)
        check("Evade and aim during charm #"..seed,result.clear and result.damage==0)
    end
end
