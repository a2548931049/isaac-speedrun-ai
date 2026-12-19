local Twins={}
local min,max,sqrt,abs=math.min,math.max,math.sqrt,math.abs

-- The charging twin can lay a trail across the last passage beside a
-- rock. Get behind the rock while it is still on the far side. Once
-- the runner turns the corner, use pursuit instead of holding cover.
local function approach(s,a,mem,runner,ghost)
    if runner.d>=165 or ghost.d<120 then return end
    local p=s.p
    local side=p.y>ghost.y and 1 or -1
    local sign=p.x>runner.x and 1 or -1
    -- Space left between the outside wall and the moving warning.
    local wall=side>0 and a.y0+(a.size/a.width-1)*40-20-p.r or a.y0+20+p.r
    local room=side*(wall-ghost.y)-p.r-19
    local plan=mem.twinCover
    if plan and (plan.id~=runner.id or plan.ghost~=ghost.id or s.time-plan.at>9
        or s.time-(plan.started or s.time)>62) then
        plan=nil
    end
    if not plan then
        for _,z in ipairs(a.obstacles) do
            -- Start only with a full tile of lead beyond the far face.
            local lateral=(p.x-z.x)*sign
            local offset=(runner.y-z.y)*side
            if room<120 and z.kind==GridEntityType.GRID_ROCK and lateral>=p.r+20 and lateral<100
                and offset>0 and offset<65 and (z.x-runner.x)*sign>60
                and (p.y-z.y)*side>0 and (z.y-ghost.y)*side>54+20+p.r then
                plan={id=runner.id,i=z.i,sign=sign,side=side,started=s.time}
                break
            end
        end
    end
    -- Too late for cover: start turning at the side wall only for a
    -- horizontal approach. Keep this decision while the pursuer turns.
    if not plan then
        local edge=(sign>0 and a.x0+40*(a.width-1)-p.x or p.x-a.x0)-20-p.r
        -- Leave a wide lateral exit alone. Only take over the wall
        -- turn when the warning and the wall squeeze the player.
        -- A faster player can keep the original exit instead of committing
        -- to a wall turn. Reserve it for a pursuer closing at running pace.
        if 3*sqrt(runner.vx^2+runner.vy^2)<2*s.build.moveSpeed then return end
        -- Keep the natural sidestep until the two bodies have separated
        -- across the approach. Turning sooner can pin us to the wall.
        if side*(runner.y-p.y)<runner.r+p.r then return end
        if room<2*(runner.r+p.r)+14 and side*(runner.y-ghost.y)>0 then return end
        if room>=100 or edge>=p.r*0.5 or runner.vx*sign<=3 or abs(runner.x-p.x)<=2*abs(runner.y-p.y) then return end
        plan={id=runner.id,side=side,started=s.time}
    end
    if side~=plan.side then return end
    local rock=plan.i and a.cells[plan.i]
    if plan.i and (not rock or rock.kind~=GridEntityType.GRID_ROCK) then return end
    plan.at,plan.ghost,mem.twinCover=s.time,ghost.id,plan
    s.ghost,s.ghostSide=ghost,side
    s.urgent,s.chargeThreat=true,true
    if not rock then return runner end
    if (rock.x-runner.x)*plan.sign>-(runner.r+13) and (p.x-rock.x)*plan.sign>=20+p.r then
        local x=rock.x+plan.sign*(21+p.r)
        local y=ghost.y+side*max(54,(rock.y-ghost.y)*side-30)
        if a:free(x,y,p.r) then
            s.coverX,s.coverY=x,y
            -- If the runner is still fast, allow the turning predictor
            -- to compete with the cover target before it passes the rock.
            if runner.d<p.r+10*sqrt(runner.vx^2+runner.vy^2) then return runner end
            return
        end
    end
    return runner
end

-- Check the actual exit for bodies, new pools and walls. Re-evaluate
-- after the next observation rather than following an open-loop path.
local function clearStep(s,a,mx,my,accelerate,ghost,side)
    local p=s.p
    local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
    for t=1,2 do
        local ux,uy=accelerate(vx,vy,mx,my,s.build.moveSpeed)
        local u,v=x+0.728*vx+0.272*ux,y+0.728*vy+0.272*uy
        if not a:free(u,y,p.r) then u,ux=x,0 end
        if not a:free(u,v,p.r) then v,uy=y,0 end
        if side*(v-ghost.y-t*ghost.vy)<p.r+19 then return false end
        for _,z in ipairs(s.hazards) do
            if z.hazard=="pool" or z.hazard=="body" then
                local rx,ry=x-z.x-(t-1)*z.vx,y-z.y-(t-1)*z.vy
                local dx,dy=u-x-z.vx,v-y-z.vy
                local k=min(1,max(0,-(rx*dx+ry*dy)/max(0.001,dx*dx+dy*dy)))
                if (rx+k*dx)^2+(ry+k*dy)^2<(p.r+z.r+1)^2 then return false end
            end
        end
        x,y,vx,vy=u,v,ux,uy
    end
    return true
end

-- Velocities here use the same full-tick units as the dodge controller.
local function drive(px,py,vx,vy,x,y,z,sign,side)
    local dx,dy=x-px-3*vx,y-py-3*vy
    local scale=max(5,sqrt(dx*dx+dy*dy))
    local mx,my=dx/scale,dy/scale
    -- Brake across the rock face before inertia wedges us into its
    -- exposed corner. Preserve the unit-stick limit on the other axis.
    if (px-x)*sign>=-5 and (px+2*vx-x)*sign<0.6 and (py-z.y)*side>=20 then
        local brake=min(1,max(0,(sign*(x-px-2*vx)+0.6)/3))
        if mx*sign<brake then
            mx=brake*sign
            my=max(-sqrt(1-mx*mx),min(my,sqrt(1-mx*mx)))
        end
    end
    return mx,my
end

-- With too little lead for a normal turn, try the same steering law
-- against a faster closing runner. Reject the route if the runner
-- or its likely trail can catch us during the turn. The simulated
-- state never replaces the next frame's measurements.
local function sheltered(s,a,h,g,z,sign,side,accelerate)
    local p=s.p
    local x,y,vx,vy=p.x,p.y,2*p.vx,2*p.vy
    local cx,cy,dx,dy=h.x,h.y,h.vx,h.vy
    local pace=max(5.5,1.2*sqrt(dx*dx+dy*dy))
    local flank=z.x+sign*(20+p.r)
    local space=(p.r+h.r+16)^2
    for t=1,54 do
        local line=g.y+g.vy*(t+2)+side*(p.r+26)
        local mx,my=drive(x,y,vx,vy,flank,line,z,sign,side)
        if abs(mx)<0.025 then mx=0 end
        if abs(my)<0.025 then my=0 end
        local ax,ay=accelerate(vx,vy,mx,my,s.build.moveSpeed)
        local u,v=x+0.728*vx+0.272*ax,y+0.728*vy+0.272*ay
        if a:free(u,y,p.r) then x=u else ax=0 end
        if a:free(x,v,p.r) then y=v else ay=0 end
        vx,vy=ax,ay
        if side*(y-g.y-t*g.vy)<p.r+19 then return false end
        local rx,ry=x-cx,y-cy
        local k=pace/max(1,sqrt(rx*rx+ry*ry))
        dx,dy=(dx+k*rx)*0.5,(dy+k*ry)*0.5
        if a:free(cx+dx,cy,h.r,nil,true) then cx=cx+dx else dx=0 end
        if a:free(cx,cy+dy,h.r,nil,true) then cy=cy+dy else dy=0 end
        if (x-cx)^2+(y-cy)^2<space then return false end
    end
    return true
end

local function steer(s,a,m,h,g,accelerate)
    local p=s.p
    local side=p.y>g.y and 1 or -1
    local sign=p.x>h.x and 1 or -1
    local wall=sign>0 and a.x0+40*(a.width-1)-20 or a.x0+20
    -- A player already fast enough to outrun the approach has options
    -- that an early reversal can spoil. Require more space to turn.
    local lead=s.build.moveSpeed>1.7*abs(h.vx) and 4 or 2.5
    local plan=m.twinSlide
    if plan then
        local z0=a.cells[plan.c]
        if plan.id~=h.id or plan.ghost~=g.id or s.time-plan.last>9 or s.time-plan.start>62
            or not z0 or (s.time-plan.last>1 and (p.y-z0.y)*side< -12 and not plan.run) then
            plan=nil
        end
    end
    if not plan then
        for _,z in ipairs(a.obstacles) do
            local dx=(p.x-z.x)*sign
            local width=(wall-z.x)*sign-20-2*p.r
            local off=(h.y-z.y)*side
            -- Only use the outside of a rock facing a nearby room wall.
            -- A rock in the interior can lead straight into another row.
            if z.kind==GridEntityType.GRID_ROCK and width>=40 and width<=120
                and dx>=20+p.r and dx<=100 and off>10 and off<60
                and h.vx*sign>2 and (z.x-h.x)*sign>20+h.r and (p.y-z.y)*side>0 and (z.y-g.y)*side>65 then
                if (z.x-h.x)*sign<=20+h.r+lead*abs(h.vx) then
                    -- Preserve an open escape for a player moving at
                    -- twice the closing speed. The prediction is for a
                    -- runner still entirely beyond the far face.
                    if s.build.moveSpeed>=2*abs(h.vx) then return end
                    -- Avoid retrying a rejected late approach each tick.
                    local old=m.lateCover
                    if old and old.id==h.id and old.i==z.i and s.time-old.at<12 then return end
                    m.lateCover={id=h.id,i=z.i,at=s.time}
                    if not sheltered(s,a,h,g,z,sign,side,accelerate) then return end
                end
                plan={start=s.time,id=h.id,ghost=g.id,sign=sign,side=side,c=z.i}
                break
            end
        end
    end
    if not plan or plan.side~=side then return end
    sign=plan.sign
    local z=a.cells[plan.c]
    if not z or z.kind~=GridEntityType.GRID_ROCK then return end
    m.twinSlide,plan.last=plan,s.time

    local along=sign*(h.x-z.x)
    local x=z.x+sign*(20+p.r)
    -- Keep a productive turn already in progress. Override a stalled
    -- approach before the runner reaches the near corner.
    if along< -20 and m.twinCover and m.twinCover.i==z.i and m.twinCover.at==s.time and not plan.commit then
        if (p.y-z.y)*side<20 or p.vy*side< -0.4 or s.time-plan.start<2 then return end
        plan.commit=true
    end

    -- Slide with the warning on the sheltered edge. As the runner
    -- rounds the rock, spend the remaining width and bend along the wall.
    local gy=g.y+g.vy*3
    local y=gy+side*(p.r+26)
    if along>22 and (h.y-p.y)*side<40 then plan.run=true end
    if plan.run then
        local outside=(sign>0 and a.x0+40*(a.width-1)-p.x or p.x-a.x0)-20-p.r
        x=p.x+sign*min(72,outside+10)
        if outside<32 then
            y=y+side*48*(1-outside/32)
        end
    end
    -- The steering point may extend beyond the outer wall. Validate
    -- only the reachable part of the route against the current grid.
    local tx=max(a.x0+20+p.r,min(a.x0+40*(a.width-1)-20-p.r,x))
    local ty=max(a.y0+20+p.r,min(a.y0+40*(a.size/a.width-1)-20-p.r,y))
    if not a:walkable(p.x,p.y,tx,ty,p.r) then return end
    local mx,my=drive(p.x,p.y,2*p.vx,2*p.vy,x,y,z,sign,side)
    if not clearStep(s,a,mx,my,accelerate,g,side) then return end
    return mx,my
end

function Twins.prepare(s,a,mem,cost,accelerate)
    if not s.attackWindows or not s.boss or s.build.melee or s.build.flying
        or s.p.inv>0 or #s.foes~=2 or #cost.guards>0 or (mem.dry or 0)>90 then return end
    local runner,ghost
    for _,z in ipairs(s.foes) do
        if z.type==EntityType.ENTITY_GEMINI and z.collides then
            if z.variant==2 then runner=z elseif z.variant==12 then ghost=z end
        end
    end
    if not runner or not ghost or runner.d>=185 or ghost.d<65 then return end
    -- Actual beams, bullets and other hazards stay with the normal
    -- joint planner. This is only the horizontal warning from 79.12.
    local warned=false
    for _,h in ipairs(s.hazards) do
        if h.hazard=="beam" and h.sourceId==ghost.id and not h.id then warned=true
        elseif h.hazard=="beam" and h.ghostLaser and abs(h.y-ghost.y)<8 then
            -- Keep cover slide continuous across 79.12's own horizontal pulse
            -- while clearStep still verifies live clearance from ghost.y.
        elseif h.hazard~="body" and h.hazard~="pool" then return end
    end
    if not warned then return end
    local chase=approach(s,a,mem,runner,ghost)
    local mx,my=steer(s,a,mem,runner,ghost,accelerate)
    return chase,mx,my
end
return Twins
