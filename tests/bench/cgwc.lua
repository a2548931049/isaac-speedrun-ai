-- Short movement probes from CGWC 868X. These test evasive inputs, not
-- complete fights. Positions, timing and the terrain come from the trace.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local E,C=EntityType,CollectibleType
local abs,sqrt,max,min=math.abs,math.sqrt,math.max,math.min

-- Measured centre positions of the chasing twin, t2095 through t2152.
-- Keep its speed profile, but steer toward the simulated player each tick.
local chase={{0,238,286},{3,221,286},{6,211,283},{9,195,282},{12,177,282},
    {15,168,282},{18,152,282},{21,135,283},{24,124,283},{27,109,291},
    {30,101,300},{32,102,308},{33,103,314},{36,112,329},{39,126,341},
    {42,134,352},{45,147,354},{48,164,360},{51,180,372},{54,186,382},{57,188,389}}
local speeds={}
for i=1,#chase-1 do
    local a,b=chase[i],chase[i+1]
    local v=sqrt((b[2]-a[2])^2+(b[3]-a[3])^2)/(b[1]-a[1])
    for t=a[1]+1,b[1] do speeds[t]=v end
end

-- Positions and velocities during the hop into the north wall, t11766
-- through t11781 in the first floor-five retest. Contact resumes at +15.
local hop={{326,246,-0.3,-3.9},{325,232,-0.4,-4.7},{324,217,-0.4,-5.2},
    {323,201,-0.4,-5.4},{322,185,-0.4,-5.5},{320,174,-0.2,1.1}}

-- A longer jump, t12023-12055. At +33 the observed count changed from
-- one to four and the player took contact damage near (318,409).
local leap={{307,222,-0.2,0.9},{305,229,-0.8,3},{302,241,-1.2,4.4},
    {298,256,-1.4,5.2},{293,272,-1.5,5.5},{289,289,-1.5,5.5},
    {284,305,-1.4,5.2},{280,319,-1.3,4.7},{277,331,-0.9,3.1},
    {276,336,-0.3,1.2},{275,337,0,-0.1},{275,337,0,-0.1}}

local recovery=dofile(TEST_ROOT.."/bench/recovery.lua")
return function(scene,seed,trace)
    if scene=="recovery" then return recovery(seed,trace,leap) end
    local n=seed-1
    local gemini=scene=="gemini"
    local adds=scene=="reinforcements"
    local jumping=scene=="landing" or adds
    local flipX,flipY=n%2==1,n//2%2==1
    local function pos(x,y) return Vector(flipX and 640-x or x,flipY and 560-y or y) end
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level=p,r,l
    r.clear,r.kind,l.stage=false,RoomType.ROOM_BOSS,gemini and 2 or 5
    local walls=gemini and {16,17,27,28,31,43,48,52,53,56,78,81,82,86,91,103,106,107,117,118}
        or {36,42,65,69,92,98}
    for _,i in ipairs(walls) do
        local x,y=i%15,i//15
        r:put(flipX and 14-x or x,flipY and 8-y or y,GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
    end
    move.refresh(r)
    local e=fakeEntity(gemini and E.ENTITY_GEMINI or E.ENTITY_MONSTRO2,0,0)
    e.InitSeed,e.IsBoss=79,function() return true end
    e.GetSprite=function() return {GetAnimation=function() return "Idle" end} end
    p.items[C.COLLECTIBLE_20_20],p.Damage=true,2.8
    local delay,limit,beam
    if gemini then
        p.Position,p.Velocity=pos(104,287),Vector(flipX and 0.5 or -0.5,flipY and -0.4 or 0.4)
        p.ShotSpeed,p.soul,p.FireDelay=1.16,2,n//4%11
        e.Position,e.HitPoints,e.Size=pos(238,286),126,({12,15,18})[1+n//44%3]
        limit=#speeds
    elseif jumping then
        local offset=(n//4%3-1)*10
        p.Position=adds and pos(282+offset,329) or pos(327+offset,150)
        if adds then p.Velocity=Vector(flipX and -1.6 or 1.6,flipY and -2.7 or 2.7) end
        p.MoveSpeed=({0.8,1,1.3})[1+n//12%3]
        p.ShotSpeed,p.MaxFireDelay,p.FireDelay=1.32,6.3,0
        e.HitPoints,e.Size=448,30
        e.IsVulnerableEnemy=function(self) return self.ground end
        e.TargetPosition=adds and pos(280,320) or pos(320,174)
        if adds then e.GetSprite=function() return {GetAnimation=function() return "Jump" end} end end
        limit=adds and 34 or 16
    else
        -- Two different starting lanes, based on t12545 and t12748.
        local north=n//4%2==0
        p.Position=north and pos(229,172) or pos(103,224)
        e.Position=north and pos(389,186) or pos(236,229)
        p.MoveSpeed=({0.8,1,1.3})[1+n//8%3]
        p.ShotSpeed,p.MaxFireDelay,p.FireDelay=1.32,6.3,2
        e.HitPoints,e.Size=430,30
        delay=13+4*(n//24%2)
        limit=delay+32
        beam=fakeEntity(E.ENTITY_LASER,e.Position.X,e.Position.Y)
        beam.InitSeed,beam.Size,beam.Parent=7,16,e
        beam.ToLaser=function(self) return self end
        beam.IsCircleLaser=function() return false end
        beam.GetEndPoint=function() return Vector(flipX and 580 or 60,beam.Position.Y) end
    end
    local gap,contact,shots=math.huge,nil,0
    for t=1,limit do
        world.time,r.frame=t,t+40
        world.entities={e}
        local x,y=p.Position.X,p.Position.Y
        if gemini then
            local dx,dy=x-e.Position.X,y-e.Position.Y
            local scale=speeds[t]/max(1,sqrt(dx*dx+dy*dy))
            e.Velocity=Vector(dx*scale,dy*scale)
        elseif jumping then
            local index=1+(t-1)//3
            local samples=adds and leap or hop
            local a,b=samples[index],samples[min(#samples,index+1)]
            local dt=(t-1)%3/3
            local function at(k) return a[k]+(b[k]-a[k])*dt end
            e.Position=pos(at(1),at(2))
            e.Velocity=Vector(at(3)*(flipX and -1 or 1),at(4)*(flipY and -1 or 1))
            e.ground=t>=limit-(adds and 1 or 0)
            e.EntityCollisionClass=e.ground and 4 or EntityCollisionClass.ENTCOLL_NONE
            if e.ground and (x-e.Position.X)^2+(y-e.Position.Y)^2<(p.Size+e.Size)^2 then contact=t end
            if adds and t==limit then
                -- The exact spawn point was not logged. Model the contact
                -- area from the nearby death burst at (320,398).
                local add=pos(320,398)
                if (x-add.X)^2+(y-add.Y)^2<(p.Size+12)^2 then contact=t end
            end
        elseif t>delay then
            beam.Timeout=limit-t+1
            world.entities[2]=beam
            -- The beam is already live before the next input takes effect.
            local dx=(e.Position.X-x)*(flipX and -1 or 1)
            if dx>=0 and abs(y-e.Position.Y)<p.Size+beam.Size then contact=contact or t end
        end
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,p.MaxFireDelay+1
        end
        p.FireDelay=max(0,p.FireDelay-1)
        move.step(p,c,r)
        e.Position=Vector(e.Position.X+e.Velocity.X,e.Position.Y+e.Velocity.Y)
        local distance=sqrt((p.Position.X-e.Position.X)^2+(p.Position.Y-e.Position.Y)^2)
        gap=min(gap,distance)
        if not jumping and distance<e.Size+p.Size then contact=contact or t end
        if trace and (t%3==0 or t==contact) then print(t,x,y,c.action,distance,contact) end
    end
    return {seed=seed,speed=p.MoveSpeed,room=gemini and "5.2053" or "5.1069",loadout="20-20",
        mutation=("mirror-%d"):format(n%4),phase=delay or (jumping and limit-1 or n//4%11),radius=e.Size,
        ticks=limit,clear=true,damage=contact and 1 or 0,contact=contact,shots=shots,hits=0,gap=gap}
end
