-- Close pursuit after a chest opens. The position of the pursuer
-- depends on our inputs. Keep candidate player and bomb states together.
local Hunt={}
local min,max,sqrt=math.min,math.max,math.sqrt
local width=24

local function extend(s,a,from,dir,age,n,accelerate)
    local x,y,vx,vy=from.x,from.y,from.vx,from.vy
    local bx,by,ux,uy=from.bx,from.by,from.ux,from.uy
    local low,total=from.low,from.total
    local clear=from.clear
    local penalty=from.penalty
    local speed,p=s.build.moveSpeed,s.p
    local gap
    for j=1,n do
        local ab=age+j
        local ax,ay=accelerate(vx,vy,dir[1],dir[2],speed)
        x,y=x+0.728*vx+0.272*ax,y+0.728*vy+0.272*ay
        vx,vy=ax,ay
        if not a:free(x,y,p.r) then return end
        local slow=ab<=20 and 0.8 or 1
        local rx,ry=x-bx,y-by
        local acc=1.03/max(1,sqrt(rx*rx+ry*ry))
        ux,uy=ux*slow,uy*slow
        if a:free(bx+ux,by+uy,16,nil,true) then
            bx,by=bx+ux,by+uy
        else
            if a:free(bx+ux,by,16,nil,true) then bx=bx+ux else ux=-ux*0.3 end
            if a:free(bx,by+uy,16,nil,true) then by=by+uy else uy=-uy*0.3 end
        end
        ux,uy=0.8*ux+acc*rx,0.8*uy+acc*ry
        gap=sqrt((x-bx)^2+(y-by)^2)
        -- A new spawn may overlap Isaac. Once out, never plan a
        -- return through the bomb. Pushing it reverses its velocity.
        if clear and gap<32 then return end
        if gap>=35 then clear=true end
        if ab>=46 then
            low=min(low,gap)
            total=total+min(gap,180)
        elseif ab>=12 then penalty=penalty+max(0,58-gap) end
    end
    local coast=sqrt((x+3*vx-bx-3*ux)^2+(y+3*vy-by-3*uy)^2)
    local grade=min(215,coast)+0.5*min(190,gap)-penalty*0.11
    if age+n>=46 then grade=grade+low*4+total*0.04 end
    return {x=x,y=y,vx=vx,vy=vy,bx=bx,by=by,ux=ux,uy=uy,clear=clear,low=low,total=total,
        penalty=penalty,grade=grade,dir=dir,prev=from}
end

local function search(s,a,b,directions,accelerate,span)
    local p=s.p
    local cx,cy=a.x0+20*(a.width-1),a.y0+20*(a.size/a.width-1)
    local first={x=p.x,y=p.y,vx=2*p.vx,vy=2*p.vy,bx=b.x,by=b.y,ux=b.vx,uy=b.vy,
        low=math.huge,total=0,penalty=0,clear=b.d2>=35^2}
    local layer={first}
    local function better(i,j)
        if i.grade==j.grade then return i.cell<j.cell end
        return i.grade>j.grade
    end
    for age=b.age,79,span do
        local nextLayer,cells={},{}
        for i=1,min(width,#layer) do
            local u=layer[i]
            for k=1,#directions do
                if age>=46 or k==1 or k%2==0 then
                    local v=extend(s,a,u,directions[k],age,min(span,80-age),accelerate)
                    if v then
                        local key=((v.x+2*v.vx-cx+11)//22)*1024+(v.y+2*v.vy-cy+11)//22
                        local at=cells[key]
                        if not at then
                            at=#nextLayer+1
                            cells[key]=at
                        end
                        local old=nextLayer[at]
                        if not old or v.grade>old.grade then
                            v.cell=key
                            nextLayer[at]=v
                        end
                    end
                end
            end
        end
        if #nextLayer==0 then break end
        table.sort(nextLayer,better)
        layer=nextLayer
    end
    local u=layer[1]
    if not u.prev then return nil,-1 end
    local gap=u.low==math.huge and 0 or u.low
    while u.prev do
        local parent=u.prev
        parent.follow,u.prev=u,nil
        u=parent
    end
    return first.follow,gap
end

function Hunt.escape(s,a,m,cost,directions,accelerate)
    local p,b=s.p,s.hunter
    if not b or s.fight or not s.clear or #s.bombs~=1 or m.escape or m.stuck>=2
        or #cost.guards>0 or s.incoming then return end
    for _,z in ipairs(s.hazards) do if z~=b then return end end
    local plan=m.chestRun
    if not plan or plan.id~=b.id or plan.last~=s.time-1 then
        if b.age>3 or b.d2>32^2 then return end
        plan={id=b.id}
        m.chestRun=plan
    end
    if b.age>=80 then return end
    if plan.edge and s.time>=plan.untilTime then
        local u=plan.edge
        if (p.x-u.x)^2+(p.y-u.y)^2>14^2 or (b.x-u.bx)^2+(b.y-u.by)^2>17^2 then
            plan.edge=nil
        else plan.edge=u.follow end
        plan.untilTime=s.time+plan.span
    end
    -- After the initial turn, reassess close pursuit from the real
    -- positions. Shorter legs help within the final part of the chase.
    if not plan.refined and b.age>=32 and b.d2<150^2 then
        plan.refined,plan.edge=true,nil
    end
    if not plan.edge then
        local span=plan.refined and 4 or 8
        local node,gap=search(s,a,b,directions,accelerate,span)
        if gap<b.r+p.r+15 then
            local alt,other=search(s,a,b,directions,accelerate,5)
            if other>gap then node,span=alt,5 end
        end
        if not node then return end
        plan.edge,plan.span,plan.untilTime=node,span,s.time+span
    end
    local d=plan.edge.dir
    plan.last=s.time
    return {mx=d[1],my=d[2],action="escape"}
end

local headings={}
for i=0,63 do
    local angle=i*math.pi/32
    headings[i]={math.cos(angle),math.sin(angle)}
end

-- Mixed pursuit after an impulse. Advance both observed velocities before
-- steering the hunter. A straight sweep misses its return after passing us.
function Hunt.mixed(s,a,m,cost,accelerate)
    local b,p=s.hunter,s.p
    if not b or not s.attackWindows or s.fight or not s.clear or #s.bombs~=2
        or #s.hazards~=2 or #cost.guards>0 or s.incoming or m.escape then return end
    local h=s.bombs[1]==b and s.bombs[2] or s.bombs[1]
    if h.variant~=BombVariant.BOMB_TROLL or h.vx^2+h.vy^2<1 then return end
    for _,z in ipairs(s.hazards) do if z~=b and z~=h then return end end
    -- The sliding bomb has the same path for every input. No fuse times
    -- are assumed. Compare the shortfall across the whole horizon.
    -- When a hunter can cover the gap in seven ticks at its observed
    -- speed, include its return after a pass. Search a wider set of
    -- headings because the best turn can reverse the initial direction.
    local fast=b.d2<7^2*(b.vx^2+b.vy^2)
    local horizon=fast and 20 or 16
    local hx,hy,hvx,hvy=h.x,h.y,h.vx,h.vy
    local tx,ty={},{}
    for t=1,horizon do
        if a:free(hx+hvx,hy,16,nil,true) then hx=hx+hvx else hvx=0 end
        if a:free(hx,hy+hvy,16,nil,true) then hy=hy+hvy else hvy=0 end
        tx[t],ty[t]=hx,hy
        hvx,hvy=0.94*hvx,0.94*hvy
    end
    -- Otherwise sweep 16 headings, then halve the angular step twice around the
    -- best escape. Test both neighbours from the same centre each time.
    local best,at,center=math.huge,0,0
    -- Keep the original escape as a fallback. A near tie can hide a
    -- collision and a deflection long before the predicted blast.
    local alt,grade,altLoss,last,altLast=nil,math.huge,math.huge,0,0
    local clearance=p.r+16
    local budget,near=360,math.huge
    local count=fast and 32 or 20
    for i=0,count-1 do
        local index=fast and i*2 or i*4
        if not fast and i>=16 then
            if i%2==0 then center=at end
            local step=i<18 and 2 or 1
            index=(center+(i%2==0 and step or -step))%64
        end
        local d=headings[index]
        local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
        local bx,by,ux,uy=b.x,b.y,b.vx,b.vy
        local loss,closest,inside=0,math.huge,0
        for t=1,horizon do
            local mx,my=d[1],d[2]
            -- Test a short lead-in, then turn away from the hunter's
            -- coast point. Shed the blocked axis before reaching a wall.
            -- Only the first input is used. Replan on every observation.
            if t>4 then
                mx,my=x-bx-4*ux,y-by-4*uy
                if not a:free(x+5*vx,y,p.r) then mx=0 end
                if not a:free(x,y+5*vy,p.r) then my=0 end
                local len=max(1,sqrt(mx*mx+my*my))
                mx,my=mx/len,my/len
            end
            local rx,ry=x-bx,y-by
            local ax,ay=accelerate(vx,vy,mx,my,s.build.moveSpeed)
            local nx,ny=x+0.728*vx+0.272*ax,y+0.728*vy+0.272*ay
            vx,vy=ax,ay
            if a:free(nx,y,p.r) then x=nx else vx=0 end
            if a:free(x,ny,p.r) then y=ny else vy=0 end
            if a:free(bx+ux,by,16,nil,true) then bx=bx+ux else ux=0 end
            if a:free(bx,by+uy,16,nil,true) then by=by+uy else uy=0 end
            local dx,dy=x-bx,y-by
            local dist=max(1,sqrt(dx*dx+dy*dy))
            ux,uy=0.8*ux+dx/dist,0.8*uy+dy/dist
            local gap=min(dist-b.r,sqrt((x-tx[t])^2+(y-ty[t])^2)-h.r)-p.r
            loss=loss+max(0,12-gap)*t
            if gap<0 then inside=t end
            if loss>best+budget then break end
            -- Sweep the relative displacement. Checking only the endpoints
            -- misses the closest approach on an oblique pass.
            local sx,sy=dx-rx,dy-ry
            local k=min(1,max(0,-(rx*sx+ry*sy)/max(0.001,sx*sx+sy*sy)))
            closest=min(closest,(rx+k*sx)^2+(ry+k*sy)^2)
        end
        -- Leave easy escapes to the normal controller. It also prices
        -- the straight sweep and commitment to the previous input.
        if loss==0 then return end
        if loss<best then best,at,last,near=loss,index,inside,closest end
        if loss<=best+budget and closest>=clearance^2 then
            local risk=loss+40*max(0,clearance+10-sqrt(closest))^2
            if risk<grade then alt,grade,altLoss,altLast=index,risk,loss,inside end
        end
    end
    -- Only intervene if the projected pass has less than two units
    -- to spare. Leave the blast zone no later and turn at most 45 degrees.
    if near<(clearance+2)^2 and alt and altLast<=last and altLoss<=best+budget and (alt-at+8)%64<=16 then at=alt end
    return {mx=headings[at][1],my=headings[at][2],action="escape"}
end

-- A Mulliboom can turn after the normal 14-tick plan has backed into
-- a partition. Look for a second leg only when cover closes the exit.
-- Reassess every tick and keep the normal firing and contact checks.
function Hunt.burstTurn(s,a,accelerate,dirs,mx,my)
    local p,h=s.p,s.burstTurn
    if #a.obstacles==0 then return mx,my end
    local dx,dy=p.x-h.x,p.y-h.y
    local length=max(1,sqrt(dx*dx+dy*dy))
    local blocked=false
    for distance=32,192,32 do
        if not a:free(p.x+distance*dx/length,p.y+distance*dy/length,p.r) then
            blocked=true
            break
        end
    end
    if not blocked then return mx,my end
    local fixed={}
    for _,b in ipairs(s.hazards) do
        if b.sourceId~=h.id then
            if b.hazard=="fire" or b.hazard=="barrel" then
                fixed[#fixed+1]=b
            elseif b.hazard~="body" or (b.d or 0)<180 then return mx,my end
        end
    end
    -- At neutral drag the remaining travel is about eight times the
    -- observed half-step velocity. If stopping puts us in a wall, turn
    -- while the pursuer is still one stride outside the warning.
    local pinned=length<99 and not a:free(p.x+8*p.vx,p.y+8*p.vy,p.r)
    local start={x=p.x,y=p.y,vx=p.vx*2,vy=p.vy*2,cx=h.x,cy=h.y,ux=h.vx,uy=h.vy,
        low=200,early=200,cost=0}
    local function extend(from,first,last,ax,ay,save)
        local x,y,vx,vy=from.x,from.y,from.vx,from.vy
        local cx,cy,ux,uy=from.cx,from.cy,from.ux,from.uy
        local low,early,cost,gap=from.low,from.early,from.cost
        for t=first,last do
            local u,v=accelerate(vx,vy,ax,ay,s.build.moveSpeed)
            local nx,ny=x+0.728*vx+0.272*u,y+0.728*vy+0.272*v
            local rx,ry=x-cx,y-cy
            if a:free(nx,y,p.r) then x,vx=nx,u else vx=0 end
            if a:free(x,ny,p.r) then y,vy=ny,v else vy=0 end
            for i=1,#fixed do
                local z=fixed[i]
                if (x-z.x)^2+(y-z.y)^2<(z.r+p.r+3)^2 then return -math.huge,0,0 end
            end
            -- A following turn approaches 5.82 units/tick. Also test
            -- unchanged momentum for the opening part of the escape.
            local k=3.2/max(1,sqrt(rx*rx+ry*ry))
            ux,uy=0.45*ux+rx*k,0.45*uy+ry*k
            cx,cy=cx+ux,cy+uy
            gap=sqrt((x-cx)^2+(y-cy)^2)
            low=min(low,gap)
            cost=cost+max(0,108-gap)
            -- Prefer opening a gap now to a long arc just inside the
            -- warning radius. Still reject a close pass on the second leg.
            if t<=10 then cost=cost+5*max(0,98-gap)
            else cost=cost+max(0,65-gap) end
            if t<=16 then
                local coast=sqrt((x-h.x-t*h.vx)^2+(y-h.y-t*h.vy)^2)
                low=min(low,coast)
                cost=cost+max(0,93-coast)
            end
            if t<=5 then early=low end
        end
        if save then
            save.x,save.y,save.vx,save.vy=x,y,vx,vy
            save.cx,save.cy,save.ux,save.uy=cx,cy,ux,uy
            save.low,save.early,save.cost=low,early,cost
        end
        return 6*min(130,low)+min(155,gap)-0.6*cost-18*max(0,57-low),low,early
    end
    local best,lowest,initial=extend(start,1,30,mx,my)
    if lowest>80 then return mx,my end
    best=best+20
    -- Once inside the warning, allow a sideways turn before the wall.
    -- Preserve the original first-leg clearance if already very close.
    local required=min(length<93 and 60 or pinned and 65 or 93,initial)
    local prefix={}
    for i=2,#dirs do
        local d=dirs[i]
        local value,_,early=extend(start,1,8,d[1],d[2],prefix)
        if value>-math.huge and early>=required then
            for offset=-4,4,2 do
                local turn=dirs[(i-2+offset)%16+2]
                local score=extend(prefix,9,30,turn[1],turn[2])-(offset==0 and 0 or 4)
                if score>best then best,mx,my=score,d[1],d[2] end
            end
        end
    end
    return mx,my
end

return Hunt
