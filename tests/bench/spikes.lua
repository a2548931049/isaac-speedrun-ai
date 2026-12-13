-- Timing sampled from floor 5 of 60SN M19Z (room 1.953). Each lane is
-- six tiles wide; the pairs retract 24 ticks apart in opposite directions.
local Pilot,Arena=include("speedrun_ai.pilot"),include("speedrun_ai.arena")
local cfg=include("speedrun_ai.config")
local G,R=GridEntityType,RoomType
local function simulate(speed,offset,trace)
    local p,l,r=fakePlayer(),fakeLevel(),fakeRoom()
    world.p,world.room,world.level,world.entities=p,r,l,{}
    p.Position,p.MoveSpeed,p.bombs=Vector(320,160),speed,0
    l.stage=5
    l:add(71,1,R.ROOM_DEFAULT,true)
    l:add(97,2,R.ROOM_BOSS,false)
    r:door(1,71,R.ROOM_DEFAULT,false)
    r:door(3,97,R.ROOM_BOSS,false)
    for col=6,13 do r:put(col,2,G.GRID_ROCK,3) end
    for col=3,11 do r:put(col,4,G.GRID_ROCK,3) end
    for col=1,8 do r:put(col,6,G.GRID_ROCK,3) end
    for _,row in ipairs({3,4}) do r:put(13,row,G.GRID_ROCK,3) end
    for row=4,6 do r:put(1,row,G.GRID_ROCK,3) end
    local spikes={}
    for j=0,5 do
        for _,cell in ipairs({{6+j,3},{8-j,5}}) do
            local x,y=cell[1],cell[2]
            r:put(x,y,G.GRID_SPIKES_ONOFF,0)
            local tile=r.grids[x+r.w*y]
            tile.ToSpikes=function(self) return self end
            tile.x,tile.y,tile.phase=40+40*x,120+40*y,11+24*(j//2)
            spikes[#spikes+1]=tile
        end
    end
    local arena,ai=Arena.new(r,false),Pilot.new(cfg)
    local damage,turns=false,0
    for t=1,600 do
        world.time,r.frame=t,t
        for _,tile in ipairs(spikes) do
            local cycle=(t+offset-tile.phase)%120
            tile.State,tile.Timeout=cycle<60 and 1 or 0,60-cycle%60
        end
        local c=ai:tick(Game(),p)
        local x,y,v=p.Position.X,p.Position.Y,p.Velocity
        local mx,my=c.mx or 0,c.my or 0
        if math.abs(mx)<0.025 then mx=0 end
        if math.abs(my)<0.025 then my=0 end
        local k=0.98*speed+0.155*(mx*v.X+my*v.Y)
        local drag=mx==0 and my==0 and 0.775 or 0.62
        local vx,vy=v.X*drag+mx*k,v.Y*drag+my*k
        local u,w=x+1.456*v.X+0.544*vx,y+1.456*v.Y+0.544*vy
        if not arena:free(u,y,10,nil,true) then u,vx=x,0 end
        if not arena:free(u,w,10,nil,true) then w,vy=y,0 end
        p.Position,p.Velocity=Vector(u,w),Vector(vx,vy)
        for _,tile in ipairs(spikes) do
            if tile.State==0 and math.abs(u-tile.x)<28 and math.abs(w-tile.y)<28 then damage=true end
        end
        if c.action=="return" then turns=turns+1 end
        if trace and (t%5==0 or damage) then print(t,math.floor(u),math.floor(w),c.action,damage) end
        if w>391 and math.abs(u-320)<18 and my>0 then return t,damage,turns end
    end
    return 0,damage,turns
end
return simulate
