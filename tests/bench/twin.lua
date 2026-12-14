-- GZA0 BMWS room 5.2052. Four starts sampled before damage from 79.0.
-- Only this pursuer is simulated. Re-steer toward the moving player,
-- without revealing its future turn or the trial's speed to the pilot.
local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local move=dofile(TEST_ROOT.."/bench/movement.lua")
local starts={
    {1210,295,387,4.1,0.1,222,394,4.4,-0.2,6},
    {1276,376,282,-1.6,3.7,380,246,0.4,6.7,0},
    {1435,262,245,-0.1,-2.3,249,327,0.7,-5.7,9},
    {1475,362,288,-1.2,4.0,362,245,0.6,6.3,5},
}
local grid="################.............##...x.....x...##.x.x..x..x...##.x.........x.##...x..x..x.x.##...x.....x...##.............################"
return function(seed,trace)
    local n=seed-1
    local q=starts[1+n%4]
    local sx,sy=n//4%2==0 and 1 or -1,n//8%2==0 and 1 or -1
    local speed=({5.2,6,6.8})[1+n//16%3]
    local radius=n//48%2==0 and 14 or 16
    local function pos(x,y) return Vector(320+sx*(x-320),280+sy*(y-280)) end
    local ai,p,r,l=Pilot.new(cfg),fakePlayer(),fakeRoom(),fakeLevel()
    world.room,world.level,world.p=r,l,p
    r.kind,r.clear=RoomType.ROOM_BOSS,false
    for i=0,#grid-1 do
        if grid:sub(i+1,i+1)=="x" then
            r:put(7+sx*(i%15-7),4+sy*(i//15-4),GridEntityType.GRID_ROCK,GridCollisionClass.COLLISION_SOLID)
        end
    end
    move.refresh(r)
    p.Position,p.Velocity,p.FireDelay=pos(q[2],q[3]),Vector(sx*q[4],sy*q[5]),q[10]
    local h=fakeEntity(EntityType.ENTITY_GEMINI,0,0)
    h.Position,h.Velocity=pos(q[6],q[7]),Vector(sx*q[8],sy*q[9])
    h.IsBoss,h.Size,h.HitPoints=function() return true end,radius,100
    world.entities={h}
    local contact,shots,gap=nil,0,math.huge
    for t=1,26 do
        world.time,r.frame=t,t+90
        local x,y=h.Position.X,h.Position.Y
        local dx,dy=p.Position.X-x,p.Position.Y-y
        local c=ai:tick(Game(),p)
        if p.FireDelay<=0 and ((c.sx or 0)~=0 or (c.sy or 0)~=0) then
            shots,p.FireDelay=shots+1,11
        end
        p.FireDelay=math.max(0,p.FireDelay-1)
        move.step(p,c,r)
        local rate=speed/math.max(1,math.sqrt(dx*dx+dy*dy))
        local vx,vy=0.45*h.Velocity.X+0.55*dx*rate,0.45*h.Velocity.Y+0.55*dy*rate
        if not move.free(r,x+vx,y,radius) then vx=0 end
        if not move.free(r,x+vx,y+vy,radius) then vy=0 end
        h.Position,h.Velocity=Vector(x+vx,y+vy),Vector(vx,vy)
        local d=math.sqrt((p.Position.X-x-vx)^2+(p.Position.Y-y-vy)^2)
        if d<radius+p.Size then contact=contact or t end
        gap=math.min(gap,d)
        if trace then print(t,c.action,p.Position.X,p.Position.Y,x,y,d) end
    end
    return {seed=seed,speed=p.MoveSpeed,room="5.2052",loadout="standard",phase=q[1],radius=radius,
        mutation="chase "..speed.." mirror "..n//4%4,ticks=26,clear=true,shots=shots,hits=0,
        damage=contact and 1 or 0,contact=contact,gap=gap}
end
