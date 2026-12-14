-- Timing sampled from floor 5 of 60SN M19Z (room 1.953). Each lane is
-- six tiles wide; the pairs retract 24 ticks apart in opposite directions.
local Pilot=include("speedrun_ai.pilot")
local movement=dofile(TEST_ROOT.."/bench/movement.lua")
local cfg=include("speedrun_ai.config")
local G,R=GridEntityType,RoomType
local function simulate(speed,offset,trace,reverse,opts)
    opts=opts or {}
    local p,l,r=fakePlayer(),fakeLevel(),fakeRoom()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    if opts.flipY then reverse=not reverse end
    p.Size=opts.radius or p.Size
    p.Position,p.MoveSpeed,p.bombs=Vector(320,reverse and 400 or 160),speed,0
    l.stage=5
    local origin,dest=reverse and 97 or 71,reverse and 71 or 97
    l:add(origin,1,R.ROOM_DEFAULT,true)
    l:add(dest,2,R.ROOM_BOSS,false)
    r:door(reverse and 3 or 1,origin,R.ROOM_DEFAULT,false)
    r:door(reverse and 1 or 3,dest,R.ROOM_BOSS,false)
    for col=6,13 do r:put(col,2,G.GRID_ROCK,3) end
    for col=3,11 do r:put(col,4,G.GRID_ROCK,3) end
    for col=1,8 do r:put(col,6,G.GRID_ROCK,3) end
    for _,row in ipairs({3,4}) do r:put(13,row,G.GRID_ROCK,3) end
    for row=4,6 do r:put(1,row,G.GRID_ROCK,3) end
    local spikes,clock={},SAMPLES.clock
    local period,safe=opts.period or clock.period,opts.safe or clock.safe
    for j=0,5 do
        for _,cell in ipairs({{6+j,3},{8-j,5}}) do
            local x,y=cell[1],cell[2]
            r:put(x,y,G.GRID_SPIKES_ONOFF,0)
            local tile=r.grids[x+r.w*y]
            tile.ToSpikes=function(self) return self end
            tile.phase=assert(clock.phases[x+r.w*y])
            spikes[#spikes+1]=tile
        end
    end
    if opts.remove then r.grids[opts.remove]=nil end
    if opts.add then r:put(opts.add%r.w,opts.add//r.w,G.GRID_ROCK,3) end
    local transformed={}
    for i,tile in pairs(r.grids) do
        local x,y=i%r.w,i//r.w
        if opts.flipX then x=r.w-1-x end
        if opts.flipY then y=r.h-1-y end
        tile.x,tile.y=40+40*x,120+40*y
        transformed[x+r.w*y]=tile
    end
    r.grids=transformed
    movement.refresh(r)
    local ai=Pilot.new(cfg)
    local contact,turns,wait=nil,0,0
    for t=1,600 do
        world.time,r.frame=t,t
        for _,tile in ipairs(spikes) do
            local cycle=(t+offset-tile.phase)%period
            tile.State=cycle<safe and 1 or 0
            tile.Timeout=(cycle<safe and safe or period)-cycle
        end
        local c=ai:tick(Game(),p)
        movement.step(p,c,r)
        local u,w,my=p.Position.X,p.Position.Y,c.my or 0
        for _,tile in ipairs(spikes) do
            local reach=18+p.Size
            if tile.State==0 and math.abs(u-tile.x)<reach and math.abs(w-tile.y)<reach then contact=contact or t end
        end
        if c.action=="return" then turns=turns+1 end
        if c.action=="waitSpikes" then wait=wait+1 end
        if trace and (t%5==0 or contact==t) then print(t,math.floor(u),math.floor(w),c.action,contact) end
        local exit=reverse and w<169 and my<0 or not reverse and w>391 and my>0
        if exit and math.abs(u-320)<18 then return t,contact~=nil,turns,contact,wait end
    end
    return 0,contact~=nil,turns,contact,wait
end
return simulate
