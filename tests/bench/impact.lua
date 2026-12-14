-- A shot can miss the player's body and still explode nearby.
-- Test the distance at impact, without telling the pilot when to move.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E=EntityType
local function start(seed,room)
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.paused=p,r,l,false
    local n=seed-1
    local side=n%2==0 and 1 or -1
    p.MoveSpeed=({1.3,0.8,1,1.6})[1+n//2%4]
    r.clear,l.stage=false,3
    local row={seed=seed,speed=p.MoveSpeed,room=room,loadout="standard",clear=true,
        shots=0,hits=0,damage=0,mutation=side==1 and "left" or "right"}
    return ai,p,r,row,side,n//8
end

local function score(row,p,x,y,at)
    row.gap=math.sqrt((p.Position.X-x)^2+(p.Position.Y-y)^2)
    row.ticks=at
    if row.gap<80+p.Size then row.damage,row.contact=1,at end
    return row
end

local function fuse(seed,trace)
    -- Mirror the t247 approach to the TNT in 1.1008. Place a tear
    -- already in flight. The shot timing and drift are varied.
    local ai,p,r,row,side,n=start(seed,"1.1008")
    local function x(u) return 320+side*(u-320) end
    local at=({9,12,15})[1+n%3]
    row.phase=at
    local y=n<3 and 280 or 270
    for j=1,7 do
        for i=1+j%2,4,2 do
            local kind=j==4 and i==3 and GridEntityType.GRID_TNT or GridEntityType.GRID_ROCK
            r:put(7+(i-7)*side,j,kind,GridCollisionClass.COLLISION_OBJECT)
        end
    end
    move.refresh(r)
    p.Position,p.Velocity=Vector(x(278),259),Vector(-4.5*side,1.6)
    local foe=fakeEntity(E.ENTITY_MINISTRO,x(80),160)
    local tear=fakeEntity(E.ENTITY_TEAR,x(180+at*10),y)
    tear.Size,tear.Velocity=5,Vector(-side*10,0)
    world.entities={foe,tear}
    for t=1,at do
        world.time,r.frame=t,t+60
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        tear.Position=Vector(tear.Position.X-side*10,y)
        if trace then print(t,c.action,p.Position.X,p.Position.Y,tear.Position.X) end
    end
    return score(row,p,x(160),280,at)
end

local function arc(seed,trace)
    local ai,p,r,row,side,n=start(seed,"arc")
    local at=({12,16,20})[1+n%3]
    local offset=({-55,-30,30,55})[1+n//3]
    row.phase,row.variant=at,offset
    move.refresh(r)
    p.Position,p.Velocity=Vector(320,280),Vector(0,0.5)
    local foe=fakeEntity(E.ENTITY_GURGLE,320-185*side,280)
    local h=fakeEntity(E.ENTITY_PROJECTILE,foe.Position.X,280+offset)
    h.ProjectileFlags,h.SpawnerType,h.Size=ProjectileFlags.EXPLODE,E.ENTITY_GURGLE,6
    h.HasProjectileFlags=function(self,f) return (self.ProjectileFlags & f)~=0 end
    h.Velocity=Vector(6*side,0)
    h.FallingAccel,h.FallingSpeed=0.9,10
    world.entities={foe,h}
    for t=1,at do
        local left=at-t+1
        h.Height=-10*left
        h.Position=Vector(320-6*side*left,280+offset)
        world.time,r.frame,h.FrameCount=t,50+t,t
        local c=ai:tick(Game(),p)
        move.step(p,c,r)
        if trace then print(t,c.action,p.Position.X,p.Position.Y,h.Height) end
    end
    return score(row,p,320,280+offset,at)
end

return {arc=arc,fuse=fuse}
