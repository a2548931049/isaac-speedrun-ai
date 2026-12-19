-- Feed only current engine fields to Pilot. No attack schedule, hit windows,
-- recorded player positions or simulator verdicts are accessible via Game().
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K,W=GridEntityType,GridCollisionClass,WeaponType
local sqrt,min,max,abs=math.sqrt,math.min,math.max,math.abs
local function self(e) return e end
local function sprite(e) return e.anim end
local function frame(e) return e.frame end
local function playing(e,a) return e.anim==a end
local function yes() return true end
local function no() return false end
local function endpoint(e) return e.tip end
local function circle(e) return e.Radius~=nil end
local gear={knife=W.WEAPON_KNIFE,ring=W.WEAPON_TECH_X,brim=W.WEAPON_BRIMSTONE,
    lung=W.WEAPON_MONSTROS_LUNGS,ludo=W.WEAPON_LUDOVICO_TECHNIQUE,laser=W.WEAPON_LASER,
    sword=W.WEAPON_SPIRIT_SWORD,rocket=W.WEAPON_ROCKETS,bomb=W.WEAPON_BOMBS,
    axe=W.WEAPON_NOTCHED_AXE,bone=W.WEAPON_BONE,whip=W.WEAPON_UMBILICAL_WHIP}
local tiles={
    ["#"]={G.GRID_WALL,K.COLLISION_WALL},x={G.GRID_ROCK,K.COLLISION_OBJECT},
    p={G.GRID_POOP,K.COLLISION_OBJECT},["~"]={G.GRID_PIT,K.COLLISION_PIT},
    s={G.GRID_SPIKES,0},["!"]={G.GRID_ROCK_SPIKED,K.COLLISION_OBJECT},
    ["+"]={G.GRID_PRESSURE_PLATE,0}
}

local function roomFor(s)
    local r=fakeRoom()
    r.kind,r.clear,r.w,r.h,r.blocks=s.room or 1,false,#s.grid[1],#s.grid,{}
    function r:IsPositionInRoom(v)
        return v.X>40 and v.X<40*self.w and v.Y>120 and v.Y<80+40*self.h
    end
    for row,line in ipairs(s.grid) do
        for col=1,r.w do
            local key=line:sub(col,col)
            local tile=tiles[key]
            if tile then
                r:put(col-1,row-1,tile[1],tile[2])
                local edge=row==1 or row==r.h or col==1 or col==r.w
                if not edge and (key=="#" or (tile[2]~=0 and not s.fly)) then
                    r.blocks[#r.blocks+1]=r:GetGridPosition((row-1)*r.w+col-1)
                end
            end
        end
    end
    return r
end

local function observe(a,h)
    local e=fakeEntity(a.type,h.x,h.y)
    e.Variant,e.SubType,e.InitSeed,e.Size=a.variant or 0,a.sub or 0,a.id or h.i+2000,a.r
    e.FrameCount,e.SpawnerType=h.age,a.source or 0
    if a.kind=="beam" or a.kind=="ring" then
        e.ToLaser,e.GetEndPoint,e.IsCircleLaser=self,endpoint,circle
        e.tip,e.Timeout,e.Radius=Vector(h.x+h.u,h.y+h.v),h.timeout,a.ring
        if a.kind=="ring" then e.Velocity=Vector(h.u,h.v) end
        if a.turn then e.IsActiveRotating,e.RotationSpd=true,a.turn end
    else
        e.Velocity=Vector(h.u,h.v)
        if a.kind=="bomb" then
            e.ToBomb,e.IsFetus,e.RadiusMultiplier=self,false,1
        elseif a.kind=="shot" and a.flags then
            e.FrameCount,e.ProjectileFlags=h.age+(a.age or 0),a.flags
            e.HasProjectileFlags=function(o,mask) return (o.ProjectileFlags & mask)~=0 end
        elseif a.kind=="body" then
            e.GetSprite,e.ToNPC,e.GetFrame,e.GetAnimation,e.IsPlaying=self,self,frame,sprite,playing
            e.anim,e.frame=a.anim or "Idle",(a.frame or 1)+h.age
            e.V1=Vector(table.unpack(a.v1 or {0,0}))
            e.TargetPosition=Vector(table.unpack(a.target or {0,0}))
            e.HitPoints=h.hp or a.hp or 25
            if a.boss then e.IsBoss=yes end
            if a.passive then e.CollisionDamage=0 end
            if a.invulnerable then e.IsVulnerableEnemy=no end
            if e.Type==EntityType.ENTITY_ETERNALFLY then
                e.CanShutDoors=no
                if a.parent then e.IsVulnerableEnemy=no end
            end
            if e.Type==EntityType.ENTITY_PITFALL then
                -- A moving hole is observable but can't be attacked. The
                -- engine applies the fall indirectly after contact.
                e.IsActiveEnemy,e.CanShutDoors,e.IsVulnerableEnemy=no,no,no
                e.HitPoints,e.CollisionDamage=0,0
            elseif e.Type==EntityType.ENTITY_POKY or e.Type==EntityType.ENTITY_MASK then
                e.CanShutDoors,e.IsVulnerableEnemy=no,no
            end
            if a.air and h.age<a.air then e.EntityCollisionClass=0 end
        elseif a.kind=="pool" or a.kind=="sky" then
            e.ToEffect,e.Scale=self,1
        end
    end
    return e
end

-- Signed distance from the player disc to *active* shapes. In particular,
-- the end of the rendered ray and its collision axis can disagree.
local function clearance(p,shapes)
    local gap,which=math.huge,0
    for _,h in ipairs(shapes) do
        if h.active then
            local x,y=p.Position.X-h.x,p.Position.Y-h.y
            if h.dx then
                local k=max(0,min(1,(x*h.dx+y*h.dy)/max(1e-9,h.dx^2+h.dy^2)))
                x,y=x-k*h.dx,y-k*h.dy
            end
            local d=abs(sqrt(x*x+y*y)-(h.ring or 0))-p.Size-h.radius
            if d<gap then gap,which=d,h.i end
        end
    end
    return gap,which
end

-- Branch off the candidate's actual prefix as late as possible. This is
-- a constructive counterexample, not a proof that other escapes don't exist.
local function escape(s,r,trace,speed,hit)
    for start=hit-1,1,-1 do
        local f=trace[start]
        local best
        for j=0,16 do
            local angle=j*math.pi/8
            local c={mx=j==16 and 0 or math.cos(angle),my=j==16 and 0 or math.sin(angle)}
            local p={Position=Vector(f[1],f[2]),Velocity=Vector(f[3],f[4]),MoveSpeed=speed,Size=10}
            local path,margin={},math.huge
            for t=start+1,s.ticks do
                move.step(p,c,r)
                local gap=clearance(p,s.frames[t])
                margin=min(margin,gap)
                if margin<0 then break end
                path[#path+1]={p.Position.X,p.Position.Y}
            end
            if margin>=0 and (not best or best.margin<margin) then
                best={start=start,mx=c.mx,my=c.my,path=path,margin=margin}
            end
        end
        if best then return best end
    end
end

return function(s,trial,diagnose)
    local p,r,l=fakePlayer(),roomFor(s),fakeLevel()
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    l.stage=s.stage or 1
    local x,y,vx,vy=table.unpack(s.player)
    p.MoveSpeed,p.Position,p.Velocity=trial.speed,Vector(x,y),Vector(vx+trial.driftX,vy+trial.driftY)
    p.CanFly,p.weapon,p.FireDelay=s.fly or false,gear[s.build] or W.WEAPON_TEARS,s.cooldown or 0
    p.Damage,p.MaxFireDelay,p.red,p.soul,p.bombs=s.damage or 3.5,(s.delay or 11)-1,s.hearts or 6,0,0
    local ai,trace=Pilot.new(cfg),{}
    local hit,cause,margin,exposure=nil,nil,math.huge,0
    for t,shapes in ipairs(s.frames) do
        world.time,r.frame,world.entities=(s.start or 1)+t-1,(s.roomFrame or 30)+t-1,{}
        local byId,links={},{}
        for _,h in ipairs(shapes) do
            local a=s.actors[h.i]
            -- An explosion footprint is a scoring event, never an NPC
            -- warning or a future cue available to the decision engine.
            if a.kind~="spike" and a.kind~="blast" then
                local e=observe(a,h)
                world.entities[#world.entities+1]=e
                e.Exists=yes
                byId[e.InitSeed]=e
                if a.parent then links[e]=a.parent end
            end
        end
        for e,key in pairs(links) do e.Parent=byId[key] end
        -- The position at the start of this update is already committed.
        local gap,nearest=clearance(p,shapes)
        margin=min(margin,gap)
        if gap<0 then
            if not hit then hit,cause=t,nearest end
            exposure=exposure+1
        end
        local c=ai:tick(Game(),p)
        local hazards=ai.frame.hazards
        trace[t]={p.Position.X,p.Position.Y,p.Velocity.X,p.Velocity.Y,c.mx or 0,c.my or 0,
            c.action,gap<math.huge and gap or false,nearest,#hazards,c.sx or 0,c.sy or 0,
            c.target and c.target.id or 0}
        if p.FireDelay<1 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            p.FireDelay=p.FireDelay+p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
    end
    local alt
    if diagnose and hit then alt=escape(s,r,trace,p.MoveSpeed,hit) end
    return {contact=hit,cause=cause,gap=margin,exposure=exposure,trace=trace,escape=alt}
end
