-- Grid TNT can detonate adjacent barrels including ones across a walkway.
-- Use a connected component of potential secondary blasts when evaluating
-- a firing square or the destination of a retreat.
local Blast={}
local G=GridEntityType
local min,max,abs,sqrt=math.min,math.max,math.abs,math.sqrt

function Blast.chain(s,a,origin,radius)
    local sources={}
    for _,c in ipairs(a.obstacles) do
        if c.kind==G.GRID_TNT or c.kind==G.GRID_ROCK_BOMB then sources[#sources+1]=c end
    end
    for _,h in ipairs(s.tnt) do sources[#sources+1]=h end
    local result,seen,head={origin},{[origin]=true},1
    while head<=#result do
        local at=result[head]
        local reach=head==1 and (radius or 101) or 101
        for _,other in ipairs(sources) do
            if not seen[other] and (at.x-other.x)^2+(at.y-other.y)^2<=reach^2 then
                result[#result+1],seen[other]=other,true
            end
        end
        head=head+1
    end
    return result
end

function Blast.clear(chain,x,y,minimum)
    for _,h in ipairs(chain) do
        if (h.x-x)^2+(h.y-y)^2<minimum^2 then return false end
    end
    return true
end

-- In a narrow gallery neither firing lane is a safe place to wait.
-- Look for a nearby gap between blast radii, including the space between
-- a tile centre and the edge of a wall. Check travel time before firing.
local function refuges(a,tree,chain,p)
    local result={}
    local offset=max(0,min(9,19-p.r))
    for i in pairs(tree.dist) do
        local c=a.cells[i]
        if not c.trap and not c.spikes and not tree.cost[i] and Blast.clear(chain,c.x,c.y,78) then
            for n=0,4 do
                local x=c.x+(n==1 and offset or n==2 and -offset or 0)
                local y=c.y+(n==3 and offset or n==4 and -offset or 0)
                if a:free(x,y,p.r) and Blast.clear(chain,x,y,82+p.r) then
                    result[#result+1]={i=i,x=x,y=y}
                end
            end
        end
    end
    return result
end

-- If a short or unusual attack cannot trigger the chain from a distance,
-- a standard room bomb offers a longer retreat window. Reserve enough
-- time to brake and demand a direct, unobstructed route out.
function Blast.fallback(s,a,tree,first)
    local chain=Blast.chain(s,a,first)
    local exits=refuges(a,tree,chain,s.p)
    local best,choice=math.huge,nil
    for _,c in ipairs(chain) do
        if c.kind==G.GRID_TNT then
            for _,dir in ipairs(a.dirs) do
                local i=c.i+dir
                local cell,d=a.cells[i],tree.dist[i]
                if d and not cell.trap and not cell.spikes and not tree.cost[i]
                    and abs(cell.x-c.x)+abs(cell.y-c.y)==40 then
                    for _,exit in ipairs(exits) do
                        local travel=sqrt((cell.x-exit.x)^2+(cell.y-exit.y)^2)
                        local score=40*d+travel
                        if score<best and travel>=123 and travel<30*s.build.moveSpeed
                            and a:walkable(cell.x,cell.y,exit.x,exit.y,s.p.r,tree.cost) then
                            best,choice=score,{stand=cell,barrel=c,chain=chain,exit=exit}
                        end
                    end
                end
            end
        end
    end
    return choice
end

-- Only aim at an intact, stationary barrel. Another member of the same
-- component can be visible even when the one on the path is boxed in.
function Blast.firingSquare(s,a,tree,m,first,previous)
    local b,p=s.build,s.p
    if b.risky or b.melee or b.remote or b.wiz or b.range<132 then return nil end
    local chain=Blast.chain(s,a,first)
    local best,choice=math.huge,nil
    local steps=min(9,math.floor((b.range+18)/40))
    local exits
    for _,c in ipairs(chain) do
        if c.kind==G.GRID_TNT and (not previous or previous.barrel==c.i)
            and (m.ignore["tnt:"..c.i] or 0)<=s.time then
            for _,dir in ipairs(a.dirs) do
                for n=3,steps do
                    local i=c.i+n*dir
                    local cell,d=a.cells[i],tree.dist[i]
                    if cell and d and not cell.trap and not cell.spikes and not tree.cost[i]
                        and (not previous or (previous.x==cell.x and previous.y==cell.y))
                        and abs(cell.x-c.x)+abs(cell.y-c.y)==40*n then
                        local score=40*d+6*n+0.25*(abs(cell.x-p.x)+abs(cell.y-p.y))
                        local x,y=(cell.x-c.x)/(40*n),(cell.y-c.y)/(40*n)
                        if score<best and a:line(cell.x,cell.y,c.x+22*x,c.y+22*y,false) then
                            if Blast.clear(chain,cell.x,cell.y,112) then
                                best,choice=score,{stand=cell,barrel=c,chain=chain}
                            elseif b.kind=="tears" and b.charge==0 and not b.spread then
                                exits=exits or refuges(a,tree,chain,p)
                                local flight=(40*n-20)/b.shotSpeed
                                for _,exit in ipairs(exits) do
                                    local travel=sqrt((cell.x-exit.x)^2+(cell.y-exit.y)^2)
                                    local slack=flight-travel/b.moveSpeed-5
                                    local penalty=score+600+travel*1.5-slack*4
                                    if slack>0 and penalty<best and a:walkable(cell.x,cell.y,exit.x,exit.y,p.r,tree.cost) then
                                        best,choice=penalty,{stand=cell,barrel=c,chain=chain,exit=exit,flight=flight}
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return choice
end

return Blast
