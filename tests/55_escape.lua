local retreat=dofile(TEST_ROOT.."/bench/retreat.lua")
for _,speed in ipairs({0.65,1,1.35,2}) do
    for _,drift in ipairs({0,30,50,70}) do
        local gap=retreat(speed,drift)
        check(("Retreat from a shifted blast speed %.2f drift %d gap %.1f"):format(speed,drift,gap),gap>100)
    end
end
