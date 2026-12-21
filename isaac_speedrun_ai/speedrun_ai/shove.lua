-- Near a wall a moving Hopper and the player can lose different
-- components of velocity. Simulate both axes after each input.
local min,max,sqrt,abs=math.min,math.max,math.sqrt,math.abs
local strengths={12,14.5,17}
local neutral={0}

local function impulse(f,x,y,strength)
    local dx,dy=x-f.x,y-f.y
    local d=sqrt(dx*dx+dy*dy)
    if d<1 or d>=140 then return 0,0 end
    return strength*dx/d,strength*dy/d
end

local function path(a,h,f,length,force)
    local x,y,vx,vy=h.x,h.y,h.vx,h.vy
    local b={x={[0]=x},y={[0]=y},r=h.r,hop=h.hopMark}
    -- A launch warning can be visible before its body enters sensing
    -- range. Keep its entire recorded envelope, without a second impulse.
    if h.hazard=="landing" then
        for t=1,length do
            if not h.pathX[t] or not h.pathY[t] then return end
            b.x[t],b.y[t]=h.pathX[t],h.pathY[t]
        end
        return b
    end
    for t=1,length do
        if h.hopMark then
            local pull=h.hopFrame+t<=4 and 0.0035 or 0.035
            vx,vy=0.7*vx+pull*(h.hopMark-x),0.7*vy+pull*(h.hopY-y)
        elseif t>5 then vx,vy=0.7*vx,0.7*vy end
        if a:free(x+vx,y,h.r) then x=x+vx else vx=0 end
        if a:free(x,y+vy,h.r) then y=y+vy else vy=0 end
        b.x[t],b.y[t]=x,y
        if force>0 and t==f.pushIn and h.id~=f.id and h.hazard=="body" then
            local u,v=impulse(f,x,y,force)
            vx,vy=vx+u,vy+v
        end
    end
    return b
end

local function gap(b,t,x,y,u,v)
    local rx,ry=x-b.x[t-1],y-b.y[t-1]
    local dx,dy=u-b.x[t]-rx,v-b.y[t]-ry
    local k=min(1,max(0,-(rx*dx+ry*dy)/max(1e-8,dx*dx+dy*dy)))
    return sqrt((rx+k*dx)^2+(ry+k*dy)^2)-b.r
end

-- Early in the windup there is time to leave the edge and step out
-- of the line from Fatty through the Hopper. A route through a real
-- body or fire never gets credit for open space on the far side.
local function space(a,p,f,paths,t,x,y,low)
    local edge=min(x-a.x0-20,a.x0+(a.width-1)*40-20-x,
        y-a.y0-20,a.y0+(a.size/a.width-1)*40-20-y)-p.r
    local offset=100
    for _,b in ipairs(paths) do
        if b.hop then
            local rx,ry=b.x[t]-f.x,b.y[t]-f.y
            offset=min(offset,abs((x-f.x)*ry-(y-f.y)*rx)/max(1,sqrt(rx^2+ry^2)))
        end
    end
    return low+min(1,max(0,low/4))*(2*min(120,edge)+1.5*offset)
end

-- The approach carries a source id. The separate landing disc in
-- both Sense and older recordings carries only the target coordinates.
local function hopWarning(h,jumping)
    if h.hazard~="landing" then return false end
    if h.sourceId then return jumping[h.sourceId] end
    if h.r==16 then
        for _,b in pairs(jumping) do
            if h.x==b.hopMark and h.y==b.hopY then return true end
        end
    end
end

return function(s,a,mx,my,accelerate,dirs)
    local p,f=s.p,s.push
    local at=f and f.pushIn or 0
    local early=at>4
    -- Slow builds need the full movement horizon to clear two converging
    -- hops. Faster builds only need a last check on the next few steps.
    local length=s.build.moveSpeed<8 and 14 or 5
    if f then length=early and at or at+6 end
    local jumping,settled={},false
    for _,h in ipairs(s.hazards) do
        if h.hazard=="body" and h.hopMark then
            jumping[h.id]=h
            if h.hopFrame>=8 then settled=true end
        end
    end
    if not next(jumping) then return mx,my end
    -- Without a pulse, only correct a close pass by a group of Hoppers.
    -- Leave mixed threats and unmodelled landings to the main planner.
    local bodies={}
    for _,h in ipairs(s.hazards) do
        if h.hazard=="body" then
            if not f then
                -- A distant takeoff must not mask a nearer crossing.
                -- Retain both paths, but leave close, uncertain launches
                -- to the planner with the larger takeoff buffer.
                if not h.hopMark or not settled or (h.hopFrame<8 and h.d<145) then return mx,my end
                -- A fresh target can replace the old mark as the hop
                -- ends. Only check immediate motion at that point.
                if h.hopFrame>25 then length=2 end
            end
            bodies[#bodies+1]=h
        elseif f and h.hazard=="fire" then bodies[#bodies+1]=h
        elseif not hopWarning(h,jumping) then
            if not (f and h.hazard=="landing" and h.sourceId and h.pathX and h.pathY) then return mx,my end
            bodies[#bodies+1]=h
        end
    end
    local cases={}
    for _,force in ipairs(at>0 and not early and strengths or neutral) do
        local paths={force=force}
        for i,h in ipairs(bodies) do
            paths[i]=path(a,h,f,length,force)
            if not paths[i] then return mx,my end
        end
        cases[#cases+1]=paths
    end
    local function advance(paths,first,last,x,y,vx,vy,ax,ay,brake,low,cutoff)
        for t=first,last do
            if brake and t>4 then ax,ay=0,0 end
            local u,v=accelerate(vx,vy,ax,ay,s.build.moveSpeed)
            local nx,ny=x+0.728*vx+0.272*u,y+0.728*vy+0.272*v
            if not a:free(nx,y,p.r) then nx,u=x,0 end
            if not a:free(nx,ny,p.r) then ny,v=y,0 end
            for _,b in ipairs(paths) do low=min(low,gap(b,t,x,y,nx,ny)-p.r) end
            if cutoff and low<=cutoff then return low end
            x,y,vx,vy=nx,ny,u,v
        end
        return low,x,y,vx,vy
    end
    local function rank(ax,ay,cutoff)
        local low,x,y,vx,vy=advance(cases[1],1,at,p.x,p.y,p.vx*2,p.vy*2,ax,ay,false,30)
        if early then return space(a,p,f,cases[1],at,x,y,low) end
        if low<=cutoff then return low end
        -- All strengths share the same prefix. After the kick the next
        -- observation distinguishes outcomes, so braking may differ.
        local function finish(paths,u,v)
            local straight=advance(paths,at+1,length,x,y,u,v,ax,ay,false,low)
            if straight>=low then return low end
            local brake=advance(paths,at+1,length,x,y,u,v,ax,ay,true,low)
            return max(straight,brake)
        end
        if at==0 then return finish(cases[1],vx,vy) end
        local d2=(x-f.x)^2+(y-f.y)^2
        for _,paths in ipairs(cases) do
            if d2<140^2 then
                -- Player velocity is in half-steps, enemy motion is not.
                local dx,dy=impulse(f,x,y,2*paths.force)
                low=finish(paths,vx+dx,vy+dy)
            end
            if d2>=120^2 then low=finish(paths,vx,vy) end
            if low<=cutoff then break end
        end
        return low
    end
    local best=rank(mx,my,-math.huge)
    if not early and best>=(f and 8 or 0) then return mx,my end
    for _,dir in ipairs(dirs) do
        local value=rank(dir[1],dir[2],best)
        if value>best then best,mx,my=value,dir[1],dir[2] end
    end
    -- Only expand a trapped, slow build's long forecast. A direction
    -- that clears the first Hopper may have to change before the next
    -- arrives. Share the prefix and prune already inferior crossings.
    if not f and length>5 and best<0 then
        local paths=cases[1]
        for _,d in ipairs(dirs) do
            local low,x,y,vx,vy=advance(paths,1,4,p.x,p.y,p.vx*2,p.vy*2,d[1],d[2],false,30,best)
            if low>best then
                for _,turn in ipairs(dirs) do
                    local value=advance(paths,5,length,x,y,vx,vy,turn[1],turn[2],false,low,best)
                    if value>best then best,mx,my=value,d[1],d[2] end
                    if best>=low then break end
                end
            end
        end
    end
    return mx,my
end
