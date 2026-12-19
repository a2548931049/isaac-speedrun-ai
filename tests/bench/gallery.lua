-- FXSY XL42, Basement 1.778. A symmetric plate enclosure. The movable
-- barrel at (480,320) is an NPC, not another breakable grid tile.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K=GridEntityType,GridCollisionClass
local map={"xxxxT...Txxxx","x...........x","..TxTxxxTxT..","..x...P...x..",
    "..TxTxxxTxM..","x...........x","xxxxT...Txxxx"}

return function(seed,trace)
    local n=seed-1
    local p,r,l,ai=fakePlayer(),fakeRoom(),fakeLevel(),Pilot.new(cfg)
    world.p,world.room,world.level,world.paused,world.entities=p,r,l,false,{}
    r.clear=false
    local top=n%2==1
    local sx=({320,299,305,340})[1+n//2%4]
    p.Position=Vector(sx,top and 160 or 400)
    p.MoveSpeed=({1,0.8,1.4,1.8})[1+n//8%4]
    p.bombs,p.FireDelay=1-n//32%2,n//2%4*3
    p.red,p.maxRed,p.items[614]=8,8,true
    local barrels={}
    for y,line in ipairs(map) do
        for x=1,#line do
            local k,i=line:sub(x,x),y*15+x
            if k=="P" then r:put(x,y,G.GRID_PRESSURE_PLATE,0,0)
            elseif k=="x" then r:put(x,y,G.GRID_ROCK,K.COLLISION_SOLID)
            elseif k=="T" or k=="M" then
                local pos=r:GetGridPosition(i)
                barrels[i]={x=pos.X,y=pos.Y,hp=2}
                if k=="T" then r:put(x,y,G.GRID_TNT,K.COLLISION_OBJECT)
                else world.entities={fakeEntity(EntityType.ENTITY_MOVABLE_TNT,pos.X,pos.Y)} end
            end
        end
    end
    move.refresh(r)
    local row={seed=seed,speed=p.MoveSpeed,room="1.778",variant=top and "north" or "south",
        loadout="bombs-"..p.bombs,ticks=360,timeout=true,clear=false,damage=0,shots=0,hits=0,switches=0}
    -- Judge independently of the pilot. Only actual impacts remove
    -- obstacles. Simulate two hits per barrel and immediate propagation.
    local function burst(i)
        local c=barrels[i]
        if not c then return end
        barrels[i],r.grids[i]=nil,nil
        if i==86 then world.entities={} end
        if (p.Position.X-c.x)^2+(p.Position.Y-c.y)^2<101^2 then row.damage=1 end
        for j,other in pairs(barrels) do
            if (c.x-other.x)^2+(c.y-other.y)^2<=80^2 then burst(j) end
        end
    end
    local tears,prev={},nil
    for t=1,row.ticks do
        world.time,r.frame=t,t
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local c=ai:tick(Game(),p)
        local g=ai.mem.goal
        if g and g.barrel and not row.hitsAt then
            if prev and prev~=g.barrel then row.switches=row.switches+1 end
            prev=g.barrel
        end
        if trace then print(t,x,y,c.action,g and g.key,c.sx,c.sy,row.hits) end
        if c.use=="bomb" then row.spent=true break end
        move.step(p,c,r)
        local sx,sy=c.sx or 0,c.sy or 0
        if p.FireDelay<=0 and (sx~=0 or sy~=0) then
            row.shots=row.shots+1
            row.first=row.first or t
            p.FireDelay=p.MaxFireDelay+1
            tears[#tears+1]={x=x,y=y,vx=sx*10+v.X,vy=sy*10+v.Y,life=25}
        end
        p.FireDelay=math.max(0,p.FireDelay-1)
        for j=#tears,1,-1 do
            local b=tears[j]
            b.x,b.y,b.life=b.x+b.vx,b.y+b.vy,b.life-1
            local i=math.floor((b.x-20)/40)+15*math.floor((b.y-100)/40)
            if barrels[i] then
                row.hits,row.hitsAt=row.hits+1,row.hitsAt or t
                barrels[i].hp=barrels[i].hp-1
                if barrels[i].hp==0 then burst(i) move.refresh(r) end
                table.remove(tears,j)
            elseif b.life<=0 or r:GetGridCollision(i)~=0 then table.remove(tears,j) end
        end
        if (p.Position.X-320)^2+(p.Position.Y-280)^2<16^2 then
            row.clear,row.timeout,row.ticks=true,false,t
            break
        end
    end
    return row
end
