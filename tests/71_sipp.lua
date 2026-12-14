local Sipp=include("speedrun_ai.sipp")
local Patrol=include("speedrun_ai.patrol")
local Arena=include("speedrun_ai.arena")
local a=Arena.new(fakeRoom(),false)
local function corridor(i) return i>=62 and i<=65 end
-- The middle cell is open briefly, then blocked. Only arriving in its
-- second interval permits the final move. Crossing in the first window and
-- waiting there would be unsafe.
local function occupied(i,t)
    return i==63 and t>=3 and t<=5 or i==64 and t<8
end
local function free(i,j,t,u)
    return not occupied(i,t) and not occupied(j,u)
end
local route=Sipp.find(a,62,65,12,2,corridor,free)
check("Keep distinct arrivals on either side of an occupied interval",
    route and route[2].depart==4 and route[2].arrival==6 and route[4].arrival==10)
check("Reject routes outside the prediction horizon",not Sipp.find(a,62,65,9,2,corridor,free))
check("Do not escape backwards from an unsafe starting tick",
    not Sipp.find(a,62,65,15,2,corridor,function(i,j,t) return i~=62 or t>0 end))
local function swap(i,j,t,u) return i==j or t>0 end
route=Sipp.find(a,62,63,8,2,corridor,swap)
check("An edge conflict can delay an otherwise free destination",route and route[2].depart==1)
-- Both integer endpoints are free but no continuous wait is possible.
check("Split safe intervals on a swept wait conflict",
    not Sipp.find(a,62,63,8,2,corridor,function(i,j,t,u) return t==u or t>0 end))

-- Independent exhaustive time expansion in a 4 x 3 room. Randomize both
-- cell occupancy and directed edge closures, including reversals.
local function inside(i)
    return i%15>=2 and i%15<=5 and i//15>=3 and i//15<=5
end
local function exact(deadline,stride,clear)
    local arrivals={}
    for t=0,deadline do arrivals[t]={} end
    if clear(47,47,0,0) then arrivals[0][47]=true end
    for t=0,deadline do
        for i in pairs(arrivals[t]) do
            if i==80 then return t end
            if t<deadline and clear(i,i,t,t+1) then arrivals[t+1][i]=true end
            if t+stride<=deadline then
                for _,step in ipairs(a.dirs) do
                    local j=i+step
                    if inside(j) and clear(i,j,t,t+stride) then arrivals[t+stride][j]=true end
                end
            end
        end
    end
end
local solved=0
for seed=1,120 do
    local function open(i,t)
        return i==47 or i==80 or ((seed*3181+i*101+t*53)^2%1031)>270
    end
    local function clear(i,j,t,u)
        return open(i,t) and open(j,u) and (t==u or ((i*101+j*333+t*163+seed*283)^2%809)>120)
    end
    local stride=1+seed%3
    local answer=exact(16,stride,clear)
    local path=Sipp.find(a,47,80,16,stride,inside,clear)
    assert(answer==(path and path[#path].arrival),"SIPP arrival mismatch #"..seed)
    if path then
        solved=solved+1
        for n=2,#path do
            local x,y=path[n-1],path[n]
            for t=x.arrival,y.depart-1 do assert(clear(x.i,x.i,t,t+1)) end
            assert(clear(x.i,y.i,y.depart,y.arrival))
        end
    end
end
check("120 time expansions include feasible and impossible routes",solved>0 and solved<120)

local h={x=160,y=280,r=16,pathX={},pathY={}}
for t=1,32 do h.pathX[t],h.pathY[t]=160,280+math.max(0,t-5)*8 end
local s={p={x=120,y=280,r=10},patrols={h},build={moveSpeed=8.7}}
local tree=a:flood(120,280,{})
local guide=Patrol.guide(s,a,{},tree,62,64)
check("A moving block makes the live guide wait or take a side path",
    guide and guide.arrival>10 and (guide.wait>0 or guide.y~=280))
