-- Moving spike blocks follow the outline of a solid island even after the
-- doors open. Forecast the corners rather than extending a tangent forever.
local Patrol={}
local Sipp=include("speedrun_ai.sipp")
local abs,min,max,sqrt,floor=math.abs,math.min,math.max,math.sqrt,math.floor
local horizon=32
local function sign(n) return n<0 and -1 or 1 end
local function solid(c) return not c or c.shot end

local function forecast(h,a,previous,marker,isSolid)
    isSolid=isSolid or solid
    local x,y,vx,vy=h.x,h.y,h.vx,h.vy
    local dx,dy=0,0
    if marker then dx,dy=marker.dx,marker.dy
    elseif abs(vx)>abs(vy) then dx=sign(vx) else dy=sign(vy) end
    if vx*vx+vy*vy<0.1 and previous then dx,dy=previous.dx,previous.dy end
    local c=marker and marker.cell or a.cells[a:index(x,y)]
    if not c then return end
    local forward=dx+dy*a.width
    local side=1
    local fast=h.fastRoll
    local drag,drive=fast and 0.68 or 0.6,fast and 3.4 or 3
    local track={dx=dx,dy=dy,side=side}
    local px,py={},{}
    h.pathX,h.pathY=px,py
    local past=(x-c.x)*dx+(y-c.y)*dy
    if not marker and past>0.5 and (past>2.5 or abs(vx*dx+vy*dy)>5 or abs(vy*dx-vx*dy)>0.6)
        and not isSolid(a.cells[c.i+forward]) then
        c=a.cells[c.i+forward]
    end
    for t=1,horizon do
        local remain=(c.x-x)*dx+(c.y-y)*dy
        local turn=0
        if remain<=9.5 then
            local inward=side*(-dy+dx*a.width)
            if not isSolid(a.cells[c.i+inward]) then turn=side
            elseif isSolid(a.cells[c.i+forward]) then turn=-side end
        end
        local brake=turn~=0 and remain>1 and abs(vx*dx+vy*dy)>5
        if brake then
            vx,vy=drag*vx,drag*vy
        else
            if turn~=0 then
                dx,dy=-turn*dy,turn*dx
                forward=dx+dy*a.width
            end
            if turn~=0 or remain<7.5 then
                local nextCell=a.cells[c.i+forward]
                if not isSolid(nextCell) then c=nextCell end
            end
            vx,vy=vx*drag+drive*dx,vy*drag+drive*dy
            if dx==0 then vx=fast and vx*0.6+(c.x-x)*0.32 or vx+(c.x-x)*0.42 end
            if dy==0 then vy=fast and vy*0.6+(c.y-y)*0.32 or vy+(c.y-y)*0.42 end
        end
        x,y=x+vx,y+vy
        px[t],py[t]=x,y
    end
    return track
end

-- Guts roll clockwise around rocks AND pits. The NPC supplies the next
-- grid centre, except for one braking tick when I1 already points out of
-- the corner. Reject unknown paths rather than inventing an island.
local rollDirs={{0,1},{1,0},{0,-1},{-1,0}}
local function rollSolid(c) return solid(c) or c.kind==GridEntityType.GRID_PIT end
function Patrol.roll(h,a,old)
    local dir=rollDirs[h.roll+1]
    local dx,dy=dir[1],dir[2]
    local x,y=h.markerX,h.markerY
    if h.braking then
        local c=a.cells[a:index(h.x,h.y)]
        if not c or x~=0 or y~=0 then return end
        x,y=c.x+40*dx,c.y+40*dy
    end
    local c=a.cells[a:index(x,y)]
    local forward,inside=dx+dy*a.width,-dy+dx*a.width
    local along=(x-h.x)*dx+(y-h.y)*dy
    if rollSolid(c) or x~=c.x or y~=c.y or along<0 or along>48
        or abs((x-h.x)*dy-(y-h.y)*dx)>10 or h.vx^2+h.vy^2>11^2 then return end
    if not rollSolid(a.cells[c.i+inside]) and not rollSolid(a.cells[c.i-forward+inside]) then return end
    -- A higher-HP roller in 0EEL 13BZ cruises at 10.6. Require two
    -- matching samples and carry the estimate through one short corner.
    -- A single knockback or a gap in observations is insufficient.
    if old and old.type==h.type then
        local speed=h.vx*dx+h.vy*dy
        if speed>8.2 and old.vx*dx+old.vy*dy>8.2
            and (h.x-old.x-h.vx)^2+(h.y-old.y-h.vy)^2<4 then
            h.fastRoll=7
        elseif old.fastRoll and old.fastRoll>1 then
            h.fastRoll=old.fastRoll-1
        end
    end
    if not h.fastRoll and h.vx^2+h.vy^2>8^2 then return end
    forecast(h,a,nil,{dx=dx,dy=dy,cell=c},rollSolid)
end

function Patrol.prepare(s,a,m,cost)
    local old=m.traps or {}
    m.traps={}
    m.flow=m.flow or {}
    cost.flow=m.flow
    cost.against=s.build.moveSpeed<8 and 18 or 4
    for _,h in ipairs(s.patrols) do
        m.traps[h.id]=forecast(h,a,old[h.id])
        if h.pathX then
            for t=1,horizon,3 do
                local x,y=h.pathX[t],h.pathY[t]
                if (x-s.p.x)^2+(y-s.p.y)^2<(124+6*s.build.moveSpeed)^2 then s.nearPatrol=true end
                local i=a:index(x,y)
                cost[i]=max(cost[i] or 0,0.75)
                local dx,dy=h.pathX[t+1]-x,h.pathY[t+1]-y
                -- Travelling against the stream in a one-cell corridor can
                -- take longer than the gap between successive blocks.
                if abs(dx)>5 and solid(a.cells[i-a.width]) and solid(a.cells[i+a.width]) then
                    m.flow[i]=sign(dx)
                elseif abs(dy)>5 and solid(a.cells[i-1]) and solid(a.cells[i+1]) then
                    m.flow[i]=sign(dy)*a.width
                end
            end
        end
    end
end

local directions={{0,0}}
for j=0,7 do
    directions[j+2]={math.cos(j*math.pi/4),math.sin(j*math.pi/4)}
end

local function remaining(a,field,i,x,y,g)
    local d=field.dist[i]
    if not d then return math.huge end
    local c,n=a.cells[i],a.cells[field.prev[i]]
    if not n then return sqrt((g.x-x)^2+(g.y-y)^2) end
    return 40*d+((x-c.x)*(c.x-n.x)+(y-c.y)*(c.y-n.y))/40
end

-- Relative motion over one tick. A fast player and a block approaching
-- diagonally can touch even when both sampled endpoints are clear.
function Patrol.gap2(h,t,x,y,tx,ty)
    local ax=x-(h.pathX and h.pathX[t-1] or h.x)
    local ay=y-(h.pathY and h.pathY[t-1] or h.y)
    local dx=tx-(h.pathX and h.pathX[t] or h.x)-ax
    local dy=ty-(h.pathY and h.pathY[t] or h.y)-ay
    local f=max(0,min(1,-(ax*dx+ay*dy)/max(0.001,dx*dx+dy*dy)))
    return (ax+f*dx)^2+(ay+f*dy)^2
end

-- Pick an intermediate destination inside the forecast. Reserve time
-- for a wait or a detour. The controller checks acceleration and braking
-- separately and discards the plan on the next live observation.
function Patrol.guide(s,a,cost,tree,start,goal,reverse)
    local stride=math.ceil(40/s.build.moveSpeed)
    local budget=max(1,horizon//stride-2)
    local target=goal
    if reverse then
        target=start
        for _=1,budget do
            if not tree.prev[target] then break end
            target=tree.prev[target]
        end
    else
        local path={}
        while target and target~=start do
            path[#path+1]=target
            target=tree.prev[target]
        end
        if not target then return end
        target=path[max(1,#path-budget+1)]
    end
    if not target or target==start then return end
    local function allowed(i)
        local c=a.cells[i]
        return not c.blocked and not c.spikes and not c.trap and (i==start or (cost[i] or 0)<10)
    end
    local radius=min(15,max(8,s.p.r))+4
    local function clear(i,j,t,u)
        local c,d=a.cells[i],a.cells[j]
        local x,y=c.x,c.y
        if i~=j and cost.guards and #cost.guards>0 and
            not a:walkable(x,y,d.x,d.y,s.p.r,cost) then return false end
        local steps=max(1,u-t)
        local dx,dy=(d.x-x)/steps,(d.y-y)/steps
        for _,h in ipairs(s.patrols) do
            local rr=(h.r+radius)^2
            if t==u then
                local hx,hy=h.pathX and h.pathX[t] or h.x,h.pathY and h.pathY[t] or h.y
                if (x-hx)^2+(y-hy)^2<rr then return false end
            else
                for k=1,steps do
                    if Patrol.gap2(h,t+k,x+dx*(k-1),y+dy*(k-1),x+dx*k,y+dy*k)<rr then return false end
                end
            end
        end
        return true
    end
    local route=Sipp.find(a,start,target,horizon,stride,allowed,clear)
    if not route or not route[2] then return end
    local wait=route[2].depart
    local c=a.cells[wait>0 and start or route[2].i]
    return {x=c.x,y=c.y,wait=wait,arrival=route[#route].arrival}
end

-- Four ticks of travel with a fixed stick direction. Include inertia
-- and wall sliding. A collision on the way costs more than any shortcut.
local function step(s,a,g,cost,field,start,u,d,offset,r,margin)
    local x,y,vx,vy=u.x,u.y,u.vx,u.vy
    local ax,ay=d[1],d[2]
    local drag=(ax==0 and ay==0) and 0.775 or 0.62
    local loss=u.loss
    local i
    for t=offset+1,offset+4 do
        local power=s.build.moveSpeed*0.1125+0.155*(vx*ax+vy*ay)
        local nx,ny=vx*drag+ax*power,vy*drag+ay*power
        local tx,ty=x+1.456*vx+0.544*nx,y+1.456*vy+0.544*ny
        -- Stay clear of the whole corner until both axes can cross. A
        -- one-tick loss of speed here can let a following block catch up.
        if not a:free(tx,y,r,field.start,"fixed",true) then
            tx,nx=x,0
            loss=loss+1
        end
        if not a:free(tx,ty,r,field.start,"fixed",true) then
            ty,ny=y,0
            loss=loss+1
        end
        -- A fixed spike cannot brake the player. Keep both velocity
        -- components, and score crossing the footprint as a real hit.
        if #a.spikes>0 and not a:free(tx,ty,r,field.start,nil,true) then
            loss=loss+18000*(1-t/60)
        end
        i=a:index(tx,ty)
        if i~=start and i~=field.start and (cost[i] or 0)>=10 then return nil end
        for j=1,#s.patrols do
            local h=s.patrols[j]
            local dx,dy=tx-(h.pathX and h.pathX[t] or h.x),ty-(h.pathY and h.pathY[t] or h.y)
            local radius=r+h.r+3.5
            local gap2=dx*dx+dy*dy
            -- The previous sample already carries its penalty. Only add
            -- a missed physical collision, not a second braking margin.
            local contact=r+h.r
            if gap2>=radius^2 and gap2<(contact+28)^2 then
                local ax=x-(h.pathX and h.pathX[t-1] or h.x)
                local ay=y-(h.pathY and h.pathY[t-1] or h.y)
                if ax*ax+ay*ay>=contact^2 then
                    local swept=Patrol.gap2(h,t,x,y,tx,ty)
                    if swept<contact^2 then gap2=swept end
                end
            end
            if gap2<(radius+margin)^2 then
                local gap=sqrt(gap2)-radius
                if gap<0 then loss=loss+(9000-220*gap)*(1-t/60) end
                loss=loss+18*(1-gap/margin)^2
            end
        end
        x,y,vx,vy=tx,ty,nx,ny
    end
    local distance=remaining(a,field,i,x,y,g)
    if distance==math.huge then return nil end
    return {x=x,y=y,vx=vx,vy=vy,loss=loss,score=loss+distance,first=u.first or d}
end

local function order(a,b) return a.score<b.score end

-- Local time-dependent search. Waiting, following a block through a gap
-- and approaching a different opening all compete on remaining grid cost.
-- Only the first three ticks are retained, then use the live positions again.
function Patrol.steer(s,a,m,g,cost,cfg)
    local p=s.p
    if (p.x-g.x)^2+(p.y-g.y)^2<28^2 then return nil end
    local old=m.patrolMove
    if old and old.key==g.key and s.time-old.time<3 then return old.x,old.y end
    local start=a:index(p.x,p.y)
    local field=a:flood(g.x,g.y,cost,nil,nil,true)
    if not field.dist[start] then return nil end
    local r,margin=min(15,max(8,p.r)),10*cfg.caution
    while r>2 and not a:free(p.x,p.y,r,field.start,"fixed") do r=max(2,r-1) end
    local front={{x=p.x,y=p.y,vx=p.vx,vy=p.vy,loss=0}}
    for k=0,horizon-4,4 do
        local options,seen={},{}
        for _,u in ipairs(front) do
            for _,dir in ipairs(directions) do
                local v=step(s,a,g,cost,field,start,u,dir,k,r,margin)
                if v then options[#options+1]=v end
            end
        end
        if #options==0 then return nil end
        table.sort(options,order)
        front={}
        for _,v in ipairs(options) do
            -- Merge near-identical trajectories but keep spatial alternatives.
            local key=floor((v.x+v.vx*2)/15)+1000*floor((v.y+v.vy*2)/15)
            if not seen[key] then
                seen[key]=true
                front[#front+1]=v
                if #front==12 then break end
            end
        end
    end
    local best=front[1].first
    -- If the local search predicts contact or is stalled, distinguish
    -- an opening that is safe now from one that will be safe on arrival.
    if front[1].loss>=1000 or (m.stuck or 0)>=4 then
        local guide=Patrol.guide(s,a,cost,field,start,field.start,true)
        if guide then
            local score=math.huge
            for _,v in ipairs(front) do
                local dx,dy=guide.x-p.x,guide.y-p.y
                local error=guide.wait>0 and (abs(v.first[1])+abs(v.first[2]))*40
                    or -(v.first[1]*dx+v.first[2]*dy)
                if v.score+error<score then best,score=v.first,v.score+error end
            end
        end
    end
    m.patrolMove={key=g.key,time=s.time,x=best[1],y=best[2]}
    return best[1],best[2]
end

return Patrol
