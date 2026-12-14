-- Prepare moving hazards once per frame. All candidate inputs share the
-- same time intervals and use continuous relative motion inside each one.
local Danger = {}
local abs,min,max,sqrt,cos,sin=math.abs,math.min,math.max,math.sqrt,math.cos,math.sin
local times={2,4,6,8,11,14,21}
Danger.times=times

local function closest(ax,ay,bx,by)
    local dx,dy=bx-ax,by-ay
    local d=dx*dx+dy*dy
    if d>0.00001 then
        local t=-(ax*dx+ay*dy)/d
        if t>=1 then return bx*bx+by*by end
        if t>0 then ax,ay=ax+t*dx,ay+t*dy end
    end
    return ax*ax+ay*ay
end

-- In the moving beam's local frame it is the fixed interval [0,length].
-- Test the strip and both endpoints. A player can cross the entire beam
-- between two samples, especially when it is rotating.
local function beamDistance(h,ax,ay,bx,by)
    local u,v=ax*h.ux+ay*h.uy,ay*h.ux-ax*h.uy
    local x,y=bx*h.vx+by*h.vy,by*h.vx-bx*h.vy
    local len=h.len
    if v*y<=0 and v~=y then
        local at=u+(x-u)*v/(v-y)
        if at>=0 and at<=len then return 0 end
    end
    local a=max(0,-u,u-len)
    local b=max(0,-x,x-len)
    return min(a*a+v*v,b*b+y*y,closest(u,v,x,y),closest(u-len,v,x-len,y))
end

local function distance(h,ax,ay,bx,by)
    if h.len then return beamDistance(h,ax,ay,bx,by) end
    local d=closest(ax,ay,bx,by)
    if h.radius then
        local far=max(ax*ax+ay*ay,bx*bx+by*by)
        if d>h.radius^2 then return (sqrt(d)-h.radius)^2 end
        if far<h.radius^2 then return (h.radius-sqrt(far))^2 end
        return 0
    end
    return d
end

local function beam(h,z,t0,t)
    if h.dx*h.dx+h.dy*h.dy<0.001 then return end
    local length=sqrt(h.len2)
    local dx,dy=h.dx/length,h.dy/length
    local a,b=h.turn*max(0,t0-(h.delay or 0)),h.turn*max(0,t-(h.delay or 0))
    z.ux,z.uy=dx*cos(a)-dy*sin(a),dy*cos(a)+dx*sin(a)
    z.vx,z.vy=dx*cos(b)-dy*sin(b),dy*cos(b)+dx*sin(b)
    z.len=length
end

function Danger.separation(h,x,y,u,v,t0,t)
    local z={radius=h.radius}
    if h.hazard=="beam" then beam(h,z,t0,t) end
    return distance(z,x-h.x-h.vx*t0,y-h.y-h.vy*t0,u-h.x-h.vx*t,v-h.y-h.vy*t)
end

-- Derive turn rate from two observations. This also handles curved
-- projectiles whose exact steering strength is not exposed to Lua.
local function track(h,old)
    if not old then return 0,1 end
    local d=old.vx*h.vx+old.vy*h.vy
    if d<=0.1 then return 0,1 end
    local turn=math.atan(old.vx*h.vy-old.vy*h.vx,d)
    if abs(turn)>0.21 or abs(turn)<0.001 then turn=0 end
    local accel=1
    if h.accelerating then
        accel=max(0.93,min(1.09,sqrt((h.vx^2+h.vy^2)/(old.vx^2+old.vy^2))))
    end
    return turn,accel
end

-- Some straight shots travel half their reported velocity. Require two
-- consecutive matching displacements on this shot, and drop the correction
-- immediately on a turn, a scripted speed change or a missing observation.
local function halfStep(h,old)
    if not old or h.accelerating or h.changeIn then return false end
    if (h.vx-old.vx)^2+(h.vy-old.vy)^2>0.001 then return false end
    local speed2=h.vx^2+h.vy^2
    local dx,dy=2*(h.x-old.x)-h.vx,2*(h.y-old.y)-h.vy
    return speed2>=1 and dx*dx+dy*dy<=0.0025*speed2
end

local function segment(list,h,p,ax,ay,bx,by,t0,t,r,margin,weight,reach)
    local shape=h.hazard
    local bound=r+margin
    if shape~="beam" and shape~="ring" then
        local extent=bound+reach
        if min(ax,bx)>p.x+extent or max(ax,bx)<p.x-extent
            or min(ay,by)>p.y+extent or max(ay,by)<p.y-extent then return end
    end
    local z={ax=ax,ay=ay,bx=bx,by=by,r=r,margin=margin,weight=weight,limit=bound^2}
    if shape~="beam" and shape~="ring" then
        z.left,z.top=min(ax,bx)-bound,min(ay,by)-bound
        z.right,z.bottom=max(ax,bx)+bound,max(ay,by)+bound
    end
    if shape=="beam" then beam(h,z,t0,t)
    elseif shape=="ring" then z.radius=h.radius end
    list[#list+1]=z
end

-- Distinguish many parallel shots from a volley arriving from several
-- directions. Only the latter needs space to turn in more than one axis.
local function pressure(s)
    if not s.fight or s.build.melee or s.mom or s.withdraw or s.recovery or s.hunter then
        return false,false
    end
    local count,ux,uy=0,0,0
    for _,h in ipairs(s.hazards) do
        if h.hazard=="shot" then
            local speed=sqrt(h.vx*h.vx+h.vy*h.vy)
            if speed>0.1 then
                count=count+1
                ux,uy=ux+h.vx/speed,uy+h.vy/speed
            end
        end
    end
    return count>=2,count>=6 and ux*ux+uy*uy<(count*0.6)^2
end

function Danger.prepare(s,mem,cfg)
    local p=s.p
    -- CGWC 868X: a cooldown of 60 reached zero after 30 logic ticks.
    -- Infer the unit from consecutive samples. A new hit, a gap or a
    -- simulator that counts down by one must not inherit the conversion.
    local inv=p.inv
    if mem.invAt==s.time-1 and mem.inv-inv==2 then inv=inv/2 end
    mem.invAt,mem.inv=s.time,p.inv
    local prev=mem.projectilesAt==s.time-1 and mem.projectiles or {}
    mem.projectiles,mem.projectilesAt={},s.time
    local base=(s.build.fragile and 15 or 11)*cfg.caution
    local speed=max(s.build.moveSpeed,2*abs(p.vx),2*abs(p.vy))
    local steps={{},{},{},{},{},{},{}}
    s.steps=steps
    s.volley,s.surrounded=pressure(s)
    -- Do not interrupt productive firing lanes for parallel volleys.
    local stalled=s.volley and (mem.dry or 0)>max(30,2*(s.build.delay or 0))
    s.followThrough=s.urgent and s.time%3==0 and (s.surrounded or stalled or not s.fight)
        and not s.hunter and not s.withdraw and not s.recovery and not s.mom
    s.rush,s.chased=false,false
    local moving=0
    for _,h in ipairs(s.hazards) do
        local kind=h.hazard
        local solid=kind=="slot" or kind=="exit" or kind=="avoid"
        local contact=kind=="body"
        local shot=kind=="shot"
        local r=h.r+p.r+(shot and 0.8 or 0)+(h.chaser and 5 or 0)
        local margin=solid and 4 or base+(h.chaser and 17 or contact and 5 or 0)
        local dash=false
        if contact and s.fight and not s.build.melee and not s.recovery and not s.withdraw then
            -- A stationary Needle can start moving before the player can
            -- brake. Keep space for the turn even while aiming elsewhere.
            local burst=h.type==EntityType.ENTITY_NEEDLE or h.type==EntityType.ENTITY_GURGLING
                or h.type==EntityType.ENTITY_GURDY_JR
            if burst then
                margin=max(margin,52*cfg.caution)
                dash=h.vx*h.vx+h.vy*h.vy>=36
            end
            if burst or h.vx*h.vx+h.vy*h.vy>=36 then s.rush=true end
            if h.chaser then s.chased=true end
        end
        -- Preserve the physical hit radius, but allow narrow escape gaps.
        if shot and s.surrounded and r<22 then margin=base*8/11 end
        if kind=="barrel" then margin=87*cfg.caution end
        if contact and h.priority>0 and not s.build.melee and s.build.range>125 then
            -- Do not kite a pursuer right into another enemy's muzzle.
            margin=max(margin,78*cfg.caution)
        end
        if contact and h.boom and not s.build.immune and not s.build.melee and s.build.range>=120 then
            margin=max(margin,82*cfg.caution)
        end
        local start=max(h.safeFor or 0,(solid or contact or h.grab) and 0 or inv-4)
        local vx,vy,ax,ay=h.vx,h.vy,h.x,h.y
        local turn,accel=0,1
        if shot or dash then
            local old=prev[h.id]
            if shot then turn,accel=track(h,old) end
            local half=turn==0 and halfStep(h,old)
            mem.projectiles[h.id]={x=h.x,y=h.y,vx=vx,vy=vy,half=half,kind=kind}
            if half and old.half and old.kind==kind then
                vx,vy,dash=vx*0.5,vy*0.5,false
                if h.impact then
                    h.impact.x,h.impact.y=h.x+vx*h.airTime,h.y+vy*h.airTime
                end
            end
        end
        if shot or kind=="beam" or kind=="ring" then moving=moving+1 end
        local cc,ss=cos(turn),sin(turn)
        local t0=0
        for j,t in ipairs(times) do
            local bx,by
            if h.pathX then
                bx,by=h.pathX[t],h.pathY[t]
            elseif turn~=0 or accel~=1 or h.changeIn then
                bx,by=ax,ay
                for k=t0+1,t do
                    if k==h.changeIn then
                        local scale=h.newSpeed/max(0.01,sqrt(vx*vx+vy*vy))
                        vx,vy=vx*scale,vy*scale
                    end
                    vx,vy=(vx*cc-vy*ss)*accel,(vy*cc+vx*ss)*accel
                    bx,by=bx+vx,by+vy
                end
            else bx,by=h.x+vx*t,h.y+vy*t end
            if t>start and (not h.expires or t0<h.expires) then
                local w=h.weight
                if contact and t<=inv-4 then w=w*0.09 end
                if h.fetus and h.age+t<8 then w=w*0.025 end
                local radius=r
                if h.hunter then
                    -- A fresh bomb is a moving obstacle before it becomes
                    -- a blast. Leave an early window to slip around it.
                    radius=min(r,p.r+h.r*0.25+max(0,h.age+t-18)*1.65)
                    w=0.7*w
                end
                segment(steps[j],h,p,ax,ay,bx,by,t0,t,radius,margin,w,speed*min(s.followThrough and 21 or 14,t)+4)
                -- A charging enemy may cover only half the advertised
                -- distance. Avoid cutting through the trailing part of its lane.
                if dash and t<=11 then
                    segment(steps[j],h,p,h.x+vx*t0*0.5,h.y+vy*t0*0.5,h.x+vx*t*0.5,h.y+vy*t*0.5,
                        t0,t,radius+4,margin,w*0.75,speed*t+4)
                end
            end
            ax,ay,t0=bx,by,t
        end
    end
    s.crossfire=moving>=2 and (#steps[3]+#steps[4]+#steps[5])>=3
end

function Danger.loss(list,x,y,u,v)
    local total=0
    local left,right,top,bottom=min(x,u),max(x,u),min(y,v),max(y,v)
    for j=1,#list do
        local z=list[j]
        -- A disjoint swept box rules out even a near miss. Beams and rings
        -- still require their full distance test.
        local d=math.huge
        if not z.left or (right>=z.left and bottom>=z.top and left<=z.right and top<=z.bottom) then
            d=distance(z,x-z.ax,y-z.ay,u-z.bx,v-z.by)
        end
        if d<z.limit then
            local gap=sqrt(d)-z.r
            -- A hit must cost more than a missed shot. Smooth the buffer
            -- outside contact so narrow, real gaps remain usable.
            local amount=49*(1-gap/z.margin)^2
            if gap<0 then amount=amount+1250-20*gap end
            total=total+amount*z.weight
        end
    end
    return total
end

return Danger
