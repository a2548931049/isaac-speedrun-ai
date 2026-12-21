-- A room snapshot with 0-based grid indices (including the wall ring).
-- Never keep a game userdata alive across room transitions.
local Arena = {}
Arena.__index = Arena
local G, K = GridEntityType, GridCollisionClass
local abs, min, max, ceil, floor, sqrt = math.abs, math.min, math.max, math.ceil, math.floor, math.sqrt

function Arena.new(room, flying)
    local a = setmetatable({
        size = room:GetGridSize(), width = room:GetGridWidth(), flying = flying,
        cells = {}, exits = {}, rocks = {}, plates = {}, obstacles = {}, spikes = {}, locks = {},
    }, Arena)
    local origin = room:GetGridPosition(0)
    a.x0, a.y0 = origin.X, origin.Y
    for i = 0, a.size - 1 do
        local pos = room:GetGridPosition(i)
        local grid, collision = room:GetGridEntity(i), room:GetGridCollision(i)
        local kind = grid and grid:GetType() or G.GRID_NULL
        local wall = collision == K.COLLISION_WALL or collision == K.COLLISION_WALL_EXCEPT_PLAYER
            or kind == G.GRID_WALL or kind == G.GRID_DOOR or not room:IsPositionInRoom(pos, 0)
        local solid = collision == K.COLLISION_SOLID or collision == K.COLLISION_OBJECT
        local pit = collision == K.COLLISION_PIT
        local timed = kind == G.GRID_SPIKES_ONOFF and not flying
        local spikes = (kind == G.GRID_SPIKES and grid.State ~= 1) or timed or kind == G.GRID_ROCK_SPIKED
        local trap = kind == G.GRID_TRAPDOOR or kind == G.GRID_STAIRS or kind == G.GRID_TELEPORTER
        local plate = kind == G.GRID_PRESSURE_PLATE
        local blocked = wall or (not flying and (solid or pit)) or kind == G.GRID_PILLAR
        if trap or plate then blocked = wall end
        local c = {
            i = i, x = pos.X, y = pos.Y, kind = kind, blocked = blocked,
            shot = solid or wall, wall = wall, trap = trap, spikes = spikes and not flying,
            slow = not flying and kind == G.GRID_SPIDERWEB, plate = plate, timed = timed,
        }
        a.cells[i] = c
        if timed then a.hasTimed = true end
        -- Interior key blocks can use wall collision. Retain that collision
        -- until the engine opens the block, even in a hypothetical route.
        if kind==G.GRID_LOCK and blocked and room:IsPositionInRoom(pos,0) then
            a.locks[#a.locks+1]=c
        end
        if not wall then
            if solid and (kind==G.GRID_TNT or kind==G.GRID_ROCK_BOMB) then a.hasTnt=true end
            if c.spikes then a.spikes[#a.spikes+1] = c end
            if kind == G.GRID_TRAPDOOR then a.exits[#a.exits + 1] = c end
            if plate and grid.State ~= 3 then a.plates[#a.plates + 1] = c end
            if plate and grid.State==3 then a.pressedPlate=true end
            if solid and (kind == G.GRID_ROCKT or kind == G.GRID_ROCK_SS) then
                a.rocks[#a.rocks + 1] = c
            end
            if solid and (kind == G.GRID_POOP or kind == G.GRID_TNT or kind == G.GRID_ROCK
                or kind == G.GRID_ROCKT or kind == G.GRID_ROCK_ALT or kind == G.GRID_ROCK_BOMB
                or kind == G.GRID_ROCK_SS or kind == G.GRID_ROCK_GOLD or kind == G.GRID_ROCK_ALT2) then
                a.obstacles[#a.obstacles + 1] = c
            end
        end
    end
    a.dirs = {1, a.width, -1, -a.width}
    return a
end

-- Distance to a junction where a lateral escape is possible. Flood
-- once per arena snapshot. A single-file pit crossing has no sidestep.
function Arena:turnSpace()
    if self.junctions then return self.junctions end
    local q,depth={},{}
    local function open(c) return c and not (c.blocked or c.trap or c.spikes) end
    for i=0,self.size-1 do
        if open(self.cells[i]) then
            local n=0
            for _,step in ipairs(self.dirs) do
                if open(self.cells[i+step]) then n=n+1 end
            end
            if n>=3 then q[#q+1],depth[i]=i,0 end
        end
    end
    local head=1
    while head<=#q do
        local i=q[head]
        for _,step in ipairs(self.dirs) do
            local j=i+step
            if depth[j]==nil and open(self.cells[j]) then
                q[#q+1],depth[j]=j,depth[i]+1
            end
        end
        head=head+1
    end
    self.junctions=depth
    return depth
end

-- Follow single-file dead ends back to their first junction. A through
-- passage, a loop and a room with no junction must all stay usable.
function Arena:blindLanes()
    if self.deadEnds then return self.deadEnds end
    local exits,depth={},{}
    for i,c in pairs(self.cells) do
        if not (c.blocked or c.trap or c.spikes) then exits[i]={} end
    end
    for i,list in pairs(exits) do
        for _,step in ipairs(self.dirs) do
            if exits[i+step] then list[#list+1]=i+step end
        end
    end
    for i,list in pairs(exits) do
        if #list==1 then
            local trail,prev,at={i},i,list[1]
            while #exits[at]==2 do
                trail[#trail+1]=at
                local path=exits[at]
                prev,at=at,path[1]==prev and path[2] or path[1]
            end
            if #exits[at]>=3 and #trail>=2 then
                for k,j in ipairs(trail) do depth[j]=#trail-k+1 end
            end
        end
    end
    self.deadEnds=depth
    return depth
end

-- A two-wide approach can still end in a single-file pocket. Measure
-- steps back to a crossing with an exit on each side, discounting blind
-- lanes. A winding room without a crossing gets no preference.
function Arena:crossings()
    if self.crossSteps then return self.crossSteps end
    local depth,queue={},{}
    self.crossSteps=depth
    local blind=self:blindLanes()
    if not next(blind) then return depth end
    local function open(i)
        local c=self.cells[i]
        return c and not (c.blocked or c.trap or c.spikes)
    end
    for i=0,self.size-1 do
        if open(i) then
            local complete=true
            for _,step in ipairs(self.dirs) do
                if not open(i+step) or blind[i+step] then complete=false break end
            end
            if complete then depth[i],queue[#queue+1]=0,i end
        end
    end
    local head=1
    while head<=#queue do
        local i=queue[head]
        head=head+1
        for _,step in ipairs(self.dirs) do
            local j=i+step
            if not depth[j] and open(j) then
                depth[j],queue[#queue+1]=depth[i]+1,j
            end
        end
    end
    return depth
end

-- A lone pursuer can close the whole width of a blind lane. Once it
-- follows us in, keep backing up and firing instead of trying to pass.
-- Only commit on the same straight stretch, never across a bend.
function Arena:laneRetreat(p,e)
    if 2*(p.r+e.r)<=40 then return end
    local lanes=self:blindLanes()
    local i,j=self:index(p.x,p.y),self:index(e.x,e.y)
    if not lanes[i] or not lanes[j] or lanes[j]>lanes[i] then return end
    local c,ahead=self.cells[i]
    for _,step in ipairs(self.dirs) do
        if lanes[i+step]==lanes[i]+1 then ahead=step end
    end
    for _,step in ipairs(self.dirs) do
        local prev=self.cells[i+step]
        if (not ahead or ahead==-step) and prev and not (prev.blocked or prev.spikes or prev.trap)
            and (lanes[prev.i] or 0)==lanes[i]-1 and j==i+step*(lanes[i]-lanes[j]) then
            local dx,dy=(c.x-prev.x)/40,(c.y-prev.y)/40
            if (p.x-e.x)*dx+(p.y-e.y)*dy>0 then return dx,dy end
        end
    end
end

-- Score L-corners and 3-sided U-pockets (including ground creep/fire
-- barriers) once per frame so kiting never backs into a dead corner.
function Arena:pocketMap(avoid)
    local unsafe={}
    for i=0,self.size-1 do
        local c=self.cells[i]
        unsafe[i]=not c or c.blocked or c.trap or c.spikes
    end
    if not self.flying and avoid then
        for _,h in ipairs(avoid) do
            if h.hazard=="pool" or h.hazard=="fire" or h.hazard=="slot" then
                local r2=(h.r+8)^2
                local center=self:index(h.x,h.y)
                local steps=ceil((h.r+28)/40)
                for row=-steps,steps do
                    for col=-steps,steps do
                        local i=center+row*self.width+col
                        local c=self.cells[i]
                        if c and not unsafe[i] and (c.x-h.x)^2+(c.y-h.y)^2<r2 then
                            unsafe[i]=true
                        end
                    end
                end
            end
        end
    end
    local deg,pockets={},{}
    local w=self.width
    for i=0,self.size-1 do
        if not unsafe[i] then
            local L,R=not unsafe[i-1],not unsafe[i+1]
            local U,D=not unsafe[i-w],not unsafe[i+w]
            local n=(L and 1 or 0)+(R and 1 or 0)+(U and 1 or 0)+(D and 1 or 0)
            deg[i]=n
            if n<=1 then pockets[i]=150
            elseif n==2 then pockets[i]=((L and R) or (U and D)) and 0 or 64
            else pockets[i]=0 end
        end
    end
    for i,v in pairs(pockets) do
        if v==64 then
            for _,step in ipairs(self.dirs) do
                if deg[i+step] and deg[i+step]<=2 then pockets[i]=88 break end
            end
        end
    end
    return pockets
end

-- Local wall clearance along X and Y (up to 2 tiles), so L-rooms and
-- narrow closets get the same sub-tile corner pinch as 1x1 outer walls
-- without pushing firing lanes away from interior rocks.
function Arena:localSpan(x,y,r)
    local i=self:index(x,y)
    local cells,c,w=self.cells,self.cells[i],self.width
    if not c then return 0,0 end
    local function wall(j) local z=cells[j] return not z or abs(z.x-c.x)>81 or z.wall end
    local left=wall(i-1) and (x-(c.x-20)-r) or wall(i-2) and (x-(c.x-60)-r) or 90
    local right=wall(i+1) and ((c.x+20)-x-r) or wall(i+2) and ((c.x+60)-x-r) or 90
    local up=wall(i-w) and (y-(c.y-20)-r) or wall(i-2*w) and (y-(c.y-60)-r) or 90
    local down=wall(i+w) and ((c.y+20)-y-r) or wall(i+2*w) and ((c.y+60)-y-r) or 90
    return max(0,min(left,right)),max(0,min(up,down))
end

-- Exclude a stationary target whose four firing lanes all end in stone
-- before a usable stand. The full flood still checks actual reachability.
-- This cheap check is only for choosing between stalled targets.
function Arena:hasAxis(f,b)
    local origin=self:index(f.x,f.y)
    local near=max(64,b.near,f.r+25)
    for _,step in ipairs(self.dirs) do
        for k=1,math.ceil(b.range/40) do
            local c=self.cells[origin+k*step]
            if not c or c.wall or (c.shot and c.kind~=G.GRID_POOP) then break end
            if not (c.blocked or c.spikes or c.trap) then
                local d=(c.x-f.x)^2+(c.y-f.y)^2
                if d>=near^2 and d<=b.range^2 then return true end
            end
        end
    end
    return false
end

-- Trace the four firing axes backwards from the target. A rock ends
-- an axis. Poop can be cleared on the axis or on the way to it.
function Arena:firingLane(p,f,b,cost)
    local origin=self.cells[self:index(f.x,f.y)]
    if not origin or origin.wall or origin.shot then return end
    local removable={}
    for _,c in ipairs(self.obstacles) do
        if c.kind==G.GRID_POOP and not cost[c.i] then removable[c.i]={cost=4} end
    end
    -- The shortest geometric path may go straight through the enemy
    -- before reaching its far side. Exclude that approach in this flood.
    local laneCost=setmetatable({[origin.i]=1000},{__index=cost})
    local tree=self:flood(p.x,p.y,laneCost,nil,removable)
    local best,goal,block=math.huge
    for _,step in ipairs(self.dirs) do
        local i,first,burden=origin.i,nil,0
        for k=1,math.ceil(b.range/40) do
            i=i+step
            local c=self.cells[i]
            if not c or c.wall or (c.shot and not removable[i]) then break end
            if removable[i] then
                first,burden=c,burden+4
            elseif tree.dist[i] and not c.blocked and not c.spikes and not c.trap and not cost[i] then
                local d=sqrt((c.x-f.x)^2+(c.y-f.y)^2)
                local score=tree.dist[i]+burden+abs(d-f.ideal)/40
                if d>=max(64,f.near) and d<=b.range and score<best then
                    best,goal,block=score,c,first
                end
            end
        end
    end
    if not goal then return end
    local i=goal.i
    while i and i~=tree.start do
        local prev=tree.prev[i]
        if removable[i] then goal,block=self.cells[prev],self.cells[i] end
        i=prev
    end
    local x,y=self:waypoint(tree,p,goal.i)
    if x then return {x=x,y=y,block=block,stand=goal,id=f.id} end
end

function Arena:index(x, y)
    local col = floor((x - self.x0 + 20) / 40)
    if col < 0 or col >= self.width then return -1 end
    return col + floor((y - self.y0 + 20) / 40) * self.width
end

-- Test the player's circular footprint against the tile and its near edges.
-- Three neighbouring cells suffice because the radius is less than half a tile.
local function closed(c, allowed, risk)
    return not c or c.blocked or (c.i ~= allowed and (c.trap
        or (c.spikes and not (risk==true or (risk=="timed" and c.timed)
            or (risk=="fixed" and c.kind==G.GRID_SPIKES)))))
end

function Arena:free(x, y, radius, allowed, risk, square)
    local i = self:index(x,y)
    local cells, c = self.cells, self.cells[i]
    if closed(c, allowed, risk) then return false end
    local dx, dy = x - c.x, y - c.y
    local ex, ey = 20 - abs(dx), 20 - abs(dy)
    local ix, iy = dx < 0 and -1 or 1, dy < 0 and -self.width or self.width
    if ex < radius and closed(cells[i + ix], allowed, risk) then return false end
    if ey < radius and closed(cells[i + iy], allowed, risk) then return false end
    if (ex*ex + ey*ey < radius*radius or (square and ex<radius and ey<radius))
        and closed(cells[i + ix + iy], allowed, risk) then return false end
    return true
end

function Arena:line(x, y, tx, ty, spectral)
    local dx, dy = tx - x, ty - y
    local n = max(1, ceil(max(abs(dx), abs(dy)) / 12))
    for j = 1, n - 1 do
        local c = self.cells[self:index(x + dx*j/n, y + dy*j/n)]
        if not c or c.wall or (not spectral and c.shot) then return false end
    end
    return true
end

-- Avoid cutting a corner or smoothing the path through an unchosen item.
function Arena:walkable(x, y, tx, ty, radius, cost, goal, risk)
    local dx, dy = tx - x, ty - y
    local start = self:index(x, y)
    -- An item can sit off-centre. Crossing the next tile can still touch
    -- it even when no tile centre on the path is marked as protected.
    if cost and cost.guards then
        local length2=max(0.001,dx*dx+dy*dy)
        for _,h in ipairs(cost.guards) do
            if h.i~=goal then
                local ax,ay=x-h.x,y-h.y
                local t=min(1,-(ax*dx+ay*dy)/length2)
                if t>0 and (ax+dx*t)^2+(ay+dy*t)^2<(radius+h.r)^2 then return false end
            end
        end
    end
    local n = max(1, ceil(sqrt(dx*dx + dy*dy) / 9))
    for j = 1, n do
        local u, v = x + dx*j/n, y + dy*j/n
        local i = self:index(u, v)
        if not self:free(u, v, radius, goal, risk) then return false end
        if cost and i ~= start and i ~= goal and (cost[i] or 0) >= 3 then return false end
    end
    return true
end

local function tileCost(at,cost,removable)
    local i=at.i
    return (removable and removable[i] and removable[i].cost or cost and cost[i] or 0)
        + ((at.slow or cost and cost.slow and cost.slow[i]) and 1.5 or 0)
        + (at.plate and 4 or 0) + (at.spikes and (at.timed and 2 or 14) or 0)
end

-- Small positive-weight grid. Requeue on improvement. A single flood builds
-- paths to every pickup, firing position and door, including in L-shaped rooms.
function Arena:flood(x, y, cost, risk, removable, reverse)
    local start = self:index(x, y)
    local source = self.cells[start]
    if not source or source.blocked then
        local best = math.huge
        for i = 0, self.size - 1 do
            local c = self.cells[i]
            local d = (c.x-x)^2 + (c.y-y)^2
            if not c.blocked and d < best then best, start = d, i end
        end
    end
    if not self.cells[start] or self.cells[start].blocked then
        return {start=start,prev={},dist={},cost=cost,risk=risk}
    end
    local q, queued, prev, dist = {start}, {[start]=true}, {}, {[start]=0}
    local head = 1
    while head <= #q do
        local i = q[head]
        queued[i], head = nil, head + 1
        local at = self.cells[i]
        local extra = tileCost(at,cost,removable)
        if (i == start or not at.trap) and (i == start or extra < 1000) then
            local base = dist[i] + 1 + (i == start and 0 or extra)
            for _, step in ipairs(self.dirs) do
                local j = i + step
                local c = self.cells[j]
                local value=base
                if cost and cost.flow and cost.flow[reverse and i or j]==(reverse and step or -step) then
                    value=value+cost.against
                end
                if c and (not c.blocked or (removable and removable[j]))
                    and (risk==true or not c.spikes or (risk=="timed" and c.timed)
                        or (risk=="fixed" and c.kind==G.GRID_SPIKES))
                    and abs(c.x-at.x) <= 41
                    and value < (dist[j] or math.huge) then
                    prev[j], dist[j] = i, value
                    if not queued[j] then q[#q+1], queued[j] = j, true end
                end
            end
        end
    end
    return {start=start, prev=prev, dist=dist, cost=cost, risk=risk}
end

-- Only for special routes. Earlier arrivals can wait on safe ground.
-- Keep a later one if it saves a key or bomb needed beyond a merge.
function Arena:affordable(start,target,cost,pass,keys,bombs,lanes,firstAction)
    local root={i=start,d=0,k=0,b=0}
    local queue,front,head,best={root},{[start]={root}},1,nil
    local function retain(i,d,k,b)
        local list=front[i] or {}
        for _,v in ipairs(list) do
            if v.d<=d and v.k<=k and v.b<=b then return false end
        end
        for n=#list,1,-1 do
            local v=list[n]
            if d<=v.d and k<=v.k and b<=v.b then
                v.skip=true
                table.remove(list,n)
            end
        end
        front[i]=list
        return true
    end
    local function offer(v,j,d,op)
        if not d or best and d>=best.d then return end
        if firstAction and not v.first and op and op~=firstAction then return end
        if not v.first and op and op.rejected and op.rejected[v.i] then return end
        local k=v.k+(op and op.kind=="unlock" and 1 or 0)
        local b=v.b+(op and op.kind=="bomb" and 1 or 0)
        if k>keys or b>bombs or not retain(j,d,k,b) then return end
        local nextStep={i=j,d=d,k=k,b=b,first=v.first or op,stand=v.stand or (op and self.cells[v.i])}
        front[j][#front[j]+1]=nextStep
        if j==target then best=nextStep else queue[#queue+1]=nextStep end
    end
    while head<=#queue do
        local v=queue[head]
        head=head+1
        local cell=self.cells[v.i]
        local extra=v.i==start and 0 or tileCost(cell,cost,pass)
        if not v.skip and (not best or v.d<best.d) and extra<1000 and (v.i==start or not cell.trap) then
            for _,step in ipairs(self.dirs) do
                local j=v.i+step
                local c,op=self.cells[j],pass[j]
                if c and (not c.blocked or op) and not c.spikes and abs(c.x-cell.x)<=41 then
                    local d=v.d+1+extra
                    if cost.flow and cost.flow[j]==-step then d=d+cost.against end
                    offer(v,j,d,op)
                end
            end
            if lanes and lanes[v.i] then
                for _,lane in ipairs(lanes[v.i]) do
                    offer(v,lane.after.i,lane.arrival(v.d+extra),lane)
                end
            end
        end
    end
    if best then return best.first,best.stand,best.k,best.b,best.d end
end

-- Walk backward from the goal and choose the furthest visible waypoint.
function Arena:waypoint(tree, p, goal, x, y)
    if not tree.dist[goal] then return nil end
    local r = min(15, max(8, p.r + 1))
    local i = goal
    while i and i ~= tree.start do
        local c = self.cells[i]
        local u, v = c.x, c.y
        if i == goal and x then u, v = x, y end
        if tree.prev[i]==tree.start then
            local center=self.cells[tree.start]
            if tree.cost and tree.cost.tight and (center.x-p.x)^2+(center.y-p.y)^2>8^2
                and not self:walkable(p.x,p.y,u,v,r,tree.cost,goal,tree.risk) then
                return center.x,center.y,center.i
            end
            return u,v,i
        end
        if not (tree.cost and tree.cost.tight) and self:walkable(p.x,p.y,u,v,r,tree.cost,goal,tree.risk) then
            return u, v, i
        end
        i = tree.prev[i]
    end
    local c = self.cells[goal]
    return x or c.x, y or c.y, goal
end

-- Choose an approach square that can be reached without passing through
-- the object, e.g. for a tinted rock or an obstacle in a narrow corridor.
function Arena:adjacent(tree, i)
    local best, distance
    for _, step in ipairs(self.dirs) do
        local j = i + step
        local d, c = tree.dist[j], self.cells[j]
        if d and not c.trap and not c.spikes and (not distance or d < distance) then
            best, distance = c, d
        end
    end
    return best
end

return Arena
