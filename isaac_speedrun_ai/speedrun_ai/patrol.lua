-- Moving spike blocks follow the outline of a solid island even after the
-- doors open. Forecast the corners rather than extending a tangent forever.
local Patrol={}
local abs,min,max,sqrt,floor=math.abs,math.min,math.max,math.sqrt,math.floor
local horizon=32
local function sign(n) return n<0 and -1 or 1 end
local function solid(c) return not c or c.shot end

local function forecast(h,a,previous)
    local x,y,vx,vy=h.x,h.y,h.vx,h.vy
    local dx,dy=0,0
    if abs(vx)>abs(vy) then dx=sign(vx) else dy=sign(vy) end
    if vx*vx+vy*vy<0.1 and previous then dx,dy=previous.dx,previous.dy end
    local c=a.cells[a:index(x,y)]
    if not c then return end
    local forward=dx+dy*a.width
    local side=1
    local track={dx=dx,dy=dy,side=side}
    local px,py={},{}
    h.pathX,h.pathY=px,py
    local past=(x-c.x)*dx+(y-c.y)*dy
    if past>0.5 and (past>2.5 or abs(vx*dx+vy*dy)>5 or abs(vy*dx-vx*dy)>0.6)
        and not solid(a.cells[c.i+forward]) then
        c=a.cells[c.i+forward]
    end
    for t=1,horizon do
        local remain=(c.x-x)*dx+(c.y-y)*dy
        local turn=0
        if remain<=9.5 then
            local inward=side*(-dy+dx*a.width)
            if not solid(a.cells[c.i+inward]) then turn=side
            elseif solid(a.cells[c.i+forward]) then turn=-side end
        end
        local brake=turn~=0 and remain>1 and abs(vx*dx+vy*dy)>5
        if brake then
            vx,vy=0.6*vx,0.6*vy
        else
            if turn~=0 then
                dx,dy=-turn*dy,turn*dx
                forward=dx+dy*a.width
            end
            if turn~=0 or remain<7.5 then
                local nextCell=a.cells[c.i+forward]
                if not solid(nextCell) then c=nextCell end
            end
            vx,vy=vx*0.6+3*dx,vy*0.6+3*dy
            if dx==0 then vx=vx+(c.x-x)*0.42 end
            if dy==0 then vy=vy+(c.y-y)*0.42 end
        end
        x,y=x+vx,y+vy
        px[t],py[t]=x,y
    end
    return track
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
        if not a:free(tx,y,r,field.start,nil,true) then
            tx,nx=x,0
            loss=loss+1
        end
        if not a:free(tx,ty,r,field.start,nil,true) then
            ty,ny=y,0
            loss=loss+1
        end
        i=a:index(tx,ty)
        if i~=start and i~=field.start and (cost[i] or 0)>=10 then return nil end
        for j=1,#s.patrols do
            local h=s.patrols[j]
            local dx,dy=tx-(h.pathX and h.pathX[t] or h.x),ty-(h.pathY and h.pathY[t] or h.y)
            local radius=r+h.r+3.5
            local gap2=dx*dx+dy*dy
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
    m.patrolMove={key=g.key,time=s.time,x=best[1],y=best[2]}
    return best[1],best[2]
end

return Patrol
