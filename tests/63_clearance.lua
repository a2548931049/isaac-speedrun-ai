-- GLBR 7Z2Q: moving hazards and the approach to a hazardous breakable.
local Pilot=include("speedrun_ai.pilot")
local Motion=include("speedrun_ai.motion")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local G,K=GridEntityType,GridCollisionClass

do
    local r=fakeRoom()
    r:put(7,4,G.GRID_SPIKES,K.COLLISION_NONE,0)
    r:put(8,4,G.GRID_SPIKES_ONOFF,K.COLLISION_NONE,0)
    r:put(6,4,G.GRID_ROCK_SPIKED,K.COLLISION_SOLID)
    local Arena=include("speedrun_ai.arena")
    local a=Arena.new(r,false)
    check("Static spike is still closed to normal pathfinding",not a:free(320,280,10))
    check("A floor spike cannot stop momentum",a:free(320,280,10,nil,"fixed"))
    check("Fixed spike projection preserves timed hazards and solid rocks",
        not a:free(360,280,10,nil,"fixed") and not a:free(280,280,10,nil,"fixed"))
    check("A flying player has no ground spikes",#Arena.new(r,true).spikes==0)
    local detour=dofile(TEST_ROOT.."/bench/escape.lua").detour
    for _,seed in ipairs({1,10,65,66,128,143,192}) do
        local row=detour(seed)
        check("Keep the pickup reachable while evading a stray shot #"..seed,
            row.clear and row.damage==0 and row.gap>0)
    end
end

local function gate(side,speed)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    world.p,world.room,world.level,world.entities,world.paused=p,r,l,{},false
    p.MoveSpeed=speed
    p.Position=Vector(320-side*49,284)
    p.Velocity=Vector(0,0)
    l:add(side==1 and 85 or 83,1,RoomType.ROOM_BOSS)
    r:door(side==1 and 2 or 0,side==1 and 85 or 83,RoomType.ROOM_BOSS,false)
    for y=1,7 do r:put(7,y,G.GRID_PIT,K.COLLISION_PIT) end
    r:put(7,4,G.GRID_POOP,K.COLLISION_SOLID)
    move.refresh(r)
    local ai=Pilot.new(cfg)
    local function tick()
        world.time=world.time+1
        r.frame=r.frame+1
        return ai:tick(Game(),p)
    end
    for i=1,4 do tick() end
    return tick,p,r,ai
end

for _,side in ipairs({1,-1}) do
    for _,speed in ipairs({1,1.3,1.7,2}) do
        local tick,p,r=gate(side,speed)
        p.Velocity=Vector(side*2.47*speed,-1.05*speed)
        local c=tick()
        check("Brake during a clearing shot",c.action=="breakGrid" and c.sx==side and c.mx*side<0)
        local minDist=math.huge
        local hits=0
        for i=1,9 do
            if c.sx==side then hits=hits+1 end
            move.step(p,c,r)
            minDist=math.min(minDist,math.abs(p.Position.X-320))
            c=tick()
        end
        check("Keep clearance without abandoning the target",minDist>30 and hits>=3)
    end
end

do
    local tick,p,r,ai=gate(1,1.7)
    p.Position=Vector(280,280)
    p.Velocity=Vector(0,0)
    local c=tick()
    check("No drift at a safe firing square",c.mx==0 and c.my==0 and c.sx==1)
    local s=ai.frame
    local h={id=218,type=218,hazard="patrol",x=280,y=225,vx=0,vy=7,r=16,weight=1.8,pathX={},pathY={}}
    for i=1,32 do h.pathX[i],h.pathY[i]=280,225+i*7 end
    s.hazards,s.nearPatrol,s.urgent={h},true,true
    local mx,my=Motion.follow(s,ai.arena,ai.mem,ai.mem.goal,cfg,{guards={}})
    check("A clearing shot can move out of a patrol lane",mx<0 or my>0)
end
