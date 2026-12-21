-- New ordinary-room starts. Controllers get entity observations, never
-- the random stream, steering law, collision verdict or next destinations.
-- Score only a short escape, with tear cooldown, knockback and kills.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local motion=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local min,max,sqrt,cos,sin=math.min,math.max,math.sqrt,math.cos,math.sin
local function no() return false end
local function self(e) return e end
local function anim(e) return e.anim end
local function frame(e) return e.FrameCount%6 end
local function near(x,y,dx,dy)
    local k=max(0,min(1,-(x*dx+y*dy)/max(1e-8,dx*dx+dy*dy)))
    return sqrt((x+k*dx)^2+(y+k*dy)^2)
end
local function run(scene,seed,trace)
    local fight=scene:sub(-6)=="-fight"
    if fight then scene=scene:sub(1,-7) end
    local n,state=seed-1,seed*92821+517
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local enemies,tears={},{}
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,enemies,false
    r.clear,r.blocks=false,{}
    local mirror=n%2==0 and 1 or -1
    local dx,dy=({1,0,-1,0})[1+n//2%4],({0,1,0,-1})[1+n//2%4]
    local wall=dx~=0 and 250 or 130
    local function xy(u,v) return 320+dx*u-dy*mirror*v,280+dy*u+dx*mirror*v end
    local function vec(u,v) return Vector(dx*u-dy*mirror*v,dy*u+dx*mirror*v) end
    local function add(kind,u,v,size,hp,pace,drag)
        local x,y=xy(u,v)
        local e=fakeEntity(kind,x,y)
        e.InitSeed,e.Size,e.HitPoints,e.pace,e.drag=17+#enemies,size,hp,pace,drag
        e.GetSprite,e.ToNPC,e.GetAnimation,e.GetFrame=self,self,anim,frame
        e.TargetPosition,e.V1,e.anim=Vector(0,0),Vector(0,0),"Walk"
        if kind==E.ENTITY_STONEY then
            e.CollisionDamage=0
            e.IsVulnerableEnemy,e.CanShutDoors=no,no
        end
        enemies[#enemies+1]=e
        return e
    end
    local ring=scene=="fly-ring" or scene=="fly-block"
    local swarm=scene=="swarm-wall"
    local fatty=scene=="fatty-wall"
    local spider=scene=="spider-run"
    local u=wall-rand()*82
    local v=(rand()-0.5)*120
    p.Position=Vector(xy(u,v))
    p.Velocity=vec(rand()*4.5-1,rand()*4-2)
    p.MoveSpeed=({0.8,1,1.15})[n//8%3+1]
    p.FireDelay,p.MaxFireDelay=n//24%11,8+n//11%4
    local theta=rand()*2*math.pi
    local radius=44+21*rand()
    local drift=n//5%2==0 and 0.5 or -0.5
    local spin=0.074+0.029*rand()
    local count=ring and (scene=="fly-block" and 5 or 7+n//7%6)
        or swarm and 5+n//7%3 or spider and 1+n//7%2 or 2+n//7%3
    local cx,cy=xy(u-(ring and 121 or 79)-rand()*56,v*0.48)
    if ring then cy=max(157+radius,min(403-radius,cy)) end
    local centreSpeed=1.7+rand()*0.6
    local turn=(rand()-0.5)*1.4
    local heading=vec(cos(turn),sin(turn))
    local spring=rand()*0.22+0.06
    local recoil=2+rand()*4
    for i=1,count do
        if ring then
            local e=add(E.ENTITY_RING_OF_FLIES,0,0,17,5,0,0)
            local a=theta+2*math.pi*i/count
            local x,y=radius*cos(a),radius*sin(a)
            e.Position=Vector(cx+x,cy+y)
            e.Velocity=Vector(heading.X*centreSpeed+mirror*spin*y,heading.Y*centreSpeed-mirror*spin*x)
            e.TargetPosition,e.anim=Vector(cx,cy),"Fly"
        else
            local kind=swarm and E.ENTITY_SWARM or fatty and E.ENTITY_FATTY
                or spider and E.ENTITY_BIGSPIDER or E.ENTITY_GAPER
            local off=(i-(count+1)/2)*(swarm and 19 or 37)
            local x=u-(fatty and 63 or 76)-65*rand()
            local y=max(-110,min(110,off+v*0.55+rand()*18-9))
            local speed=(swarm and 6.3 or fatty and 2.3 or spider and 8.5 or 4.6)*(0.9+rand()*0.2)
            local e=add(kind,x,y,swarm and 14 or 13,swarm and 5 or fatty and 20 or 10,
                speed,swarm and 0.79 or 0.48+0.36*rand())
            e.Velocity=vec(speed*0.72,-off*0.026)
            e.phase,e.turn=i*5+n%17,(rand()-0.5)*0.6
            if swarm then e.anim="Fly" end
        end
    end
    if scene=="fly-block" or fatty then
        for side=-1,1,2 do
            local h=add(E.ENTITY_STONEY,min(wall-8,u+5)-rand()*40,side*(74+28*rand()),15,999,3+rand()*1.5,0.9)
            h.Velocity=vec(0,-side*h.pace*0.7)
        end
    end
    local remaining=count
    local result={seed=seed,room=scene,speed=p.MoveSpeed,phase=theta,drift=drift,ticks=0,
        shots=0,hits=0,kills=0,damage=0,clear=true,gap=math.huge,edgeTicks=0}
    for t=1,fight and 480 or 72 do
        world.time,r.frame=t,60+t
        for _,e in ipairs(enemies) do e.FrameCount=t+48 end
        local x,y,pv=p.Position.X,p.Position.Y,p.Velocity
        local c=ai:tick(Game(),p)
        motion.step(p,c,r)
        local sx,sy=c.sx or 0,c.sy or 0
        if p.FireDelay<=0 and (sx~=0 or sy~=0) then
            local vx,vy=0.54*pv.X+0.66*p.Velocity.X,0.54*pv.Y+0.66*p.Velocity.Y
            if sx*vx<0 then vx=0 end
            if sy*vy<0 then vy=0 end
            tears[#tears+1]={x=x,y=y,vx=10*sx+vx,vy=10*sy+vy,age=0}
            p.FireDelay,result.shots=p.MaxFireDelay+1,result.shots+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        if ring then
            -- The centre steers towards the player while the ring changes
            -- size. Contact resets neither its phase nor the flight speed.
            local u0,v0=x-cx,y-cy
            local k=spring/max(1,sqrt(u0*u0+v0*v0))
            local hx,hy=heading.X*(1-spring)+k*u0,heading.Y*(1-spring)+k*v0
            local q=max(0.001,sqrt(hx*hx+hy*hy))
            heading=Vector(hx/q,hy/q)
            cx,cy=cx+heading.X*centreSpeed,cy+heading.Y*centreSpeed
            theta,radius=theta-mirror*spin,radius+drift
            if radius>70 or radius<41 then drift=-drift end
        end
        for j,e in ipairs(enemies) do
            local a,b=e.Position.X,e.Position.Y
            local vx,vy=e.Velocity.X,e.Velocity.Y
            e.oldX,e.oldY=a,b
            local h=e.Type==E.ENTITY_STONEY
            if ring and not h then
                local angle=theta+2*math.pi*j/remaining
                vx,vy=cx+radius*cos(angle)-a,cy+radius*sin(angle)-b
                local limit=j==1 and 9 or 6
                local q=limit/max(limit,sqrt(vx*vx+vy*vy))
                vx,vy=vx*q,vy*q
                e.TargetPosition,e.V1=Vector(cx,cy),Vector(2*math.pi*j/remaining,radius)
            elseif spider then
                local age=(t+e.phase)%27
                if age==0 or t==1 then
                    e.TargetPosition=Vector(x+pv.X*2,y+pv.Y*2)
                end
                local u0,v0=e.TargetPosition.X-a,e.TargetPosition.Y-b
                local k=age<10 and 0.44*e.pace/max(1,sqrt(u0*u0+v0*v0)) or 0
                vx,vy=vx*0.56+k*u0,vy*0.56+k*v0
            else
                local u0,v0=x-a,y-b
                local d=e.drag
                local k=(1-d)*e.pace/max(1,sqrt(u0*u0+v0*v0))
                local bias=h and 0 or (swarm and 0.6 or 0.18)*sin((t+e.phase)*0.16)+e.turn
                vx,vy=vx*d+k*(u0-bias*v0),vy*d+k*(v0+bias*u0)
            end
            local ax=max(60+e.Size,min(580-e.Size,a+vx))
            local ay=max(140+e.Size,min(420-e.Size,b+vy))
            e.Position,e.Velocity=Vector(ax,ay),Vector(ax-a,ay-b)
            if h then
                local ux,uy=p.Position.X-ax,p.Position.Y-ay
                local d=sqrt(ux*ux+uy*uy)
                if d>0 and d<p.Size+e.Size then
                    local q=(p.Size+e.Size)/d
                    p.Position=Vector(max(70,min(570,ax+ux*q)),max(150,min(410,ay+uy*q)))
                end
            end
        end
        local px,py=p.Position.X,p.Position.Y
        if min(px-70,570-px,py-150,410-py)<=10 then result.edgeTicks=result.edgeTicks+1 end
        for _,e in ipairs(enemies) do
            if e.CollisionDamage>0 then
                local gap=near(x-e.oldX,y-e.oldY,px-x-e.Velocity.X,py-y-e.Velocity.Y)-p.Size-e.Size
                result.gap=min(result.gap,gap)
            end
        end
        result.ticks=t
        if trace then print(t,px,py,c.mx,c.my,remaining,result.gap) end
        -- Simultaneous contact and a lethal tear count as contact.
        if result.gap<0 then result.damage,result.contact=1,t break end
        for j=#tears,1,-1 do
            local z=tears[j]
            local at,first=nil,math.huge
            for i,e in ipairs(enemies) do
                local rx,ry=z.x-e.oldX,z.y-e.oldY
                local u0,v0=z.vx-e.Velocity.X,z.vy-e.Velocity.Y
                if near(rx,ry,u0,v0)<e.Size+5 and rx*rx+ry*ry<first then at,first=i,rx*rx+ry*ry end
            end
            z.x,z.y,z.age=z.x+z.vx,z.y+z.vy,z.age+1
            if at then
                local e=enemies[at]
                if e.CollisionDamage>0 then
                    e.HitPoints,result.hits=e.HitPoints-p.Damage,result.hits+1
                    if e.HitPoints<=0 then
                        table.remove(enemies,at)
                        remaining,result.kills=remaining-1,result.kills+1
                    else
                        e.Velocity=Vector(e.Velocity.X+recoil*z.vx/10,e.Velocity.Y+recoil*z.vy/10)
                    end
                end
            end
            if at or z.age>25 or not motion.free(r,z.x,z.y,4) then table.remove(tears,j) end
        end
        if remaining==0 then break end
    end
    if fight then
        result.clear=remaining==0
        result.timeout=not result.clear and result.damage==0
    end
    return result
end
local scenarios={}
for _,name in ipairs({"fly-ring","fly-block","swarm-wall","gaper-wall","fatty-wall","spider-run"}) do
    scenarios[name],scenarios[name.."-fight"]=run,run
end
return scenarios
