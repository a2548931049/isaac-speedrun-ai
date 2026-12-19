-- KDD4 X9EG, floor 5 / 1.1298. Reconstruct the two remaining stationary
-- enemies and the recorded corridor. Missing creep positions are hypotheses.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,E,K=GridEntityType,EntityType,GridCollisionClass
local grid={"...xxxxxxx...","....xx.xx....","....x...x....","......p......",
            "....x...x....","....xx.xx....","...xxxxxxx..."}
local function yes() return true end
local function self(obj) return obj end
return function(seed,trace)
    local n=seed-1
    local sx,sy=n%2==0 and 1 or -1,n//2%2==0 and 1 or -1
    local speed=({1,0.8,1.3,1.7})[1+n//4%4]
    local depth=n//16%3
    local function point(x,y) return 320+(x-320)*sx,280+(y-280)*sy end
    local p,r,l= fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    p.Position,p.MoveSpeed=Vector(point(190,370)),speed
    p.Damage,p.MaxFireDelay,p.FireDelay=3.5,8.3,0
    r.clear,l.stage=false,5
    for j,line in ipairs(grid) do
        for i=1,#line do
            local mark=line:sub(i,i)
            if mark~="." then
                r:put(i,j,mark=="p" and G.GRID_POOP or G.GRID_ROCK,K.COLLISION_SOLID)
            end
        end
    end
    move.refresh(r)
    local pools,foes={},{}
    local function pool(x,y)
        local h=fakeEntity(E.ENTITY_EFFECT,point(x,y))
        h.Variant,h.SpawnerType,h.Size,h.ToEffect,h.Scale=EffectVariant.CREEP_BLACK,E.ENTITY_GUSH,19,self,1
        pools[#pools+1]=h
    end
    pool(202,363)
    if depth>=1 then
        for _,xy in ipairs({{132,256},{136,365},{190,312},{203,260},{278,305}}) do pool(xy[1],xy[2]) end
    end
    if depth>=2 then
        for y=200,360,40 do for x=200,400,40 do pool(x,y) end end
    end
    for _,y in ipairs({360,200}) do
        local e=fakeEntity(E.ENTITY_GUSH,point(320,y))
        e.CollisionDamage,e.HitPoints,e.Size,e.CanShutDoors=0,20,13,yes
        foes[#foes+1]=e
    end
    local ai,shots,hit,tears,poop=Pilot.new(cfg),0,0,{},2
    local dry,peak=0,0
    local function result(t)
        return {ticks=t,clear=#foes==0,timeout=#foes>0,damage=0,shots=shots,hits=hit,
            peakDry=peak,seed=seed,speed=speed,room="1.1298",variant=depth,loadout="tears"}
    end
    for t=1,720 do
        world.time,r.frame=17832+t,200+t
        world.entities={}
        for _,e in ipairs(pools) do world.entities[#world.entities+1]=e end
        for _,e in ipairs(foes) do world.entities[#world.entities+1]=e end
        local c=ai:tick(Game(),p)
        local x,y=p.Position.X,p.Position.Y
        if trace then print(t,x,y,c.action,c.mx,c.my,c.sx,c.sy,#foes,poop) end
        if p.FireDelay<1 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            p.FireDelay=p.FireDelay+p.MaxFireDelay+1
            shots=shots+1
            tears[#tears+1]={x=x,y=y,dx=10*c.sx+p.Velocity.X,dy=10*c.sy+p.Velocity.Y,life=24}
        end
        p.FireDelay=math.max(0,p.FireDelay-1)
        move.step(p,c,r)
        -- Apply a fixed drag while physically on overlapping black patches.
        -- No HP loss is attributed to this surface. This is a movement test.
        for _,h in ipairs(pools) do
            if (h.Position.X-x)^2+(h.Position.Y-y)^2<(p.Size+h.Size)^2 then
                p.Velocity=Vector(p.Velocity.X*0.7,p.Velocity.Y*0.7)
                break
            end
        end
        dry=dry+1
        for j=#tears,1,-1 do
            local b=tears[j]
            b.x,b.y,b.life=b.x+b.dx,b.y+b.dy,b.life-1
            local i=math.floor((b.x-20)/40)+15*math.floor((b.y-100)/40)
            local remove=b.life<=0 or r:GetGridCollision(i)~=0
            if i==67 and poop>0 then
                poop=poop-1
                if poop==0 then r.grids[67]=nil move.refresh(r) end
            elseif not remove then
                for k,e in ipairs(foes) do
                    if (e.Position.X-b.x)^2+(e.Position.Y-b.y)^2<(e.Size+5)^2 then
                        e.HitPoints=e.HitPoints-p.Damage
                        dry,hit,remove=0,hit+1,true
                        if e.HitPoints<=0 then table.remove(foes,k) end
                        break
                    end
                end
            end
            if remove then table.remove(tears,j) end
        end
        peak=math.max(peak,dry)
        if #foes==0 then return result(t) end
    end
    return result(720)
end
