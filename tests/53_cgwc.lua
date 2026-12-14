-- A few sentinels from the full --suite bosses movement probes.
local simulate=dofile(TEST_ROOT.."/bench/cgwc.lua")
for _,test in ipairs({
    {"gemini",1},{"gemini",47},{"gemini",132},
    {"monstro2",1},{"monstro2",21},{"monstro2",48},
    {"landing",1},{"landing",17},{"landing",36},
}) do
    local row=simulate(test[1],test[2])
    check(("CGWC %s #%d"):format(test[1],test[2]),row.damage==0 and (test[1]=="landing" or row.shots>0))
end

-- The live cooldown fell by two per sampled logic tick. A gap, a new
-- damage event or a one-per-tick simulator must not reuse that rate.
local Danger=include("speedrun_ai.danger")
local cfg=include("speedrun_ai.config")
local mem={}
local s={p={x=320,y=280,r=10,vx=0,vy=0},build={moveSpeed=8.7},hazards={
    {hazard="shot",x=320,y=280,vx=0,vy=0,r=5,id=22,weight=1}}}
local function active(t,inv)
    s.time,s.p.inv=t,inv
    Danger.prepare(s,mem,cfg)
    return #s.steps[4]>0
end
check("Infer live cooldown from consecutive observations",not active(1,24) and active(2,22))
check("A discontinuity resets cooldown prediction",not active(4,20))
check("One-unit cooldown simulator is unchanged",not active(5,19))
check("A newly observed hit restarts the cooldown",active(6,17) and not active(7,60))
local twin=dofile(TEST_ROOT.."/bench/twin.lua")
for _,seed in ipairs({3,17,34,36,75,92}) do
    local r=twin(seed)
    check("Turn safely past the pursuing twin #"..seed,r.damage==0 and r.shots>0)
end

