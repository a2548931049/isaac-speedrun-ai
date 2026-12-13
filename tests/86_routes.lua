-- Fast regression sentinels. The complete phase sweep lives in audit --suite cycle.
local spikes=dofile(TEST_ROOT.."/bench/spikes.lua")
for _,speed in ipairs({0.65,1,1.3,2}) do
    local ticks,contact,turns=spikes(speed,0,false,true)
    check("Safe alternative lane on the return trip at "..speed,
        ticks>0 and ticks<=300 and not contact and turns==0)
end

local budget=dofile(TEST_ROOT.."/bench/budget.lua")
for seed=1,24 do
    local r=budget(seed)
    check("Extra keys must not block the one-rock route #"..seed,
        r.clear and r.keysSpent<=r.variant and (r.variant==2 or r.keysSpent==0 and r.bombsSpent==1))
end

-- Both paths reach a common corridor before a mandatory lock. The cheapest
-- arrival already used a key. Preserve the alternative that saved it.
local Arena=include("speedrun_ai.arena")
local room,pass=fakeRoom(),{}
for _,col in ipairs({5,10}) do
    for row=1,7 do room:put(col,row,GridEntityType.GRID_PIT,GridCollisionClass.COLLISION_PIT) end
    room:put(col,4,GridEntityType.GRID_LOCK,GridCollisionClass.COLLISION_SOLID)
    pass[col+60]={kind="unlock",cost=8}
end
room:put(5,2,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
pass[35]={kind="bomb",cost=21}
local a=Arena.new(room,false)
local first,stand,k,b=a:affordable(62,72,{},pass,1,1)
check("Keep a key across the merge",first==pass[35] and stand.i==34 and k==1 and b==1)
check("Stop when neither branch is affordable",not a:affordable(62,72,{},pass,1,0))
