-- Time to escape a moving pack. Re-evaluate from the real positions on
-- every tick. Only override ordinary aiming when a turn is running out.
local E=EntityType
local min,max,sqrt,abs=math.min,math.max,math.sqrt,math.abs
local steps={2,4,6,9,12,15,18,21}

local function describe(s)
    local p=s.p
    if not s.attackWindows or s.boss or p.inv>0 or s.incoming or s.withdraw or s.recovery
        or s.build.melee or s.preparing or s.hopping or s.hunter or s.push
        or #s.hazards==0 or #s.hazards>18 then return end
    local close,count,orbit,reach=math.huge,0,nil,0
    local foes={}
    local pressure=false
    for _,h in ipairs(s.hazards) do
        local t=h.type
        local stone=h.hazard=="slot" and t==E.ENTITY_STONEY
        if not stone and (h.hazard~="body" or (h.boom and t~=E.ENTITY_GAPER) or h.boss) then return end
        local flies=t==E.ENTITY_RING_OF_FLIES
        local swarm=t==E.ENTITY_SWARM
        local heavy=t==E.ENTITY_FATTY
        local chaser=t==E.ENTITY_GAPER or t==E.ENTITY_GLOBIN or t==E.ENTITY_BLACK_GLOBIN
        if not (stone or flies or swarm or heavy or chaser or
            t==E.ENTITY_ATTACKFLY or t==E.ENTITY_ETERNALFLY) then return end
        local speed=sqrt(h.vx*h.vx+h.vy*h.vy)
        local d=h.d or sqrt((h.x-p.x)^2+(h.y-p.y)^2)
        -- Pure pursuit already has a sidestep planner. A second search
        -- can cancel its turn against a fast single body. Recheck only
        -- groups with moving cover, an orbit, a blast or heavy blockers.
        if stone or flies or swarm or heavy or h.boom or t==E.ENTITY_ETERNALFLY then pressure=true end
        if not stone then
            close=min(close,d-h.r-p.r)
            if d<210 then count=count+1 end
        end
        if flies and h.ringX and d<215 then
            local radius=sqrt((h.x-h.ringX)^2+(h.y-h.ringY)^2)
            if radius>reach and radius<105 then orbit,reach=h,radius end
        end
        local pace=heavy and 2.1 or swarm and 6.6 or stone and 4 or 4.6
        local drag=heavy and 0.84 or swarm and 0.77 or stone and 0.9 or 0.63
        local path=h.pathX and h.pathY and h.pathX[21]
        foes[#foes+1]={x=h.x,y=h.y,vx=h.vx,vy=h.vy,r=h.r+p.r,
            ax=path and h.pathX,ay=path and h.pathY,slot=stone,
            buffer=stone and 14 or (flies or swarm) and 46 or 30,
            linear=flies or t==E.ENTITY_ETERNALFLY,blast=h.boom and not s.build.immune,
            drive=(1-drag)*max(pace,min(8,speed)),drag=drag}
    end
    if not pressure or close>137 or count==0 then return end
    if count==1 and #foes==1 and close>44 then return end
    return foes,close,orbit,reach
end

-- Minimum physical clearance, including the interior of the relative
-- segment. The buffer for an uncertain route is not another solid body.
local function separation(x,y,u,v)
    local dx,dy=u-x,v-y
    local f=min(1,max(0,-(x*dx+y*dy)/max(1e-8,dx*dx+dy*dy)))
    return sqrt((x+dx*f)^2+(y+dy*f)^2)
end

return function(s,a,m,mx,my,accelerate,dirs)
    local pack,near,ring,radius=describe(s)
    if not pack then return mx,my end
    local p,speed=s.p,s.build.moveSpeed
    local ex,ey=a:localSpan(p.x,p.y,p.r)
    local edge=min(ex,ey)
    if edge>78 and near>64 and not ring then return mx,my end
    local r=p.r
    if not a:free(p.x,p.y,r) then r=max(2,r-1) end
    local X,Y={},{}
    local function cost(ax,ay,tx,ty,cutoff)
        local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
        local penalty=0
        local lowest=160
        local t0=0
        for j,t in ipairs(steps) do
            for k=t0+1,t do
                if tx and k==6 then ax,ay=tx,ty end
                local u,v=accelerate(vx,vy,ax,ay,speed)
                local q,w=x+vx*0.728+u*0.272,y+vy*0.728+v*0.272
                if not a:free(q,w,r) then
                    if not a:free(q,y,r) then q,u=x,0 end
                    if not a:free(q,w,r) then w,v=y,0 end
                end
                x,y,vx,vy=q,w,u,v
            end
            X[j],Y[j],t0=x,y,t
        end
        for _,b in ipairs(pack) do
            local hx,hy,dx,dy=b.x,b.y,b.vx,b.vy
            local u,v=p.x,p.y
            t0=0
            for j,t in ipairs(steps) do
                local nx,ny=X[j],Y[j]
                local x0,y0=u-hx,v-hy
                if b.ax then
                    hx,hy=b.ax[t],b.ay[t]
                elseif b.linear then
                    hx,hy=b.x+dx*min(8,t),b.y+dy*min(8,t)
                else
                    local du,dv=(nx-u)/(t-t0),(ny-v)/(t-t0)
                    for k=0,t-t0-1 do
                        local rx,ry=u+du*k-hx,v+dv*k-hy
                        local f=b.drive/max(1,sqrt(rx*rx+ry*ry))
                        dx,dy=b.drag*dx+rx*f,b.drag*dy+ry*f
                        hx,hy=hx+dx,hy+dy
                    end
                end
                local gap=separation(x0,y0,nx-hx,ny-hy)-b.r
                -- A fast body can take several ticks to start steering.
                if t<=6 and not b.ax and not b.linear then
                    gap=min(gap,separation(u-b.x-t0*b.vx,v-b.y-t0*b.vy,
                        nx-b.x-t*b.vx,ny-b.y-t*b.vy)-b.r)
                end
                lowest=min(lowest,gap)
                local proximity=max(0,b.buffer-gap)
                local risk=proximity*proximity*0.13
                if b.blast then risk=risk+max(0,75-gap)*2 end
                if gap<(b.buffer>30 and 5 or 2) then
                    risk=risk+(b.slot and 155 or 800)+(21-t)*(b.slot and 5 or 32)
                end
                penalty=max(penalty,risk)
                if cutoff and penalty-30>=cutoff then return math.huge end
                u,v,t0=nx,ny,t
            end
        end
        local wx,wy=a:localSpan(x,y,p.r)
        local cost=penalty-min(60,lowest)*0.5+max(0,56-min(wx,wy))*1.25+max(0,85-max(wx,wy))*2
        if ring then
            local rx=x-ring.ringX-15*(ring.centreVX or 0)
            local ry=y-ring.ringY-15*(ring.centreVY or 0)
            cost=cost+2*max(0,radius+68-sqrt(rx*rx+ry*ry))
        end
        if s.deadEnds then cost=cost+160*(s.deadEnds[a:index(x,y)] or 0) end
        if s.crossSteps then cost=cost+88*min(5,s.crossSteps[a:index(x,y)] or 0) end
        return cost,lowest
    end
    local best,gap=cost(mx,my)
    if gap>24 and best<40 then return mx,my end
    local ax,ay=mx,my
    local function consider(x,y,u,v)
        local bias=17+4*((mx-x)^2+(my-y)^2)
            +7*((m.mx-x)^2+(m.my-y)^2)+(u and 4 or 0)
        local score=cost(x,y,u,v,best-bias)+bias
        if score<best then best,ax,ay=score,x,y end
    end
    for _,d in ipairs(dirs) do consider(d[1],d[2]) end
    if best>130 then
        for i=2,#dirs,2 do
            local u=dirs[i]
            for side=-4,4,8 do
                local v=dirs[2+(i-2+side)%16]
                consider(u[1],u[2],v[1],v[2])
            end
        end
    end
    return ax,ay
end
