local R=RoomType
local doorTest=dofile(TEST_ROOT.."/bench/entrance.lua")
local spikes=dofile(TEST_ROOT.."/bench/spikes.lua")
for _,speed in ipairs({0.65,1,1.3,2}) do
    for start=0,119,10 do
        local t,damage,returns=spikes(speed,start)
        check(("Staggered lanes speed %.2f offset %d"):format(speed,start),t>0 and not damage and returns==0)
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
