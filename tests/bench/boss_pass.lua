-- Short charge and pursuit tests. Randomise entry momentum, distance,
-- launch timing, wall side and movement speed. Only the live sprite,
-- target and current velocity are exposed to the pilot.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local min,max,sqrt=math.min,math.max,math.sqrt
local function self(e) return e end
local function yes() return true end
local function sprite(e) return e.anim end
local function frame(e) return e.frame end
local kinds={
    famine={E.ENTITY_FAMINE,0,25,"5.4014"}, dangle={E.ENTITY_DINGLE,1,20,"5.1121"},
    ["dangle-wall"]={E.ENTITY_DINGLE,1,20,"5.1121"},
    turdling={E.ENTITY_GURGLING,2,13,"5.5148"}, queen={E.ENTITY_CHUB,2,18,"5.3273"},
    tether={E.ENTITY_GEMINI,0,13,"5.2051"}, globin={E.ENTITY_GLOBIN,0,13,"1.327"},
    column={E.ENTITY_GLOBIN,0,13,"column"},
    skinny={E.ENTITY_SKINNY,2,13,"1.1056"},
}
local function simulate(scene,seed,trace)
    local jolt=scene=="famine-jolt"
    if jolt then scene="famine" end
    local kind=kinds[scene]
    local n=seed-1
    local state=seed*7919+137
    local function rand()
        state=state*48271%2147483647
        return state/2147483647
    end
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    local function vec(x,y) return Vector(sx*x,sy*y) end
    local function pos(x,y) return Vector(320+sx*x,280+sy*y) end
    local pack=scene=="globin" or scene=="skinny" or scene=="column"
    local chase=pack or scene=="tether"
    local speed=({0.8,1,1.2})[1+n//4%3]
    local drift=rand()*5-2.5
    local wall=65+rand()*52
    local distance=68+rand()*105
    local lead=3+n//12%9
    local px,py=70+rand()*110,wall+rand()*26-13
    local kick,sign,dragY
    if jolt then
        -- An impulse during a horizontal pass, followed by damping
        -- and acceleration back in the opposite direction. No future
        -- velocity or launch time is passed to the controller.
        wall=rand()*86
        py=wall+rand()*60-30
        distance=116+rand()*97
        kick,sign,dragY=3+rand()*2.2,n//12%2==0 and 1 or -1,0.74+0.1*rand()
        lead=2+n//24%7
    end
    local slide=scene=="dangle-wall"
    if slide then
        wall=90+rand()*28
        py=min(126,wall-17+rand()*29)
        distance=125+rand()*122
    end
    if chase then px,py=155+rand()*68,82+rand()*39 end
    if scene=="column" and seed>240 then
        -- A projecting wall breaks the slide at the end of the lane.
        -- Leave an exit toward the centre like the inner bend in 1.1052.
        px,py=160+rand()*38,95+rand()*32
        for y=1,2 do
            r:put(7+6*sx,4+sy*(4-y),GridEntityType.GRID_WALL,GridCollisionClass.COLLISION_WALL)
        end
    end
    p.Position,p.Velocity,p.MoveSpeed,p.FireDelay=pos(px,py),vec(rand()*4-1,drift),speed,n%11
    r.clear,r.blocks=false,{}
    if scene=="column" then move.refresh(r) end
    r.kind=pack and RoomType.ROOM_DEFAULT or RoomType.ROOM_BOSS
    local enemies={}
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,enemies
    local function add(x,y,variant)
        local e=fakeEntity(kind[1],0,0)
        e.Size,e.InitSeed,e.HitPoints=kind[3],101+#enemies,120
        e.Position,e.Variant,e.TargetPosition=pos(x,y),variant,Vector(0,0)
        e.GetSprite,e.ToNPC,e.GetAnimation,e.GetFrame=self,self,sprite,frame
        e.anim,e.frame,e.V1="WalkHori",1,Vector(0,0)
        if not pack then e.IsBoss=yes end
        enemies[#enemies+1]=e
        return e
    end
    local main=add(px-distance,wall,kind[2])
    if slide and n//3%2==0 then
        -- Closely spaced slicks along the other side of the lane. Their
        -- cost is visible, but only contact with an enemy is scored.
        for i=-5,5 do
            local e=fakeEntity(E.ENTITY_EFFECT,0,0)
            e.Variant,e.SpawnerType=EffectVariant.CREEP_SLIPPERY_BROWN,main.Type
            e.Position,e.Size,e.Scale=pos(px+16*i,wall-51+1.5*i),17,1
            e.ToEffect,e.FrameCount,e.InitSeed=self,20,200+i
            enemies[#enemies+1]=e
        end
    end
    local pace,drag=4.1+rand(),0.3+rand()*0.4
    if scene=="famine" then
        main.TargetPosition=pos(px-distance+15,wall)
        main.Velocity=vec(-1,0)
    elseif scene=="turdling" or scene=="queen" then
        -- The first Charge sprite can still show horizontal motion.
        main.Position=pos(px-15+30*rand(),py-distance)
        main.Velocity=vec(1+3*rand(),0)
        main.V1=vec(0,scene=="queen" and 1 or 1.3)
        lead=0
    elseif chase then
        local a=0.2+rand()*1.05
        local d=48+rand()*70
        main.Position=pos(px-d*math.cos(a),py-d*math.sin(a))
        if scene=="tether" then
            pace=6.2+0.8*rand()
            add(px-155,py-70,10)
        elseif scene=="column" then
            -- Several ordinary Globins following on the same side,
            -- with a variable angle to the wall and a staggered rear.
            main.Position=pos(px-d,py+rand()*32-16)
            add(px-d-28,py-12+rand()*20,0)
            add(px-d-60,py-40+rand()*26,0)
            add(px-d-114,py-10+rand()*22,0)
        else
            if scene=="skinny" then pace=2.8+rand() end
            add(px-110,py+4,kind[2])
            add(px-12,py-114,scene=="globin" and 1 or 2)
        end
        for _,e in ipairs(enemies) do
            local x,y=p.Position.X-e.Position.X,p.Position.Y-e.Position.Y
            local k=pace/sqrt(x*x+y*y)
            e.Velocity=Vector(x*k,y*k)
        end
    end
    local gap,contact,shots=math.huge,nil,0
    local limit=chase and 36 or lead+21
    local ux,uy
    for t=1,limit do
        local age=t-lead
        local x,y=p.Position.X,p.Position.Y
        world.time,r.frame=t,t+40
        main.frame=t
        if scene=="famine" then
            main.anim=age<=6 and "AttackDashStart" or "AttackDash"
            main.frame=age<=6 and 24+age or age-6
        elseif scene=="dangle" or slide then
            main.anim=age< -5 and "BeforeSlide" or "Slide"
            main.frame=age< -5 and 26+age or 6+age
        elseif scene=="turdling" then
            main.anim=t==1 and "ChargeRight" or (sy==1 and "ChargeDown" or "ChargeUp")
        elseif scene=="queen" then
            main.anim=sy==1 and "WalkAttack01Down" or "WalkAttack01Up"
        end
        local c=ai:tick(Game(),p)
        if p.FireDelay<1 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        for i,e in ipairs(enemies) do
            if slide and i>1 then break end
            local bx,by=e.Position.X,e.Position.Y
            local dx,dy=e.Velocity.X,e.Velocity.Y
            if chase then
                -- The pursuer reacts to the actual route. A single
                -- recoil temporarily reduces its velocity, not its pace.
                local k=(1-drag)*pace/max(1,sqrt((x-bx)^2+(y-by)^2))
                if e.Variant==10 then k=k*0.65 end
                dx,dy=dx*drag+(x-bx)*k,dy*drag+(y-by)*k
                if t==lead then dx,dy=dx*0.36,dy*0.36 end
            elseif scene=="famine" and age>=0 then
                dx=sx*14
                if jolt then
                    if age==0 then dy=sy*sign*kick
                    elseif age<=10 then dy=dy*dragY-sy*sign*0.45
                    else dy=dy*0.8 end
                else dy=sy*1.8*math.sin(age*0.35) end
            elseif (scene=="dangle" or slide) and age>=0 then
                if not ux then
                    local d=sqrt((x-bx)^2+(y-by)^2)
                    ux,uy=(x-bx)/d,(y-by)/d
                end
                local v=min(17.5,10+age*0.8)
                if slide then
                    -- A free Dangle slide accelerates beyond 17.6. A tear
                    -- can also deflect its heading during the approach.
                    v=min(24,50-40*0.98^age)
                    if age==7 and n//2%2==0 then
                        local angle=0.16*sy
                        ux,uy=ux*math.cos(angle)-uy*math.sin(angle),uy*math.cos(angle)+ux*math.sin(angle)
                    end
                end
                dx,dy=v*ux,v*uy
            elseif scene=="turdling" then
                dx,dy=dx*0.9,dy*0.9+sy*1.3
            elseif scene=="queen" then
                dx,dy=dx*0.65+sx*0.9*math.sin(0.5*t),dy*0.6+4*sy
            end
            if not move.free(r,bx+dx,by,e.Size) then dx=0 end
            if not move.free(r,bx+dx,by+dy,e.Size) then dy=0 end
            local u,v=x-bx,y-by
            local a,b=p.Position.X-x-dx,p.Position.Y-y-dy
            local f=max(0,min(1,-(u*a+v*b)/max(1e-9,a*a+b*b)))
            gap=min(gap,sqrt((u+f*a)^2+(v+f*b)^2)-p.Size-e.Size)
            e.Position,e.Velocity=Vector(bx+dx,by+dy),Vector(dx,dy)
        end
        if gap<0 then contact=contact or t end
        if trace then print(t,p.Position.X,p.Position.Y,c.action,main.Position.X,main.Position.Y,gap) end
    end
    return {seed=seed,room=kind[4],speed=speed,drift=drift,phase=lead,ticks=limit,
        clear=true,damage=contact and 1 or 0,contact=contact,gap=gap,shots=shots,hits=0}
end

return function(scene,seed,trace)
    if kinds[scene] or scene=="famine-jolt" then return simulate(scene,seed,trace) end
end
