local Resources = include("speedrun_ai.resources")
local Blast = include("speedrun_ai.blast")
local Arena = include("speedrun_ai.arena")
local Crossing = include("speedrun_ai.crossing")
local O = {}
local R,K,C,G = RoomType,PickupVariant,CollectibleType,GridEntityType
local max,min,abs,sqrt = math.max,math.min,math.abs,math.sqrt

local function protect(p)
    local v = p.variant
    if (v==K.PICKUP_LOCKEDCHEST or v==K.PICKUP_MEGACHEST or v==K.PICKUP_OLDCHEST or v==K.PICKUP_REDCHEST)
        and p.sub==ChestSubType.CHEST_OPENED then return false end
    return p.price ~= 0 or p.group ~= 0 or v == K.PICKUP_COLLECTIBLE or v == K.PICKUP_TRINKET
        or v==K.PICKUP_OLDCHEST or v==K.PICKUP_HAUNTEDCHEST or v==K.PICKUP_ETERNALCHEST
        or v == K.PICKUP_SPIKEDCHEST or v == K.PICKUP_MIMICCHEST or v == K.PICKUP_LOCKEDCHEST or v==K.PICKUP_REDCHEST
        or v == K.PICKUP_TAROTCARD or v == K.PICKUP_PILL or v == K.PICKUP_MEGACHEST
end

-- 7J0C DX4H t256. Stopping fire at close range cannot recall a tear
-- already travelling toward TNT. Check the closest pass on this update.
local function ignition(c,h)
    local dx,dy=c.x-h.x,c.y-h.y
    local speed=h.vx^2+h.vy^2
    if speed<0.25 then return end
    local t=(dx*h.vx+dy*h.vy)/speed
    if t>=0 and t<=16 and (dx-t*h.vx)^2+(dy-t*h.vy)^2<(21+h.r)^2 then
        return max(0,t-2-(21+h.r)/sqrt(speed))
    end
end

local function warnBlast(s,c)
    local first=math.huge
    for _,h in ipairs(s.tears or {}) do first=min(first,ignition(c,h) or math.huge) end
    for _,h in ipairs(s.hazards) do
        if h.hazard=="shot" then first=min(first,ignition(c,h) or math.huge) end
    end
    if first<math.huge then
        s.hazards[#s.hazards+1]={x=c.x,y=c.y,vx=0,vy=0,r=87,hazard="landing",
            weight=1.7,safeFor=first,expires=first+9}
        if (s.p.x-c.x)^2+(s.p.y-c.y)^2<170^2 then s.urgent=true end
    end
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
    if s.slows then
        cost.slow={}
        for _,h in ipairs(s.slows) do cost.slow[a:index(h.x,h.y)]=true end
    end
    for _,h in ipairs(s.avoid) do
        local i = a:index(h.x,h.y)
        local high = h.hazard == "exit" or h.hazard == "slot" or h.hazard == "fire" or h.hazard=="pitfall"
        if high then guard(h,h.r) else cost[i]=max(cost[i] or 0,16) end
    end
    for _,p in ipairs(s.loot) do
        if protect(p) then
            local h=guard(p,17)
            h.pedestal=p.variant==K.PICKUP_COLLECTIBLE or p.price~=0 or p.group~=0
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
                warnBlast(s,c)
            end
        end
    end
    if s.attackWindows and not s.build.immune and (a.hasTnt or #s.tnt>0) and (#s.bombs>0 or s.explosions) then
        local seenChain={}
        local function propagate(src,safeFor)
            local chain=Blast.chain(s,a,src,114)
            if #chain<=1 then return end
            for k=2,#chain do
                local c=chain[k]
                local key=c.i or c.id
                if key and not seenChain[key] then
                    seenChain[key]=true
                    local center=c.i or a:index(c.x,c.y)
                    for row=-2,2 do
                        for col=-2,2 do
                            local idx=center+row*a.width+col
                            local cell=a.cells[idx]
                            if cell and (cell.x-c.x)^2+(cell.y-c.y)^2<94^2 then
                                cost[idx]=max(cost[idx] or 0,48)
                            end
                        end
                    end
                    s.hazards[#s.hazards+1]={x=c.x,y=c.y,vx=0,vy=0,r=88,
                        hazard="blast",weight=1.65,safeFor=safeFor}
                    if (s.p.x-c.x)^2+(s.p.y-c.y)^2<(132+10*s.build.moveSpeed)^2 then
                        s.urgent,s.bombAlert=true,true
                    end
                end
            end
        end
        for _,ex in ipairs(s.explosions or {}) do propagate(ex,0) end
        for _,b in ipairs(s.bombs) do
            propagate(b,max(0,26-(b.age or 30)))
        end
    end
    if not s.fight and s.attackWindows then
        for _,h in ipairs(s.hazards) do
            if h.anchorX and h.hazard=="body" then
                local center=a:index(h.anchorX,h.anchorY)
                for row=-2,2 do
                    for col=-2,2 do
                        local idx=center+row*a.width+col
                        local cell=a.cells[idx]
                        if cell and (cell.x-h.anchorX)^2+(cell.y-h.anchorY)^2<76^2 then
                            cost[idx]=max(cost[idx] or 0,18)
                        end
                    end
                end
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

local function lootGoal(s,a,tree,player,cfg,m,destination)
    local best,choice = -math.huge,nil
    local top, rerollable = 0, false
    local offers={}
    local back,direct
    m.ratings = {}
    for _,p in ipairs(s.loot) do
        local i = a:index(p.x,p.y)
        local d = tree.dist[i]
        local detour
        local penny=s.stage>=5 and p.variant==K.PICKUP_COIN and p.sub==CoinSubType.COIN_PENNY
        if cfg.route=="fast" and d and (p.variant==K.PICKUP_COLLECTIBLE or penny and destination) then
            -- Share one reverse flood across offers and charge just the
            -- extra walk to the intended exit.
            if destination and not back then
                direct=tree.dist[a:index(destination.x,destination.y)]
                if direct then back=a:flood(destination.x,destination.y,tree.cost,nil,nil,true) end
            end
            local extra=back and back.dist[i] and max(0,d+back.dist[i]-direct)
            if extra or not penny then detour=(extra or d)*40/s.build.moveSpeed end
        end
        local value,score,reason,estimate=Resources.pickup(p,s,player,cfg,detour)
        if score then
            local rating={x=p.x,y=p.y,score=score,reason=reason,id=p.id,estimate=estimate}
            if value and not d then rating.reason="路线受阻" end
            if cfg.logDecisions then
                m.advice=m.advice or {}
                local status=not value and "skip" or (d and "eligible" or "blocked")
                local msg=("[Speedrun AI] Item %d price %d score %d %s %s at=%.0f,%.0f coins=%d keys=%d bombs=%d"):format(
                    p.sub,p.price,score,status,rating.reason,p.x,p.y,
                    player:GetNumCoins(),player:GetNumKeys(),player:GetNumBombs())
                if m.advice[p.key]~=msg then
                    local detail=estimate and (" net=%d combat=%d survival=%d detour=%d acquisition=%d risk=%d"):format(
                        estimate.net,estimate.combat,estimate.survival,estimate.detour,estimate.acquisition,estimate.risk) or ""
                    local identity=p.probeKey and (" key="..p.probeKey.." group="..(p.group or 0)) or ""
                    Isaac.DebugString(msg..detail..identity)
                    -- Hand the recorder the actual estimate input, not a rounded HUD value.
                    -- It runs inside the protected recorder callback only on a changed offer.
                    p.sampleOffer={detour=detour,accepted=value~=nil}
                    m.advice[p.key]=msg
                end
            end
            m.ratings[#m.ratings+1] = rating
            if p.price==0 and (p.sub==C.COLLECTIBLE_POLAROID or p.sub==C.COLLECTIBLE_NEGATIVE) then
                top=100
            elseif p.price == 0 and d and allowed(m,p.key,s.time) then
                -- A rejected active has a comparison score but cannot
                -- improve this loadout. It must not veto an available D6.
                rerollable,top = true,max(top,value and score or 0)
            end
        end
        -- Newly spawned boss drops may be untouchable for ~20 ticks.
        -- Approach now instead of walking into the next floor by mistake.
        local important=score and (score>=60 or p.price==0 and value~=nil) or p.variant==K.PICKUP_HEART and s.build.fragile
            or p.variant==K.PICKUP_KEY and s.reserveKeys>0 and player:GetNumKeys()==0
        if p.probeKey then
            p.score,p.reason=score,reason
            if not value then p.decision="REJECT"
            elseif p.wait>(score and 60 or 30) then p.decision="WAIT"
            elseif not d then p.decision="BLOCKED"
            elseif d>=40 and not important then p.decision="DISTANCE"
            elseif not allowed(m,p.key,s.time) then p.decision="COOLDOWN"
            else p.decision="CANDIDATE" end
        end
        if value and p.wait <= (score and 60 or 30) and d and (d<40 or important) and allowed(m,p.key,s.time) then
            offers[#offers+1]={pick=p,d=d,reason=reason,value=value,score=score,important=important,estimate=estimate}
        end
    end
    local purchase=Resources.shopping(offers,player:GetNumCoins(),s,player,cfg)
    for _,offer in ipairs(offers) do
        local p=offer.pick
        if p.price<=0 or purchase==offer then
            local value,score,d,reason=offer.value,offer.score,offer.d,offer.reason
            local penalty=score and 1.2 or 3.5
            if p.variant==K.PICKUP_COIN and value>=50 then penalty=2.5 end
            local priority = value - min(offer.important and 46 or 90,d*penalty)
            if p.group ~= 0 then priority = value - d*0.07 end
            if p.price>0 and priority>10 then priority=priority-3 end
            if p.price==0 and p.variant==K.PICKUP_COIN and s.roomType==R.ROOM_SHOP then priority=priority+85 end
            if p.price==0 and p.variant==K.PICKUP_HEART and s.build.fragile and value>=100 then priority=priority+64 end
            if m.key == p.key then priority = priority+3 end
            if p.probeKey then p.priority=priority end
            if priority > best and priority > 10 then
                best = priority
                choice = node("pickup",p.key,p.x,p.y,score and "itemPickup" or "loot")
                choice.entity,choice.reason,choice.price = p.id,reason,p.price
            end
        elseif p.probeKey then p.decision="BUDGET" end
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
-- approach again. A newly spawned ending chest can likewise sit under
-- the player without activating (GZA0 BMWS, t16691 to t16758).
local function reenterExit(s,a,tree,m,g,fromDeal)
    if g.type~="exit" and not (g.type=="end" and s.ending.variant==K.PICKUP_BIGCHEST) then return g end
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
    -- The foot can push a live bomb into the retreat. If another enemy
    -- can redirect the retreat, or we are already on the outer edge,
    -- keep the bomb and use the full escape lane.
    if not s.build.immune then
        if math.abs(p.x-320)>96 or math.abs(p.y-280)>70 or s.incoming then return nil end
        for _,f in ipairs(s.foes) do
            if f.type~=EntityType.ENTITY_MOM and f.d<190 then return nil end
        end
    end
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
    -- A just-placed charge has time to move away from it. Match it at
    -- placement, never extend this allowance to another nearby explosion.
    if not e.id and e.started and s.time-e.started<=3 and #s.bombs==1 then
        local b=s.bombs[1]
        if not b.hunter and not b.fetus and b.age<=3 and (p.x-b.x)^2+(p.y-b.y)^2<42^2 then
            e.id=b.id
        end
    end
    if s.incoming and e.id then
        for _,b in ipairs(s.bombs) do
            if b.id==e.id then b.safeFor=max(0,26-(s.time-e.started)) end
        end
    end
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

-- A breakable can divide two timed lanes. Only the hypothetical route may
-- cross both. The firing position must be reachable on ordinary safe ground.
local function clearSpikeLane(s,a,tree,pass,target)
    local shoot={}
    for i,op in pairs(pass) do
        if op.kind=="breakGrid" and op.cell.kind==G.GRID_POOP then shoot[i]=op end
    end
    if not next(shoot) then return nil end
    local trial=a:flood(s.p.x,s.p.y,tree.cost,"timed",shoot)
    local i=trial.dist[target] and target
    local rock
    while i and i~=trial.start do
        if shoot[i] then rock=shoot[i].cell end
        i=trial.prev[i]
    end
    if not rock then return nil end
    local best,dist=nil,math.huge
    for _,dir in ipairs(a.dirs) do
        for n=1,math.floor(s.build.range/40) do
            local j=rock.i+n*dir
            local c=a.cells[j]
            if not c or c.shot or (tree.cost[j] or 0)>=1000 then break end
            if not c.spikes and not c.trap and not c.blocked and not tree.cost[j]
                and tree.dist[j] and tree.dist[j]<dist then
                best,dist=c,tree.dist[j]
            end
        end
    end
    if not best then return nil end
    local g=node("breakGrid","breakGrid:"..rock.i,best.x,best.y)
    g.rockX,g.rockY=rock.x,rock.y
    g.precise,g.ranged=true,true
    return path(a,tree,s.p,g)
end

local function takeLane(s,a,tree,m,lane,before)
    local stage=goalAt("stageSpikes",before)
    if not lane.ready then
        m.waiting=nil
        return path(a,tree,s.p,stage)
    end
    if lane.wait>0 then
        if not m.waiting or m.waiting.i~=before.i then m.waiting={i=before.i,at=s.time} end
        local clock=m.spikeClock
        if s.time-m.waiting.at>(clock.safe or 60)+(clock.raised or 60)+12 then return nil end
        return {type="waitSpikes",key=stage.key,action="waitSpikes"}
    end
    local after=lane.after
    m.waiting=nil
    m.cross={x=after.x,y=after.y,i=after.i,untilTime=s.time+lane.duration+16,power=lane.power}
    return path(a,a:flood(s.p.x,s.p.y,tree.cost,"timed"),s.p,goalAt("cross",after))
end

-- A takeover can start on a raised tile. Exit to the first safe square.
-- For bends without a straight crossing, require a shared open interval.
local function bentLane(s,a,room,tree,m,target,plateLanes)
    local trial=a:flood(s.p.x,s.p.y,tree.cost,"timed")
    if not trial.dist[target] then return nil end
    local reverse,i={},target
    while i do
        reverse[#reverse+1]=a.cells[i]
        i=trial.prev[i]
    end
    local first,last
    for j=#reverse,1,-1 do
        if reverse[j].timed then first,last=first or j,j
        elseif first then break end
    end
    if not first or last<=1 then return nil end
    local before,after=reverse[first+1],reverse[last-1]
    local duration=math.ceil(40*(first-last+2)/s.build.moveSpeed)+10
    if before then
        if abs(after.x-before.x)+abs(after.y-before.y)==40*(first-last+2)
            and (after.x==before.x or after.y==before.y) then
            -- 1.703 has a straight crossing to an island followed by two
            -- bends into a plate. The complete straight-edge graph cannot
            -- reach the plate. Use its checked first leg and replan there.
            if plateLanes then
                for _,lane in ipairs(plateLanes[before.i] or {}) do
                    if lane.after.i==after.i then return takeLane(s,a,tree,m,lane,before) end
                end
            end
            return nil
        end
        local stage=goalAt("stageSpikes",before)
        if (s.p.x-before.x)^2+(s.p.y-before.y)^2>8^2 or s.p.vx^2+s.p.vy^2>0.7 then
            return path(a,tree,s.p,stage)
        end
        local route={before}
        for j=first,last,-1 do route[#route+1]=reverse[j] end
        route[#route+1]=after
        local crossing=Crossing.bend(s,a,m,route,tree.cost)
        if crossing then
            m.waiting=nil
            return crossing
        end
        for j=first,last,-1 do
            local tile=room:GetGridEntity(reverse[j].i)
            local spikes=tile and tile.State==1 and tile:ToSpikes()
            if not spikes or (spikes.Timeout or 0)<duration then
                if not m.waiting or m.waiting.i~=before.i then m.waiting={i=before.i,at=s.time} end
                local clock=m.spikeClock
                if s.time-m.waiting.at>(clock.safe or 60)+(clock.raised or 60)+12 then return nil end
                return {type="waitSpikes",key=stage.key,action="waitSpikes"}
            end
        end
    end
    m.waiting=nil
    m.cross={x=after.x,y=after.y,i=after.i,untilTime=s.time+duration+16}
    return path(a,trial,s.p,goalAt("cross",after))
end

-- Search a hypothetical route without mutating the live grid. A rock is
-- eligible only if removing it is part of a complete route we can afford.
-- Execute just the first obstacle, then look at the actual room again.
local function openRoute(s,a,tree,room,player,cfg,m,goal,optional)
    local target=a:index(goal.x,goal.y)
    if tree.dist[target] or not a.cells[target] or a.cells[target].wall then return nil end
    local keys=player:HasGoldenKey() and math.huge or player:GetNumKeys()
    local bombs=player:HasGoldenBomb() and math.huge or player:GetNumBombs()
    -- A free angel pedestal is already on offer. Don't give it up for a
    -- hypothetical later treasure room. Still budget every lock on the path.
    local angel=optional and s.roomType==R.ROOM_ANGEL and goal.price==0
    local reserve=goal.keyCost or ((goal.locked or (optional and not angel)) and 1 or 0)
    local function worthTrip(distance,risk)
        if not optional or cfg.route~="fast" then return true end
        local take,_,reason,estimate=Resources.collectible(goal,s,player,cfg,distance*40/s.build.moveSpeed,risk)
        for _,rating in ipairs(m.ratings) do
            if rating.id==goal.id then rating.reason,rating.estimate=reason,estimate end
        end
        return take~=nil
    end
    local lanes
    if a.hasTimed then
        lanes=Crossing.edges(s,a,room,m,tree.cost)
        while next(lanes) do
            local lane,stand,_,_,distance=a:affordable(tree.start,target,tree.cost,{},0,0,lanes)
            if not lane then break end
            if not worthTrip(distance,s.build.fragile and 48 or 12) then return nil end
            local g=takeLane(s,a,tree,m,lane,stand)
            if g then return g end
            lane.rejected={[stand.i]=true}
        end
    end
    local canShoot=not s.build.risky and not s.build.remote
    local canBlast=canBomb(player,cfg) and #s.bombs==0
    local pass={}
    local function add(c,kind,cost)
        local i=c.i or a:index(c.x,c.y)
        -- A lock can report wall collision. It stays physically blocked;
        -- only the paid route search may cross a confirmed interior lock.
        if not a.cells[i] or (a.cells[i].wall and kind~="unlock")
            or not allowed(m,kind..":"..(c.i or c.id),s.time) then return end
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
    local function flight()
        if cfg.autoPocket and not m.usedFlight and not a.flying
            and player:GetCard(0)==Card.CARD_HANGED_MAN then
            local air=Arena.new(room,true)
            if air:flood(s.p.x,s.p.y,tree.cost).dist[target] then
                return {key="flight",type="use",action="flight",use="pocket"}
            end
        end
    end
    local function execute(first,stand,needBombs,previous)
        if first.kind=="cross" then return takeLane(s,a,tree,m,first,stand) end
        local c=first.cell
        if first.kind=="tnt" then
            local shot=Blast.firingSquare(s,a,tree,m,c,previous)
            if previous and not shot then return nil end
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
            g.routeKey,g.entry=goal.key,c.i
            g.rockX,g.rockY=shot.barrel.x,shot.barrel.y
            g.barrel,g.chain,g.exit,g.flight=shot.barrel.i,shot.chain,shot.exit,shot.flight
            return path(a,tree,s.p,g)
        end
        if first.kind=="unlock" then
            local g=node("unlock","unlock:"..c.i,stand.x,stand.y)
            g.lockIndex=c.i
            g.nx,g.ny=(c.x-stand.x)/40,(c.y-stand.y)/40
            return path(a,tree,s.p,g)
        end
        return obstacle(s,a,tree,player,cfg,m,c,first.kind,stand)
    end

    -- FXSY XL42, 1.778. Walking to the firing square for the right
    -- barrel makes the left route shorter and vice versa. Revalidate the
    -- current route first, including its firing square and escape path.
    -- A newly open direct path, changed goal or failed shot cancels it.
    local previous=m.goal
    if previous and previous.barrel and previous.routeKey==goal.key
        and allowed(m,previous.key,s.time) and not s.urgent and not s.incoming then
        local entry=pass[previous.entry]
        if entry and entry.kind=="tnt" then
            local first,stand,k,b,distance=a:affordable(tree.start,target,tree.cost,pass,
                max(0,keys-reserve),bombs,lanes,entry)
            if first==entry and worthTrip(distance,k*12+b*24) then
                local g=execute(first,stand,b,previous)
                if g then return g end
            end
        end
    end

    -- A complete geometric path may have no safe retreat from its first
    -- rock. Reject that approach only, then search the remaining ones.
    while next(pass) do
        local first,stand,k,b,distance=a:affordable(tree.start,target,tree.cost,pass,
            max(0,keys-reserve),bombs,lanes)
        if not first or not stand then break end
        if not worthTrip(distance,k*12+b*24) then return nil end
        if k+b>0 then
            local air=flight()
            if air then return air end
        end
        local g=execute(first,stand,b)
        if g then return g end
        first.rejected=first.rejected or {}
        first.rejected[stand.i]=true
    end
    if a.hasTimed and canShoot and not s.build.melee then
        local shot=clearSpikeLane(s,a,tree,pass,target)
        if shot then return shot end
    end
    if a.hasTimed then
        local g=bentLane(s,a,room,tree,m,target,goal.type=="plate" and lanes)
        if g then return g end
    end
    return flight()
end

local function blockedReward(s,a,tree,player,cfg,m,access)
    local ranked={}
    for _,pick in ipairs(s.loot) do
        local i=a:index(pick.x,pick.y)
        if pick.variant==K.PICKUP_COLLECTIBLE and pick.price==0 and a.cells[i]
            and not tree.dist[i] and allowed(m,pick.key,s.time) then
            local take,rating=Resources.collectible(pick,s,player,cfg)
            if take and rating>=48 then
                ranked[#ranked+1]={pick=pick,score=rating}
            end
        end
    end
    -- Planning a crossing commits to its lane. Try the best eligible
    -- pedestal first and stop as soon as one complete route is available.
    table.sort(ranked,function(x,y)
        if x.score~=y.score then return x.score>y.score end
        return x.pick.id<y.pick.id
    end)
    for _,offer in ipairs(ranked) do
        local way=access(offer.pick,true)
        if way then return way end
    end
end

function O.plan(s,a,room,player,cfg,m,route,cost)
    local p = s.p
    if (m.tightUntil or 0)>s.time then cost.tight=true end
    local tree = a:flood(p.x,p.y,cost)
    local function access(g,optional)
        return openRoute(s,a,tree,room,player,cfg,m,g,optional)
    end
    -- A safe dry detour can still be slower than an open timed gate.
    -- Only compare when the grid path actually goes out of its way.
    local function shortcut(g)
        if not a.hasTimed or s.build.fragile or not g or not g.distance then return g end
        local direct=abs(p.x-g.x)+abs(p.y-g.y)
        if g.distance-direct<100 then return g end
        local lanes=Crossing.edges(s,a,room,m,cost)
        if next(lanes) then
            local lane,stand,_,_,d=a:affordable(tree.start,a:index(g.x,g.y),cost,{},0,0,lanes)
            if lane and d*40+40<g.distance then return takeLane(s,a,tree,m,lane,stand) or g end
        end
        return g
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
    local function endingGoal()
        local finish=goalAt("end",s.ending,"finish")
        local g=path(a,tree,p,finish) or access(finish)
        if g then return reenterExit(s,a,tree,m,g,false) end
    end
    local canFinish=s.ending and allowed(m,"end:"..s.ending.id,s.time)
    if cfg.route=="fast" and canFinish then
        local ending=endingGoal()
        if ending then return ending end
    end
    if (not s.clear or s.greed) and #a.plates > 0 then
        local blocked
        for _,c in ipairs(a.plates) do
            local plate = goalAt("plate",c)
            if allowed(m,plate.key,s.time) then
                if path(a,tree,p,plate) then return shortcut(plate) end
                blocked=blocked or plate
            end
        end
        if blocked then return access(blocked) end
    end
    s.reserveKeys=route:reserveKeys(s.stage)
    -- From the last normal treasure floor onward reserveKeys is nonzero
    -- only while there is an unvisited treasure room on the current map.
    s.build.treasureAhead=s.reserveKeys>0
    local choices = route:choices(room,player,s,cfg)
    local door = choices[1]
    local loot = lootGoal(s,a,tree,player,cfg,m,s.ending or a.exits[1] or s.light or door)
    if loot then return loot end
    if #m.ratings > 0 then
        local reward = blockedReward(s,a,tree,player,cfg,m,access)
        if reward then return reward end
    end
    if s.roomType == R.ROOM_BOSS and s.time - m.clearAt < 28 then return nil end
    local exit,blockedExit = exitGoal(s,a,tree,player,cfg,m)
    if canFinish and cfg.route~="fast" then
        local ending=endingGoal()
        if ending then return ending end
    end
    if door and (door.action == "angel" or door.action == "devil") and path(a,tree,p,door) then return door end
    if exit then
        local g=reenterExit(s,a,tree,m,exit,m.fromDeal or route.previous==-1)
        return g==exit and shortcut(g) or g
    end
    if blockedExit then
        local way=access(blockedExit)
        if way then return way end
    end
    local reserve = (s.stage==6 and 5) or (s.stage==5 and 4) or (s.stage==4 and 2) or 0
    local surplus=player:HasGoldenBomb() or player:GetNumBombs()>reserve
    -- A dying boss can still emit a volley after its last target vanishes.
    -- Wait for the engine clear before taking an optional rock detour.
    if s.clear and #a.rocks > 0 and (s.build.fragile or player:GetSoulHearts() < 6) then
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
    if door and path(a,tree,p,door) then return shortcut(door) end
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
    if door then
        local tried={[door.slot]=true}
        for _,alt in ipairs(choices) do
            if alt.action~="return" and not tried[alt.slot] then
                tried[alt.slot]=true
                local way=access(alt)
                if way then return way end
            end
        end
    end
    -- Never turn a missing countdown into permission to run over timed
    -- spikes. Retry on dry ground for one cycle before asking for a detour.
    if door and a.hasTimed and a.cells[tree.start] and not a.cells[tree.start].timed then
        local timed=a:flood(p.x,p.y,cost,"timed")
        local target=a:index(door.x,door.y)
        if timed.dist[target] then
            local clock=m.spikeClock or {}
            if not m.waiting or m.waiting.i~=tree.start then m.waiting={i=tree.start,at=s.time} end
            if s.time-m.waiting.at<=(clock.safe or 60)+(clock.raised or 60)+12 then
                return {type="waitSpikes",key=door.key,action="waitSpikes"}
            end
        end
    end
    -- Preserve the last resort for rooms with unavoidable fixed spikes.
    if door and (not s.build.fragile or p.inv > 10 or s.mantle) then
        local riskPath = path(a,a:flood(p.x,p.y,cost,a.hasTimed and "fixed" or true),p,door)
        if riskPath then return riskPath end
    end
    if door and not s.urgent then route:fail(door.key,s.time) end
    for _,alt in ipairs(choices) do if path(a,tree,p,alt) then return alt end end
end
return O
