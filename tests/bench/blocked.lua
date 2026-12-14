-- 7J0C DX4H, 1.121. Two stationary spiders are walled off from the
-- central aisle. Grid damage, tear flight and collision are independent
-- of the controller. Neither time nor firing alone opens a barricade.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G=GridEntityType
local map="################....p...p....##pxxxx...xxxxp##.............##......f......##.............##pxxxx...xxxxp##....p...p....################"
local max=math.max
return function(seed,trace)
    local n=seed-1
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local speed=({1.3,0.8,1,1.6})[1+n//4%4]
    local mode=n//32%3
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused=p,r,l,false
    r.clear,l.stage=false,2
    p.Position,p.MoveSpeed=Vector(320-240*sx,280),speed
    p.MaxFireDelay,p.FireDelay,p.Damage=n//16%2==0 and 5.3 or 10,0,2.52
    local function tile(x,y,c)
        if c=="p" or c=="x" then
            r:put(x,y,c=="p" and G.GRID_POOP or G.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
            r.grids[y*r.w+x].hp=c=="p" and 4 or nil
        end
    end
    for i=0,#map-1 do
        local c=map:sub(i+1,i+1)
        if c~="p" or mode==0 then tile(i%15,i//15,c) end
    end
    if mode==2 then
        -- Reach a clear line by first opening a passage perpendicular
        -- to it. The original wall stays solid for the entire trial.
        for _,y in ipairs({2,6}) do
            for x=1,13 do tile(x,y,x==7 and "p" or "x") end
        end
    end
    move.refresh(r)
    local foes,tears={},{}
    for d=-1,1,2 do
        local offset=mode==0 and d==1 and 240 or 200
        local h=fakeEntity(EntityType.ENTITY_SPIDER,320+offset*sx*d,280+120*sy*d)
        h.HitPoints,h.Size=6.5,10
        foes[#foes+1]=h
    end
    local flame=fakeEntity(EntityType.ENTITY_FIREPLACE,320,280)
    flame.HitPoints=8
    local row={seed=seed,speed=speed,room="1.121",variant=mode,mutation=sx.."/"..sy,
        loadout="delay-"..p.MaxFireDelay,clear=false,ticks=500,damage=0,hits=0,shots=0,broken=0,stone=0}
    local function impact(b)
        if b.x<60 or b.x>580 or b.y<140 or b.y>420 then return true end
        local i=math.floor((b.x-20)/40)+15*math.floor((b.y-100)/40)
        local g=r.grids[i]
        if g then
            if g.hp then
                g.hp=g.hp-1
                if g.hp==0 then
                    r.grids[i],row.broken=nil,row.broken+1
                    move.refresh(r)
                end
            else row.stone=row.stone+1 end
            return true
        end
        for j,h in ipairs(foes) do
            if (h.Position.X-b.x)^2+(h.Position.Y-b.y)^2<(h.Size+5)^2 then
                h.HitPoints=h.HitPoints-p.Damage
                row.hits=row.hits+1
                if h.HitPoints<=0 then table.remove(foes,j) end
                return true
            end
        end
    end
    for t=1,row.ticks do
        world.time,r.frame,world.entities=t,t,{flame}
        for _,h in ipairs(foes) do table.insert(world.entities,h) end
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local c=ai:tick(Game(),p)
        local ax,ay=c.sx or 0,c.sy or 0
        move.step(p,c,r)
        if trace then print(t,x,y,c.action,ax,ay,row.broken,row.hits,row.stone) end
        if p.FireDelay<=0 and (ax~=0 or ay~=0) then
            local dx=0.54*v.X+0.66*p.Velocity.X
            local dy=0.54*v.Y+0.66*p.Velocity.Y
            tears[#tears+1]={x=x,y=y,vx=10*ax+(ax*dx<0 and 0 or dx),vy=10*ay+(ay*dy<0 and 0 or dy),life=25}
            p.FireDelay=p.MaxFireDelay+1
            row.shots=row.shots+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        for j=#tears,1,-1 do
            local b=tears[j]
            b.life=b.life-1
            for k=1,3 do
                b.x,b.y=b.x+b.vx/3,b.y+b.vy/3
                if impact(b) or b.life<=0 then table.remove(tears,j) break end
            end
        end
        for _,e in ipairs(world.entities) do
            if (p.Position.X-e.Position.X)^2+(p.Position.Y-e.Position.Y)^2<(p.Size+e.Size)^2 then
                row.damage,row.contact=1,row.contact or t
            end
        end
        if #foes==0 then row.ticks,row.clear=t,true break end
    end
    row.timeout=not row.clear
    return row
end
