-- Drive the public callbacks as a small deterministic engine. All transitions
-- below require an actual movement, fire or item command from main.lua.
-- This is a plumbing test, not an emulator or a prediction of win rate.
local E,K,R,C,A,H,M = EntityType,PickupVariant,RoomType,CollectibleType,ButtonAction,InputHook,ModCallbacks
local Arena=include("speedrun_ai.arena")
local p=fakePlayer()
local metrics={purchases=0,choices=0,locked=0,foes=0,activations=0,floors=0,hearts=0,rooms=0}
local room,level,rooms,doors,arena,stage,index
local game=Game()
game.TimeCounter=0
world.p=p
world.entities={}
world.down,world.tap,world.paused=nil,nil,false
p.keys,p.coins,p.bombs=0,15,0
p.red=4
p.active,p.charge=C.COLLECTIBLE_BOOK_OF_BELIAL,3
local function button(action)
    return callbacks[M.MC_INPUT_ACTION](nil,p,H.GET_ACTION_VALUE,action)
end
local function pickup(x,y,variant,sub,price,option)
    local e=fakeEntity(E.ENTITY_PICKUP,x,y)
    e.Variant,e.SubType,e.Price,e.OptionsPickupIndex=variant,sub,price or 0,option or 0
    return e
end
local function addRoom(i,id,kind,entities)
    local r=fakeRoom()
    r.frame,r.kind,r.content=0,kind,entities or {}
    for _,e in ipairs(r.content) do if e.Type>=10 and e.Type<1000 then r.clear=false end end
    rooms[i],doors[i]=r,{}
    level:add(i,id,kind,false)
end
local function connect(from,slot,to,locked)
    local function addDoor(i,j,d,lock)
        rooms[i]:door(d,j,rooms[j].kind,lock)
        doors[i][d]={target=j,locked=lock}
    end
    addDoor(from,to,slot,locked)
    addDoor(to,from,(slot+2)%4,false)
end
local function enter(i,x,y)
    index,level.index,room=i,i,rooms[i]
    world.room,world.entities=room,room.content
    level.rooms[i].VisitedCount=level.rooms[i].VisitedCount+1
    room.frame=0
    p.Position,p.Velocity=Vector(x,y),Vector(0,0)
    arena=Arena.new(room,false)
    metrics.rooms=metrics.rooms+1
    callbacks[M.MC_POST_NEW_ROOM]()
    assert(button(A.ACTION_LEFT)==nil,"held into next room")
end
local function makeFloor(n,final)
    stage,level,rooms,doors=n,fakeLevel(),{},{}
    level.stage,world.level=n,level
    metrics.floors=metrics.floors+1
    addRoom(84,0,R.ROOM_DEFAULT)
    addRoom(85,1,R.ROOM_DEFAULT,{fakeEntity(E.ENTITY_GAPER,425,280)})
    local boss=fakeEntity(E.ENTITY_GURDY,320,240)
    boss.Size,boss.HitPoints,boss.IsBoss=29,23,function() return true end
    addRoom(86,2,R.ROOM_BOSS,{boss})
    rooms[86].final=final
    connect(84,2,85,false)
    connect(85,2,86,false)
    if n==1 then
        addRoom(72,3,R.ROOM_TREASURE,{
            pickup(240,280,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_BELT,0,1),
            pickup(400,280,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_SACRED_HEART,0,1)})
        world.quality[C.COLLECTIBLE_SACRED_HEART],world.quality[C.COLLECTIBLE_BELT]=4,1
        connect(85,1,72,false)
    elseif n==2 then
        addRoom(98,3,R.ROOM_SHOP,{pickup(320,280,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_HOLY_MANTLE,15)})
        world.quality[C.COLLECTIBLE_HOLY_MANTLE]=4
        connect(85,3,98,true)
    elseif n==3 then
        for row=1,6 do rooms[84]:put(10,row,GridEntityType.GRID_ROCK,3) end
    end
    enter(84,320,280)
    callbacks[M.MC_POST_NEW_LEVEL]()
end
local function reward()
    room.clear,level.rooms[index].Clear=true,true
    metrics.foes=metrics.foes+1
    if room.kind~=R.ROOM_BOSS then
        world.entities[1]=pickup(320,280,K.PICKUP_KEY,KeySubType.KEY_NORMAL)
        return
    end
    if room.final then
        world.entities[1]=pickup(320,280,K.PICKUP_BIGCHEST,1)
    else
        room:put(7,2,GridEntityType.GRID_TRAPDOOR,0)
        if stage==6 then
            world.entities[1]=pickup(240,360,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_POLAROID,0,2)
            world.entities[2]=pickup(400,360,K.PICKUP_COLLECTIBLE,C.COLLECTIBLE_NEGATIVE,0,2)
        elseif stage==8 then
            local light=fakeEntity(E.ENTITY_EFFECT,440,280)
            light.Variant=EffectVariant.HEAVEN_LIGHT_DOOR
            world.entities[1]=light
        elseif stage==1 then
            world.entities[1]=pickup(320,360,K.PICKUP_HEART,HeartSubType.HEART_FULL)
        end
    end
end

local function tryTouch(x,y)
    for k,e in ipairs(world.entities) do
        if (x-e.Position.X)^2+(y-e.Position.Y)^2<22^2 then
            if e.Type==E.ENTITY_PICKUP then
                if e.Variant==K.PICKUP_BIGCHEST then return "won" end
                if e.Price>0 then
                    assert(p.coins>=e.Price,"unaffordable purchase")
                    p.coins=p.coins-e.Price
                    metrics.purchases=metrics.purchases+1
                end
                if e.Variant==K.PICKUP_KEY then p.keys=p.keys+1
                elseif e.Variant==K.PICKUP_HEART then p.red=6 metrics.hearts=metrics.hearts+1
                elseif e.Variant==K.PICKUP_COLLECTIBLE then
                    p.items[e.SubType]=true
                    if e.SubType==C.COLLECTIBLE_SACRED_HEART then p.Damage=8 p.TearFlags=TearFlags.TEAR_HOMING end
                    if e.OptionsPickupIndex>0 then
                        metrics.choices=metrics.choices+1
                        assert(e.SubType==C.COLLECTIBLE_SACRED_HEART or e.SubType==C.COLLECTIBLE_NEGATIVE,"wrong option")
                    end
                end
                if e.OptionsPickupIndex>0 then
                    room.content={} world.entities=room.content
                else table.remove(world.entities,k) end
                return
            elseif e.Type==E.ENTITY_EFFECT and e.Variant==EffectVariant.HEAVEN_LIGHT_DOOR then
                assert(stage==8 and p.items[C.COLLECTIBLE_NEGATIVE],"wrong exit for short route")
                makeFloor(10,true)
                return
            end
        end
    end
    if room.kind==R.ROOM_BOSS and room.clear and not room.final and (x-320)^2+(y-200)^2<18^2 then
        assert(stage~=8,"ignored short exit")
        makeFloor(stage+1,false)
        return
    end
end
local function tick()
    game.TimeCounter=game.TimeCounter+1
    room.frame,world.time=room.frame+1,world.time+1
    callbacks[M.MC_POST_UPDATE]()
    local function get(action)
        local v=button(action)
        assert(type(v)=="number" and v>=0 and v<=1,tostring(world.log))
        return v
    end
    local mx,my=get(A.ACTION_RIGHT)-get(A.ACTION_LEFT),get(A.ACTION_DOWN)-get(A.ACTION_UP)
    local sx,sy=get(A.ACTION_SHOOTRIGHT)-get(A.ACTION_SHOOTLEFT),get(A.ACTION_SHOOTDOWN)-get(A.ACTION_SHOOTUP)
    if get(A.ACTION_ITEM)>0 then
        assert(p.charge==3 and room.kind==R.ROOM_BOSS and not room.clear,"active timing")
        p.charge=0
        metrics.activations=metrics.activations+1
    end
    local x,y=p.Position.X,p.Position.Y
    if not room.clear and room.frame%8==0 then
        local e=world.entities[1]
        local dx,dy=e.Position.X-x,e.Position.Y-y
        if dx*sx+dy*sy>0 and math.abs(dx*sy-dy*sx)<=e.Size+8 and dx*dx+dy*dy<=250^2 then
            e.HitPoints=e.HitPoints-p.Damage
            if e.HitPoints<=0 then
                table.remove(world.entities,1)
                reward()
            end
        end
    end
    local vx,vy=p.Velocity.X*0.78+mx*0.96,p.Velocity.Y*0.78+my*0.96
    local u,v=x+1.5*p.Velocity.X+0.5*vx,y+1.5*p.Velocity.Y+0.5*vy
    if room.clear then
        local slot
        if math.abs(y-280)<17 then
            if u<73 and mx<0 then slot=0 elseif u>567 and mx>0 then slot=2 end
        elseif math.abs(x-320)<17 then
            if v<153 and my<0 then slot=1 elseif v>407 and my>0 then slot=3 end
        end
        local d=slot and doors[index][slot]
        if d then
            if d.locked then
                assert(p.keys>0,"missing key")
                p.keys,d.locked=p.keys-1,false
                metrics.locked=metrics.locked+1
                room:door(slot,d.target,rooms[d.target].kind,false)
            end
            local start={{560,280},{320,400},{80,280},{320,160}}
            enter(d.target,table.unpack(start[slot+1]))
            return
        end
    end
    if arena:free(u,y,10) then x=u else vx=0 end
    if arena:free(x,v,10) then y=v else vy=0 end
    p.Position,p.Velocity=Vector(x,y),Vector(vx,vy)
    if room.clear then return tryTouch(x,y) end
end

dofile(MOD_ROOT.."/main.lua")
makeFloor(1,false)
callbacks[M.MC_POST_GAME_STARTED](nil,false)
world.tap=Keyboard.KEY_F7
callbacks[M.MC_POST_RENDER]()
world.tap=nil
callbacks[M.MC_POST_RENDER]()
local win=false
for t=1,7200 do
    if tick()=="won" then win=true break end
end
check(("Campaign stopped on floor %d room %d at %.0f,%.0f"):format(stage,index,p.Position.X,p.Position.Y),win)
check("Every simulated fight cleared",metrics.foes==18 and metrics.floors==9)
check("Unlocked shop, paid once",metrics.locked==1 and metrics.purchases==1 and p.coins==0)
check("Made both mutually exclusive choices",metrics.choices==2 and p.items[C.COLLECTIBLE_HOLY_MANTLE])
check("Used charged active once",metrics.activations==1)
check("Recovered health before descending",metrics.hearts==1 and p.red==6)
callbacks[M.MC_POST_GAME_END](nil,false)
check("No input leakage on ending",button(A.ACTION_RIGHT)==nil and world.log:find("Win"))
print(("Simulated run reached the ending across %d floors, %d room entries and %d fights."):format(
    metrics.floors,metrics.rooms,metrics.foes))
