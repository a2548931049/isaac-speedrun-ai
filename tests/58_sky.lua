local Sense,Build=include("speedrun_ai.sense"),include("speedrun_ai.build")
local E=EntityType
local p=fakePlayer()
world.p,world.level,world.room=p,fakeLevel(),fakeRoom()
local z=fakeEntity(E.ENTITY_EFFECT,320,280)
z.Variant=EffectVariant.CRACK_THE_SKY
world.entities={z}
local function see(source,enabled)
    z.SpawnerType=source
    return Sense.read(Game(),world.room,p,Build.read(p),{attackWindows=enabled,logDecisions=true})
end
for sub=0,2 do
    z.SubType=sub
    local s=see(E.ENTITY_ISAAC,true)
    check("Hostile sky strike "..sub,#s.hazards==1 and s.urgent and s.sky[1].hostile)
    check("Ignore friendly sky strike "..sub,#see(E.ENTITY_PLAYER,true).hazards==0)
end
check("Do not dodge a familiar proc",#see(E.ENTITY_FAMILIAR,true).hazards==0)
local unknown=see(0,true)
check("Record unclassified strikes without guessing an owner",#unknown.hazards==0 and not unknown.sky[1].hostile)
check("Keep attack-window switch",#see(E.ENTITY_ISAAC,false).hazards==0)
z.Parent=fakeEntity(E.ENTITY_PLAYER,0,0)
check("Player parent wins over ambiguous source",#see(E.ENTITY_ISAAC,true).hazards==0)
z.Parent=nil
z.Variant=EffectVariant.HEAVEN_LIGHT_DOOR
check("Keep the exit distinct",see(0,true).light~=nil)
local sky=dofile(TEST_ROOT.."/bench/sky.lua")
for _,n in ipairs({5,12,13,24,37,48}) do
    check("Leave the warned footprint #"..n,sky(n).damage==0)
end
