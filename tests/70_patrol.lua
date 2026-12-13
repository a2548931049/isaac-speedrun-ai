local crossing=dofile(TEST_ROOT.."/bench/patrol.lua")
for _,case in ipairs({
    {0.65,30,false},{0.65,35,true},{1,15,false},{1,20,true},
    {1.3,0,false},{1.3,15,true},{2,25,false},{2,25,true},
}) do
    local speed,phase,reverse=table.unpack(case)
    local ticks,distance=crossing(speed,phase,reverse)
    check(("Moving blocks speed %.2f phase %d reverse %s distance %.1f"):format(
        speed,phase,tostring(reverse),distance),ticks>0 and distance>=26)
end

-- Paired observations from 1.1073 separated by 22 logic ticks. The third
-- and fourth examples start immediately after a turn rather than on a line.
local Patrol=include("speedrun_ai.patrol")
local Arena=include("speedrun_ai.arena")
local a=Arena.new(world.room,false)
for i,row in ipairs({
    {520,168.7,0,-7.5,641.4,173.7},
    {715.8,240,4.5,0,656.2,320},
    {518,392.2,0.1,-4.8,444.3,320},
    {642,167.8,-0.1,4.8,715.7,240},
}) do
    local h={id=1,x=row[1],y=row[2],vx=row[3],vy=row[4]}
    local s={p={x=320,y=680},patrols={h},build={moveSpeed=8.7}}
    Patrol.prepare(s,a,{}, {})
    check("Predict actual moving block after corner "..i,
        (h.pathX[22]-row[5])^2+(h.pathY[22]-row[6])^2<4^2)
end
