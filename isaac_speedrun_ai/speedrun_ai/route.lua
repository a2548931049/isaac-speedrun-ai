-- Map cells belong to rooms. Folding the 13x13 grid by ListIndex handles
-- multi-cell and L-shaped rooms without treating the entry quadrant as a room.
local Route = {}
local Items = include("speedrun_ai.items")
Route.__index = Route
local R = RoomType
local dx, dy = {-1,0,1,0}, {0,-1,0,1}

local function roomKey(level)
    local index = level:GetCurrentRoomIndex()
    if index < 0 then return index end
    return level:GetCurrentRoomDesc().ListIndex
end

function Route.new(level)
    local self = setmetatable({nodes={},cells={},visits={},bonus={},known={},failed={},counts={},loops={}},Route)
    for i=0,168 do
        local d = level:GetRoomByIdx(i)
        if d and d.Data then
            local id = d.ListIndex
            self.cells[i] = id
            if not self.nodes[id] then
                self.nodes[id] = {kind=d.Data.Type, seen=d.VisitedCount > 0, adj={}, clear=d.Clear, area=0}
            end
            self.nodes[id].area = self.nodes[id].area + 1
        end
    end
    for i,id in pairs(self.cells) do
        for k=1,4 do
            local col = i%13 + dx[k]
            local j = self.cells[i + dx[k] + dy[k]*13]
            if col >= 0 and col < 13 and j and j ~= id then self.nodes[id].adj[j] = true end
        end
    end
    return self
end

function Route:enter(level)
    self.previous, self.current = self.current, roomKey(level)
    local id = self.current
    if not self.visits[id] then
        self.loops={}
    elseif self.previous and self.previous~=id then
        local edges=self.loops[self.previous] or {}
        edges[id]=(edges[id] or 0)+1
        self.loops[self.previous]=edges
    end
    self.visits[id] = (self.visits[id] or 0) + 1
    if self.nodes[id] then self.nodes[id].seen = true end
    if id < 0 then self.bonus[id] = true end
end

local function safeType(t)
    return t == R.ROOM_DEFAULT or t == R.ROOM_BOSS or t == R.ROOM_TREASURE or t == R.ROOM_SHOP
        or t == R.ROOM_PLANETARIUM or t == R.ROOM_LIBRARY or t == R.ROOM_MINIBOSS
        or t == R.ROOM_ANGEL or t == R.ROOM_DEVIL or t == R.ROOM_GREED_EXIT
        or t == R.ROOM_CHEST
end

local function doors(self,room,player,s)
    local actual, links = {}, {}
    for slot=0,7 do
        local door = room:GetDoor(slot)
        if door then
            local index, pos = door.TargetRoomIndex, door.Position
            local target = self.cells[index] or index
            local node = self.nodes[target]
            local kind = node and node.kind or door.TargetRoomType
            local dir = slot%4 + 1
            local key = "d:" .. self.current .. ":" .. slot
            local open, locked = door:IsOpen(), door:IsLocked()
            local price=open and 0 or not locked and math.huge
                or door:GetVariant()==DoorVariant.DOOR_LOCKED_DOUBLE and 2 or 1
            local freeShop=price==1 and kind==R.ROOM_SHOP and player:HasTrinket(TrinketType.TRINKET_STORE_KEY)
            local keyCost=freeShop and 0 or price
            local canPay=player:HasGoldenKey() or player:GetNumKeys()>=keyCost
            if node then
                local entries=links[target] or {}
                entries[key]=price
                links[target]=entries
            end
            if (open or (locked and canPay and (kind == R.ROOM_SHOP or kind == R.ROOM_TREASURE
                    or kind == R.ROOM_PLANETARIUM or kind == R.ROOM_LIBRARY or kind == R.ROOM_DEFAULT)))
                and (safeType(kind) or self.current < 0 or target == self.previous)
                and (self.failed[key] or 0) <= s.time then
                actual[#actual+1] = {
                    key=key, type="door", slot=slot, dest=target, room=kind, locked=not open, keyCost=keyCost,
                    x=pos.X - 40*dx[dir], y=pos.Y - 40*dy[dir], nx=dx[dir], ny=dy[dir],
                    doorX=pos.X, doorY=pos.Y,
                }
            end
        end
    end
    if s.clear and next(links) then self.known[self.current] = links end
    return actual
end

local function usable(self,from,to,player,now)
    local map=self.known[from]
    if not map then
        -- An observed missing connection overrides speculative adjacency.
        return not self.known[to] or self.known[to][from]~=nil
    end
    for key,price in pairs(map[to] or {}) do
        if price<math.huge and (self.failed[key] or 0)<=now and
            (price==0 or player:HasGoldenKey() or player:GetNumKeys()>=price
            or (price==1 and self.nodes[to].kind==R.ROOM_SHOP and player:HasTrinket(TrinketType.TRINKET_STORE_KEY))) then
            return true
        end
    end
    return false
end

local function worth(t, s, player, detour, depth, openShop, cfg)
    local keys = player:GetNumKeys()
    local rich = player:HasGoldenKey()
    local b = s.build
    if t == R.ROOM_BOSS then return 100,"boss" end
    if t == R.ROOM_GREED_EXIT then return 122,"advance" end
    if t == R.ROOM_PLANETARIUM and (rich or keys > 0) then return 151 - 10*detour,"treasure" end
    if t == R.ROOM_TREASURE then
        if depth > 1 and s.stage > 1 and not rich and keys == 0 then return -1000 end
        local strong = (Items.output(b) > 32 or (b.beam and not b.short) or b.kind == "knife")
        local gain = strong and 11 or (s.stage < 4 and 49 or 38)
        if cfg.route=="fast" and detour>0 then
            local travel=detour*(30+220/b.moveSpeed)+math.max(0,detour-1)*44
            local risk=math.max(0,detour-1)*(b.fragile and 42 or 12)
            local estimate=Items.estimate(nil,b,s.stage,0,travel,risk)
            return 100+math.min(gain,estimate.net/4),"treasure"
        end
        return 100 + gain - 13*detour,"treasure"
    end
    if t == R.ROOM_SHOP then
        local wealth = player:GetNumCoins()
        local canEnter = openShop or rich or player:HasTrinket(TrinketType.TRINKET_STORE_KEY)
            or keys > (s.reserveKeys or 1)
        if canEnter and (wealth>=Items.shopBudget(player) or (b.fragile and wealth>=5)) then
            local gain=b.fragile and 132 or 116
            if s.stage==5 or s.stage==6 then gain=gain+16 end
            if wealth>=20 or (b.damage<5 and b.delay>=7) then gain=gain+10 end
            return gain - detour*12,"shop"
        end
        return -1000
    end
    if t == R.ROOM_LIBRARY and player:GetActiveItem() == 0 and (rich or keys >= 2) then return 109-detour*14,"library" end
    if t == R.ROOM_DEFAULT or t == R.ROOM_MINIBOSS or t == R.ROOM_CHEST then return 24,"explore" end
    return -1000
end

local function canCross(t)
    return t == R.ROOM_DEFAULT or t == R.ROOM_MINIBOSS or t == R.ROOM_BOSS
end

-- Trace the shared prefix of the shortest paths. Only the branch beyond
-- the fork needs a return trip. A visited corridor costs less than a fight.
local function branchCosts(nodes, parent, boss, current)
    local onRoute, costs = {}, {[current]=0}
    local id=boss
    while id do
        onRoute[id] = true
        id=parent[id]
    end
    local function cost(i)
        if costs[i] then return costs[i] end
        if onRoute[i] then return 0 end
        local n = nodes[i]
        local weight = n.clear and 0.22 or 1 + (n.area-1)*0.46
        costs[i] = cost(parent[i]) + weight
        return costs[i]
    end
    return cost
end

-- Breadth first search seeded with doors that really exist in this room.
-- Theoretical adjacency is replaced by actual observations on every visit.
function Route:choices(room,player,s,cfg)
    local actual = doors(self,room,player,s)
    local current = self.current
    if self.nodes[current] and s.clear then self.nodes[current].clear = true end
    local doorByDest, dist, first, parent, q, choices = {}, {[current]=0}, {}, {}, {}, {}
    local repeats=self.loops[current] or {}
    local function offer(d, score, action, depth)
        local copy = {}
        for k,v in pairs(d) do copy[k] = v end
        local cycles=repeats[d.dest] or 0
        local penalty=cycles>0 and (cycles==1 and 16 or 105+10*cycles) or 0
        if action=="return" then penalty=cycles*10 end
        copy.score, copy.action, copy.depth = score-penalty, action, depth or 1
        choices[#choices+1] = copy
    end
    for _,d in ipairs(actual) do
        local target = d.dest
        local entries=doorByDest[target] or {}
        entries[#entries+1]=d
        doorByDest[target]=entries
        if target ~= current and self.nodes[target] and not dist[target] then
            q[#q+1], dist[target], first[target],parent[target] = target, 1, target,current
        end
        if current < 0 then
            offer(d, target == self.previous and 280 or 215, "return")
        elseif d.room == R.ROOM_ANGEL and not self.bonus[target] then
            offer(d,146,"angel")
        elseif d.room == R.ROOM_DEVIL and not self.bonus[target] and cfg.allowDevilDeals
            and not s.build.fragile and s.stage < 8 and player:GetHearts()+player:GetSoulHearts() >= 7 then
            offer(d,117,"devil")
        elseif d.room == R.ROOM_GREED_EXIT then offer(d,180,"advance")
        elseif d.room == R.ROOM_BOSS and not self.nodes[target] and not self.bonus[target] then
            offer(d,102,"boss")
        end
    end
    local head, boss = 1, nil
    while head <= #q do
        local id = q[head]
        local n = self.nodes[id]
        if n.kind == R.ROOM_BOSS and not n.clear and not boss then boss = id end
        if canCross(n.kind) and (n.kind ~= R.ROOM_BOSS or n.clear) then
            for nextId in pairs(self.known[id] or n.adj) do
                if self.nodes[nextId] and not dist[nextId] and usable(self,id,nextId,player,s.time) then
                    q[#q+1], dist[nextId], first[nextId],parent[nextId] = nextId,dist[id]+1,first[id],id
                end
            end
        end
        head = head+1
    end
    local cost = branchCosts(self.nodes,parent,boss,current)
    for _,id in ipairs(q) do
        local node, depth = self.nodes[id], dist[id]
        local finish = id==self.exitRoom or (not self.exitRoom and not boss and node.kind==R.ROOM_BOSS and node.clear)
        if finish or not node.seen or (node.kind == R.ROOM_BOSS and not node.clear) then
            local detour = boss and cost(id) or 0
            local openShop=false
            if node.kind==R.ROOM_SHOP and depth==1 then
                for _,d in ipairs(doorByDest[id]) do if not d.locked then openShop=true end end
            end
            local value, action = worth(node.kind,s,player,detour,depth,openShop,cfg)
            if finish then value,action=165,"advance" end
            if value > -500 then
                for _,d in ipairs(doorByDest[first[id]]) do
                    local repeatCost = math.min(20,math.max(0,(self.visits[d.dest] or 0)-1)*5)
                    offer(d,value - 5*(depth-1) - repeatCost,action,depth)
                end
            end
        end
    end
    -- Always retain a way back out of a side room, or to a cleared boss
    -- room if a consumable teleported us away from the exit.
    for _,d in ipairs(actual) do
        local node = self.nodes[d.dest]
        -- A cleared side room is not a useful fallback from the corridor
        -- we just exited it into. A temporary door cooldown must not send
        -- us back through the treasure door every few ticks.
        if node and (canCross(d.room) or (d.dest==self.previous and not canCross(s.roomType))) then
            local fallback = d.room == R.ROOM_BOSS and 4 or -10
            if d.dest == self.previous and not canCross(s.roomType) then fallback = 7 end
            offer(d, fallback - (self.visits[d.dest] or 0)*2,"return")
        end
    end
    table.sort(choices,function(a,b)
        if a.score ~= b.score then return a.score > b.score end
        local da, db = (s.p.x-a.x)^2 + (s.p.y-a.y)^2, (s.p.x-b.x)^2 + (s.p.y-b.y)^2
        if da == db then return a.slot < b.slot end
        return da < db
    end)
    return choices
end

function Route:fail(key, now)
    self.counts[key] = (self.counts[key] or 0)+1
    self.failed[key] = now + math.min(420, 60*self.counts[key])
end

function Route:reserveKeys(stage)
    if stage<6 then return 1 end
    for _,node in pairs(self.nodes) do
        if node.kind==R.ROOM_TREASURE and not node.seen then return 1 end
    end
    return 0
end

return Route
