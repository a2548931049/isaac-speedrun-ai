local R=RoomType
local doorTest=dofile(TEST_ROOT.."/bench/entrance.lua")
local spikes=dofile(TEST_ROOT.."/bench/spikes.lua")
local gate=dofile(TEST_ROOT.."/bench/spike_gate.lua")
local finish=dofile(TEST_ROOT.."/bench/finish.lua")
local curtain=dofile(TEST_ROOT.."/bench/curtain.lua")
-- The same doorway must still yield if a shot is crossing it.
for _,side in ipairs({1,-1}) do
    for _,offset in ipairs({160,255}) do
        local ai=include("speedrun_ai.pilot").new(include("speedrun_ai.config"))
        local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
        world.room,world.level,world.p=r,l,p
        l:add(84+side,1,R.ROOM_BOSS,false)
        r:door(side==1 and 2 or 0,84+side,R.ROOM_BOSS,false)
        p.Position=Vector(320+238*side,280)
        local shot=fakeEntity(EntityType.ENTITY_PROJECTILE,320+offset*side,250)
        shot.Size,shot.Velocity=5,Vector(0,7.5)
        world.time,world.entities=10,{shot}
        local c=ai:tick(Game(),p)
        check("Distinguish nearby and crossing shots at door "..side.."/"..offset,
            c.action=="boss" and ((c.mx or 0)*side>0)==(offset==160))
    end
end
for _,seed in ipairs({1,2,44,63,111,155,181,232}) do
    local result=curtain(seed)
    check("Keep moving through an open door beyond the shots #"..seed,result.clear and result.damage==0)
end
for _,seed in ipairs({1,4,10,16,17,22,27,32}) do
    local result=finish(seed)
    check("Finish without leaving the final room #"..seed,result.clear and not result.timeout)
end
for _,speed in ipairs({0.65,1,1.3,2}) do
    for start=0,119,10 do
        local t,damage,returns=spikes(speed,start)
        check(("Staggered lanes speed %.2f offset %d"):format(speed,start),t>0 and not damage and returns==0)
    end
    for _,back in ipairs({false,true}) do
        for _,shift in ipairs({0,60}) do
            local ok,why=gate(speed,0,back,shift)
            check(("Clear blocked spike lanes %.2f, reverse %s, phase %d: %s"):format(
                speed,tostring(back),shift,tostring(why)),ok)
        end
    end
end

for _,speed in ipairs({0.65,1,1.3,2}) do
    for _,previous in ipairs({R.ROOM_DEVIL,R.ROOM_ANGEL}) do
        local t,step,closest=doorTest(speed,previous,160)
        check("Clear entry guard before stepping onto trapdoor "..speed.."/"..previous,t>0 and step and closest>25^2)
    end
    local t,step=doorTest(speed,nil,200)
    check("F7 over a protected entrance "..speed,t>0 and step)
    local far,unneeded=doorTest(speed,R.ROOM_DEVIL,400)
    check("No unnecessary detour after returning far from the exit "..speed,far>0 and not unneeded)
end
