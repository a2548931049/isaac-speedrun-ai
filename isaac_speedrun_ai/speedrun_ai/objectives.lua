local Resources = include("speedrun_ai.resources")
local Blast = include("speedrun_ai.blast")
local Arena = include("speedrun_ai.arena")
local O = {}
local R,K,C,G = RoomType,PickupVariant,CollectibleType,GridEntityType
local max,min,abs,sqrt = math.max,math.min,math.abs,math.sqrt

local function protect(p)
    local v = p.variant
    if (v==K.PICKUP_LOCKEDCHEST or v==K.PICKUP_MEGACHEST or v==K.PICKUP_OLDCHEST)
        and p.sub==ChestSubType.CHEST_OPENED then return false end
    return p.price ~= 0 or p.group ~= 0 or v == K.PICKUP_COLLECTIBLE or v == K.PICKUP_TRINKET
        or v==K.PICKUP_OLDCHEST or v==K.PICKUP_HAUNTEDCHEST or v==K.PICKUP_ETERNALCHEST
        or v == K.PICKUP_SPIKEDCHEST or v == K.PICKUP_MIMICCHEST or v == K.PICKUP_LOCKEDCHEST
        or v == K.PICKUP_TAROTCARD or v == K.PICKUP_PILL or v == K.PICKUP_MEGACHEST
end

-- A protected object's square may be the end of a path but not a shortcut.
function O.costs(s,a)
    local cost = {guards={}}
    local function guard(obj,r)
        local i=a:index(obj.x,obj.y)
        cost[i]=1000
        for _,delta in ipairs(a.dirs) do
            local nextCell=a.cells[i+delta]
            if nextCell and (nextCell.x-obj.x)^2+(nextCell.y-obj.y)^2 < (s.p.r+r+6)^2 then
                cost[nextCell.i]=max(cost[nextCell.i] or 0,12)
            end
        end
        local h={i=i,x=obj.x,y=obj.y,vx=0,vy=0,r=r,weight=2,hazard="avoid",key=obj.key}
        cost.guards[#cost.guards+1]=h
        return h
    end
    for _,h in ipairs(s.avoid) do
        local i = a:index(h.x,h.y)
        local high = h.hazard == "exit" or h.hazard == "slot" or h.hazard == "fire"
        if high then guard(h,h.r) else cost[i]=max(cost[i] or 0,16) end
    end
    for _,p in ipairs(s.loot) do
        if protect(p) then
            local h=guard(p,17)
            if s.fight and (p.x-s.p.x)^2 + (p.y-s.p.y)^2 < 140^2 then
                s.hazards[#s.hazards+1] = h
            end
        end
    end
    if s.fight and not s.build.immune then
        -- A fixed barrel can be ignited by either side. Do not settle
        -- against it while lining up a shot, especially with a wide ring.
        for _,c in ipairs(a.obstacles) do
            if c.kind==G.GRID_TNT and (s.p.x-c.x)^2+(s.p.y-c.y)^2<(124+14*s.build.moveSpeed)^2 then
                local h={x=c.x,y=c.y,vx=0,vy=0,r=18,hazard="barrel",weight=1.4}
                s.hazards[#s.hazards+1]=h
                s.tnt[#s.tnt+1]=h
            end
        end
    end
    return cost
end

local function node(kind,key,x,y,action)
    return {type=kind,key=key,x=x,y=y,action=action or kind}
end

local function goalAt(kind,point,action)
    return node(kind,kind..":"..(point.i or point.id),point.x,point.y,action)
end

local function path(a,tree,p,g)
    local i = a:index(g.x,g.y)
    if not tree.dist[i] then return nil end
    g.wx,g.wy,g.wi = a:waypoint(tree,p,i,g.x,g.y)
    g.distance = tree.dist[i]*40
    return g
end

local function allowed(m,key,now)
    return (m.ignore[key] or 0) <= now
end

local function lootGoal(s,a,tree,player,cfg,m)
    local best,choice = -math.huge,nil
    local top, rerollable = 0, false
    local offers={}
    m.ratings = {}
    for _,p in ipairs(s.loot) do
        local value,score,reason = Resources.pickup(p,s,player,cfg)
        local i = a:index(p.x,p.y)
        local d = tree.dist[i]
        if score then
            local rating={x=p.x,y=p.y,score=score,reason=reason,id=p.id}
            if value and not d then rating.reason="路线受阻" end
            if cfg.logDecisions then
                m.advice=m.advice or {}
                local status=not value and "skip" or (d and "eligible" or "blocked")
                local msg=("[Speedrun AI] Item %d price %d score %d %s %s"):format(
                    p.sub,p.price,score,status,rating.reason)
                if m.advice[p.key]~=msg then
                    Isaac.DebugString(msg)
                    m.advice[p.key]=msg
                end
            end
            m.ratings[#m.ratings+1] = rating
            if p.price == 0 and d and allowed(m,p.key,s.time)
                and p.sub ~= C.COLLECTIBLE_POLAROID and p.sub ~= C.COLLECTIBLE_NEGATIVE then
                rerollable,top = true,max(top,score)
            end
        end
        -- Newly spawned boss drops may be untouchable for ~20 ticks.
        -- Approach now instead of walking into the next floor by mistake.
        local important=score and score>=60 or p.variant==K.PICKUP_HEART and s.build.fragile
            or p.variant==K.PICKUP_KEY and s.reserveKeys>0 and player:GetNumKeys()==0
        if value and p.wait <= (score and 60 or 30) and d and (d<40 or important) and allowed(m,p.key,s.time) then
            offers[#offers+1]={pick=p,d=d,reason=reason,value=value,score=score,important=important}
        end
    end
    local purchase=Resources.shopping(offers,player:GetNumCoins(),s)
    for _,offer in ipairs(offers) do
        local p=offer.pick
        if p.price<=0 or purchase==offer then
            local value,score,d,reason=offer.value,offer.score,offer.d,offer.reason
            local priority = value - min(offer.important and 46 or 90,d*(score and 1.2 or 3.5))
            if p.group ~= 0 then priority = value - d*0.07 end
            if p.price>0 and priority>10 then priority=priority-3 end
            if p.price==0 and p.variant==K.PICKUP_COIN and s.roomType==R.ROOM_SHOP then priority=priority+85 end
            if p.price==0 and p.variant==K.PICKUP_HEART and s.build.fragile and value>=100 then priority=priority+64 end
            if m.key == p.key then priority = priority+3 end
            if priority > best and priority > 10 then
                best = priority
                choice = node("pickup",p.key,p.x,p.y,score and "itemPickup" or "loot")
                choice.entity,choice.reason,choice.price = p.id,reason,p.price
            end
        end
    end
    if rerollable and top < 48 and not m.rolled and not (choice and best>=100) and
        (s.roomType == R.ROOM_TREASURE or s.roomType == R.ROOM_BOSS or s.roomType == R.ROOM_ANGEL) then
        local action = Resources.use(s,player,cfg,"reroll")
        if action == "item" and player:GetActiveItem() == C.COLLECTIBLE_D6
            or action == "pocket" and player:GetCard(0) == Card.RUNE_PERTHRO then
            return {type="use",key="roll",action="reroll",use=action}
        end
    end
    if choice then
        for _,r in ipairs(m.ratings) do r.chosen = r.id == choice.entity end
        return path(a,tree,s.p,choice)
    end
end

local function exitGoal(s,a,tree,player,cfg,m)
    local dark,light
    for _,c in ipairs(a.exits) do
        local g=goalAt("exit",c,"descend")
        if allowed(m,g.key,s.time) then
            dark=dark or g
            if tree.dist[c.i] then dark=g break end
        end
    end
    if s.light then light=goalAt("light",s.light,"ascend") end
    local preferLight = cfg.route == "light" or (cfg.route=="fast" and player:HasCollectible(C.COLLECTIBLE_NEGATIVE))
    local first,second = dark,light
    if preferLight then first,second=light,dark end
    if first and not allowed(m,first.key,s.time) then first=nil end
    if second and not allowed(m,second.key,s.time) then second=nil end
    if first and path(a,tree,s.p,first) then return first end
    if second and path(a,tree,s.p,second) then return second end
    return nil,first or second
end

-- Coming back from a deal through the door directly above the trapdoor
-- can leave the player inside its anti-accidental-entry area. Waiting on
-- the trigger does not arm it. Walk to a reachable side tile first, then
-- approach again. Also recover if F7 was enabled on top of a closed exit.
local function reenterExit(s,a,tree,m,g,fromDeal)
    if g.type~="exit" then return g end
    local p=s.p
    local d2=(p.x-g.x)^2+(p.y-g.y)^2
    local e=m.exitGuard
    if not e or e.key~=g.key then
        e={key=g.key,tries=0,stepOut=fromDeal and d2<88^2}
        m.exitGuard=e
    end
    if d2<24^2 and not e.stepOut then
        e.touch=e.touch or s.time
        if s.time-e.touch>=9 and e.tries<3 then e.stepOut=true end
    else e.touch=nil end
    if not e.stepOut then return g end
    if d2>=96^2 then
        e.outside=e.outside or s.time
        if s.time-e.outside>=5 then
            e.stepOut,e.tries,e.tile,e.touch=false,e.tries+1,nil,nil
            if m.watch then m.watch[g.key]=nil end
            return g
        end
    else e.outside=nil end
    if not e.tile or not tree.dist[e.tile] then
        local best=math.huge
        for i,d in pairs(tree.dist) do
            local cell=a.cells[i]
            local dx,dy=cell.x-g.x,cell.y-g.y
            local range=dx*dx+dy*dy
            if not cell.trap and not cell.plate and not cell.spikes and not tree.cost[i]
                and range>=110^2 and d<9 then
                local score=d*40+abs(sqrt(range)-120)
                if (cell.x-p.x)*(p.x-g.x)+(cell.y-p.y)*(p.y-g.y)<0 then score=score+120 end
                if i==e.previous then score=score+100 end
                if score<best then best,e.tile=score,i end
            end
        end
        e.previous=e.tile
    end
    if e.tile then return path(a,tree,p,goalAt("stepOff",a.cells[e.tile])) end
    return g
end

local function canBomb(player,cfg)
    return cfg.autoBomb and (player:GetNumBombs() > 0 or player:HasGoldenBomb())
        and not player:HasCollectible(C.COLLECTIBLE_BOMBER_BOY)
        and not player:HasCollectible(C.COLLECTIBLE_SCATTER_BOMBS)
        and not player:HasCollectible(C.COLLECTIBLE_ROCKET_IN_A_JAR)
end

-- Put a spare bomb under the newly locked shadow. Ordinary bomb timing
-- overlaps the vulnerable portion of Stomp. Require a straight way out.
function O.stompBomb(s,a,player,cfg,cost)
    if not s.stomp or s.build.risky or #s.bombs>0 or not canBomb(player,cfg)
        or player:HasCollectible(C.COLLECTIBLE_FAST_BOMBS)
        or player:HasCollectible(C.COLLECTIBLE_MR_MEGA)
        or player:HasCollectible(C.COLLECTIBLE_HOT_BOMBS) then return nil end
    local p=s.p
    if (p.x-s.stomp.x)^2+(p.y-s.stomp.y)^2 > 32^2 then return nil end
    local best,point=math.huge,nil
    for n=0,15 do
        local x=p.x+130*math.cos(n*math.pi/8)
        local y=p.y+130*math.sin(n*math.pi/8)
        local score=(x-320)^2+(y-280)^2
        if score<best and a:walkable(p.x,p.y,x,y,12,cost) then
            for _,h in ipairs(s.hazards) do
                if h~=s.stomp and (x-h.x)^2+(y-h.y)^2 < (h.r+42)^2 then score=score+40000 end
            end
            if score<best and score<34000 then best,point=score,{x=x,y=y,untilTime=s.time+22} end
        end
    end
    return point
end

local function escapePoint(a,tree,from,minimum,chain)
    local best,dist = nil,math.huge
    local after = a:flood(from.x,from.y,tree.cost)
    for i,d in pairs(after.dist) do
        local cell = a.cells[i]
        if not cell.trap and not cell.plate and not cell.spikes and not tree.cost[i] and d <= 5
            and (cell.x-from.x)^2+(cell.y-from.y)^2 >= minimum^2
            and Blast.clear(chain,cell.x,cell.y,112) then
            local score = d + (a:walkable(from.x,from.y,cell.x,cell.y,10,tree.cost) and 0 or 6)
            if score < dist then best,dist = cell,score end
        end
    end
    if dist <= 5 then return best end
end

-- A bomb can be pushed off its placement square. Re-check the actual
-- blast centre before following a previously valid escape waypoint.
function O.retreat(s,a,m,cost)
    local e,p=m.escape,s.p
    if e.barrel then
        if s.time>=e.untilTime then m.escape,m.goal,m.refresh=nil,nil,0 end
        return
    end
    local settle=e.chain and #e.chain>1 and 18 or 2
    if #s.bombs==0 then
        if (e.seen and s.time-e.seen>settle) or (not e.seen and s.time-e.started>12) then
            m.escape,m.goal,m.refresh=nil,nil,0
        end
        return
    end
    e.seen=s.time
    e.untilTime=s.time+settle+8
    if e.checked and s.time-e.checked<3 then return end
    e.checked=s.time
    local function clearance(x,y)
        local result=math.huge
        for _,b in ipairs(s.bombs) do
            local dx,dy=x-b.x,y-b.y
            local u,v=dx-5*b.vx,dy-5*b.vy
            result=min(result,sqrt(min(dx*dx+dy*dy,u*u+v*v))-b.r-p.r)
        end
        return result
    end
    if clearance(e.x,e.y)>=21 then return end
    local tree=a:flood(p.x,p.y,cost)
    local best,point=math.huge,nil
    for i,d in pairs(tree.dist) do
        local cell=a.cells[i]
        if d<=7 and not cell.trap and not cell.plate and not cost[i] then
            local room=clearance(cell.x,cell.y)
            if room>=32 and Blast.clear(e.chain,cell.x,cell.y,112) and a:walkable(p.x,p.y,cell.x,cell.y,11,cost) then
                local dx,dy=cell.x-p.x,cell.y-p.y
                local score=sqrt(dx*dx+dy*dy)+0.25*sqrt((e.x-cell.x)^2+(e.y-cell.y)^2)
                    -min(52,room)*0.4
                if score<best then best,point=score,cell end
            end
        end
    end
    if point then
        e.x,e.y,e.i=point.x,point.y,point.i
        m.goal=nil
    end
end

local function obstacle(s,a,tree,player,cfg,m,rock,kind,approach)
    local key = kind..":"..(rock.i or rock.id)
    if not allowed(m,key,s.time) then return nil end
    local i = rock.i or a:index(rock.x,rock.y)
    local stand = approach or a:adjacent(tree,i)
    if not stand or (tree.cost[stand.i] or 0) >= 15 then return nil end
    local g = node(kind,key,stand.x,stand.y)
    g.rockX,g.rockY = rock.x,rock.y
    if kind == "bomb" then
        if not canBomb(player,cfg) or #s.bombs > 0 or m.bombed[i] then return nil end
        local big = player:HasCollectible(C.COLLECTIBLE_MR_MEGA)
        g.chain=Blast.chain(s,a,stand,big and 160 or 109)
        g.escape = escapePoint(a,tree,stand,big and 158 or 119,g.chain)
        g.rock = i
        if not g.escape then return nil end
    end
    return path(a,tree,s.p,g)
end

-- Search a hypothetical route without mutating the live grid. A rock is
-- eligible only if removing it is part of a complete route we can afford.
-- Execute just the first obstacle, then look at the actual room again.
local function openRoute(s,a,tree,room,player,cfg,m,goal,optional)
    local target=a:index(goal.x,goal.y)
    if tree.dist[target] or not a.cells[target] or a.cells[target].wall then return nil end
    local keys=player:HasGoldenKey() and math.huge or player:GetNumKeys()
    local bombs=player:HasGoldenBomb() and math.huge or player:GetNumBombs()
    local reserve=(goal.locked or optional) and 1 or 0
    local canShoot=not s.build.risky and not s.build.remote
    local canBlast=canBomb(player,cfg) and #s.bombs==0
    local pass={}
    local function add(c,kind,cost)
        local i=c.i or a:index(c.x,c.y)
        if not a.cells[i] or a.cells[i].wall or not allowed(m,kind..":"..(c.i or c.id),s.time) then return end
        if (tree.cost[i] or 0)>=1000 and c.hazard~="fire" then return end
        pass[i]={kind=kind,cell=c,cost=cost}
    end
    for _,c in ipairs(a.obstacles) do
        if c.kind==G.GRID_TNT and (canShoot or canBlast) then
            add(c,"tnt",6)
        elseif c.kind==G.GRID_POOP and canShoot then add(c,"breakGrid",3)
        elseif canBlast and not m.bombed[c.i] and c.kind~=G.GRID_ROCK_BOMB and c.kind~=G.GRID_TNT then
            add(c,"bomb",21)
        end
    end
    if canShoot then
        for _,fire in ipairs(s.fires) do
            if fire.variant<2 then add(fire,"breakGrid",4) end
        end
    end
    if keys>reserve then
        for _,c in ipairs(a.locks) do add(c,"unlock",8) end
    end
    local first,stand,needKeys,needBombs=nil,nil,0,0
    if next(pass) then
        local trial=a:flood(s.p.x,s.p.y,tree.cost,nil,pass)
        local i=trial.dist[target] and target
        while i and i~=trial.start do
            local op=pass[i]
            if op then
                if op.kind=="unlock" then needKeys=needKeys+1 end
                if op.kind=="bomb" then needBombs=needBombs+1 end
                first,stand=op,a.cells[trial.prev[i]]
            end
            i=trial.prev[i]
        end
        if needKeys>max(0,keys-reserve) or needBombs>bombs then
            first,stand,needKeys,needBombs=a:affordable(trial.start,target,tree.cost,pass,
                max(0,keys-reserve),bombs)
        end
    end
    if (not first or needKeys+needBombs>0) and cfg.autoPocket and not m.usedFlight and not a.flying
        and player:GetCard(0)==Card.CARD_HANGED_MAN then
        local air=Arena.new(room,true)
        if air:flood(s.p.x,s.p.y,tree.cost).dist[target] then
            return {key="flight",type="use",action="flight",use="pocket"}
        end
    end
    if not first or needKeys>max(0,keys-reserve) or needBombs>bombs or not stand then return nil end
    local c=first.cell
    if first.kind=="tnt" then
        local shot=Blast.firingSquare(s,a,tree,m,c)
        if not shot and canBlast and needBombs<bombs and not m.bombed[c.i]
            and not player:HasCollectible(C.COLLECTIBLE_FAST_BOMBS)
            and not player:HasCollectible(C.COLLECTIBLE_MR_MEGA)
            and not player:HasCollectible(C.COLLECTIBLE_HOT_BOMBS) then
            local placement=Blast.fallback(s,a,tree,c)
            if placement then
                local g=node("bomb","tnt:"..c.i,placement.stand.x,placement.stand.y)
                g.rock,g.escape,g.chain=c.i,placement.exit,placement.chain
                return path(a,tree,s.p,g)
            end
        end
        if not shot then return nil end
        local g=node("breakGrid","tnt:"..shot.barrel.i,shot.stand.x,shot.stand.y,"chain")
        g.rockX,g.rockY=shot.barrel.x,shot.barrel.y
        g.barrel,g.chain,g.exit,g.flight=shot.barrel.i,shot.chain,shot.exit,shot.flight
        return path(a,tree,s.p,g)
    end
    if first.kind=="unlock" then
        local g=node("unlock","unlock:"..c.i,stand.x,stand.y)
        g.nx,g.ny=(c.x-stand.x)/40,(c.y-stand.y)/40
        return path(a,tree,s.p,g)
    end
    return obstacle(s,a,tree,player,cfg,m,c,first.kind,stand)
end

local function blockedReward(s,a,tree,room,player,cfg,m)
    local best,score
    for _,pick in ipairs(s.loot) do
        local i=a:index(pick.x,pick.y)
        if pick.variant==K.PICKUP_COLLECTIBLE and pick.price==0 and a.cells[i]
            and not tree.dist[i] and allowed(m,pick.key,s.time) then
            local take,rating=Resources.collectible(pick,s,player,cfg)
            if take and rating>=48 and (not score or rating>score) then
                local g=openRoute(s,a,tree,room,player,cfg,m,pick,true)
                if g then best,score=g,rating end
            end
        end
    end
    return best
end

-- Compare the time the player's footprint enters and leaves each tile
-- with *that tile's* retracted interval. In a wave the last group can
-- still be raised when the player needs to leave the starting square.
local function fitsWave(s,room,before,reverse,first,last,after,forecast)
    local p,b=s.p,s.build
    local dx,dy=(reverse[first].x-before.x)/40,(reverse[first].y-before.y)/40
    local count=first-last+1
    if after.x~=before.x+40*(count+1)*dx or after.y~=before.y+40*(count+1)*dy then
        -- Turns require more braking room. Only use a shared safe window.
        if forecast then return true end
        local minimum=math.ceil(40*(count+1)/b.moveSpeed)+10
        for j=first,last,-1 do
            local tile=room:GetGridEntity(reverse[j].i)
            if not tile or tile.State~=1 or tile:ToSpikes().Timeout<minimum then return false end
        end
        return true
    end
    local v=p.vx*dx+p.vy*dy
    local travel=(p.x-before.x)*dx+(p.y-before.y)*dy
    if forecast then v,travel=0,0 end
    local tick=0
    local function reach(distance)
        while travel<distance and tick<240 do
            local nextV=0.775*v+0.1125*b.moveSpeed
            travel=travel+1.456*v+0.544*nextV
            v,tick=nextV,tick+1
        end
        return tick
    end
    -- Adjacent footprint intervals overlap. Calculate all arrival times
    -- before checking the tail of the preceding tile.
    local radius=20+min(14,max(8,p.r))
    local enter,leave={},{}
    for k=1,count do
        enter[k]=reach(k*40-radius)
        if k>=2 then leave[k-1]=reach((k-1)*40+radius) end
    end
    leave[count]=reach(count*40+radius)
    local earliest,latest
    for k=1,count do
        local tile=room:GetGridEntity(reverse[first-k+1].i)
        if not tile then return false end
        local left=tile:ToSpikes().Timeout
        local open=tile.State==1 and left-60 or left
        local lo,hi=open+3-enter[k],open+56-leave[k]
        if forecast then
            -- Each interval is shorter than half a cycle. There is at most
            -- one periodic copy that can overlap the current intersection.
            if earliest then
                local shift=math.ceil((earliest-hi)/120)*120
                lo,hi=max(earliest,lo+shift),min(latest,hi+shift)
            end
            if lo>hi then return false end
            earliest,latest=lo,hi
        elseif lo>0 or hi<0 then return false end
    end
    return true
end

local function firstLane(a,trial,i)
    if not trial.dist[i] then return nil end
    local reverse={}
    while i do
        reverse[#reverse+1]=a.cells[i]
        i=trial.prev[i]
    end
    local first,last
    for j=#reverse,1,-1 do
        if reverse[j].timed then
            first,last=first or j,j
        elseif first then break end
    end
    if not first or last <= 1 then return nil end
    return reverse,first,last
end

-- Stage outside the first lane. If no departure can work in an entire
-- cycle, try one different entrance before spending that cycle waiting.
local function timedCrossing(s,a,room,tree,m,goal)
    if not a.hasTimed or not goal then return nil end
    local trial=a:flood(s.p.x,s.p.y,tree.cost,"timed")
    local i=a:index(goal.x,goal.y)
    local reverse,first,last=firstLane(a,trial,i)
    if not reverse then return nil end
    local before,after=reverse[first+1],reverse[last-1]
    if before then
        if not fitsWave(s,room,before,reverse,first,last,after,true) then
            local avoid=setmetatable({[reverse[first].i]=1000},{__index=tree.cost})
            local alt=a:flood(s.p.x,s.p.y,avoid,"timed")
            local cells,f,l=firstLane(a,alt,i)
            if cells and cells[f+1] and fitsWave(s,room,cells[f+1],cells,f,l,cells[l-1],true) then
                trial,reverse,first,last=alt,cells,f,l
                before,after=cells[f+1],cells[l-1]
            end
        end
        local stage=goalAt("stageSpikes",before)
        local far=(s.p.x-before.x)^2+(s.p.y-before.y)^2>8^2 or s.p.vx^2+s.p.vy^2>0.7
        if far then return path(a,tree,s.p,stage) end
        if not fitsWave(s,room,before,reverse,first,last,after) then
            if not m.waiting or m.waiting.i~=before.i then m.waiting={i=before.i,at=s.time} end
            if s.time-m.waiting.at>132 then return nil end
            return {type="waitSpikes",key=stage.key,action="waitSpikes"}
        end
    end
    m.waiting=nil
    m.cross={x=after.x,y=after.y,i=after.i,untilTime=s.time+90}
    return path(a,trial,s.p,goalAt("cross",after))
end

function O.plan(s,a,room,player,cfg,m,route,cost)
    local p = s.p
    if (m.tightUntil or 0)>s.time then cost.tight=true end
    local tree = a:flood(p.x,p.y,cost)
    local function access(g)
        return timedCrossing(s,a,room,tree,m,g) or openRoute(s,a,tree,room,player,cfg,m,g,false)
    end
    if m.cross then
        local d=(p.x-m.cross.x)^2+(p.y-m.cross.y)^2
        if s.time < m.cross.untilTime and d>9^2 then
            local g=path(a,a:flood(p.x,p.y,cost,"timed"),p,goalAt("cross",m.cross))
            if g then return g end
        end
        m.cross=nil
    end
    if m.escape and s.time < m.escape.untilTime then
        local g = goalAt("escape",m.escape)
        g.precise=m.escape.barrel~=nil or (m.escape.chain and #m.escape.chain>1)
        if path(a,tree,p,g) then return g end
    end
    m.escape = nil
    if s.clear and (s.ending or s.light or #a.exits>0) then route.exitRoom=route.current end
    if s.ending and allowed(m,"end:"..s.ending.id,s.time) then
        local finish=goalAt("end",s.ending,"finish")
        if cfg.route=="fast" then
            local target=path(a,tree,p,finish) or access(finish)
            if target then return target end
        end
    end
    if (not s.clear or s.greed) and #a.plates > 0 then
        local blocked
        for _,c in ipairs(a.plates) do
            local plate = goalAt("plate",c)
            if allowed(m,plate.key,s.time) then
                if path(a,tree,p,plate) then return plate end
                blocked=blocked or plate
            end
        end
        if blocked then return access(blocked) end
    end
    s.reserveKeys=route:reserveKeys(s.stage)
    local loot = lootGoal(s,a,tree,player,cfg,m)
    if loot then return loot end
    if #m.ratings > 0 then
        local reward = blockedReward(s,a,tree,room,player,cfg,m)
        if reward then return reward end
    end
    if s.roomType == R.ROOM_BOSS and s.time - m.clearAt < 28 then return nil end
    local exit,blockedExit = exitGoal(s,a,tree,player,cfg,m)
    local choices = route:choices(room,player,s,cfg)
    local door = choices[1]
    if s.ending and allowed(m,"end:"..s.ending.id,s.time) then
        local target=goalAt("end",s.ending,"finish")
        local finish=path(a,tree,p,target) or access(target)
        if finish then return finish end
    end
    if door and (door.action == "angel" or door.action == "devil") and path(a,tree,p,door) then return door end
    if exit then return reenterExit(s,a,tree,m,exit,m.fromDeal or route.previous==-1) end
    if blockedExit then
        local way=access(blockedExit)
        if way then return way end
    end
    local reserve = (s.stage==6 and 5) or (s.stage==5 and 4) or (s.stage==4 and 2) or 0
    local surplus=player:HasGoldenBomb() or player:GetNumBombs()>reserve
    if #a.rocks > 0 and (s.build.fragile or player:GetSoulHearts() < 6) then
        if cfg.autoPocket and player:GetCard(0) == Card.RUNE_HAGALAZ and not m.crushed then
            return {type="use",key="rune",action="rocks",use="pocket"}
        end
        if surplus or s.build.fragile then
            for _,rock in ipairs(a.rocks) do
                local g = obstacle(s,a,tree,player,cfg,m,rock,"bomb")
                if g and g.distance < 420 then return g end
            end
        end
    end
    if s.roomType == R.ROOM_BOSS and s.time - m.clearAt < 48 then return nil end
    if door and door.depth >= 2 and cfg.autoPocket and not m.teleported then
        local card = player:GetCard(0)
        if (door.action == "boss" and card == Card.CARD_EMPEROR and s.roomType ~= R.ROOM_BOSS)
            or (door.action == "treasure" and card == Card.CARD_STARS and s.roomType ~= R.ROOM_TREASURE) then
            return {type="use",key="tele",action=door.action,use="pocket"}
        end
    end
    if door and path(a,tree,p,door) then return door end
    if door then
        for _,alt in ipairs(choices) do
            if alt.dest==door.dest and alt.slot~=door.slot and alt.action==door.action
                and path(a,tree,p,alt) then return alt end
        end
        local way=access(door)
        if way then return way end
    end
    for _,alt in ipairs(choices) do
        if alt.action ~= "return" and path(a,tree,p,alt) then return alt end
    end
    -- Some rooms deliberately force a spike crossing. Only permit that
    -- after all normal paths and means of opening a path have failed.
    if door and (not s.build.fragile or p.inv > 10 or s.mantle) then
        local riskPath = path(a,a:flood(p.x,p.y,cost,true),p,door)
        if riskPath then return riskPath end
    end
    if door and not s.urgent then route:fail(door.key,s.time) end
    for _,alt in ipairs(choices) do if path(a,tree,p,alt) then return alt end end
end
return O
