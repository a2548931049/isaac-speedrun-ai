-- Fake room and engine lifecycle, including the public start/stop hotkeys.
local rules=dofile("IsaacArena/arena_logic.lua")
local defaults=dofile("IsaacArena/arena_settings.lua")
local c,p=rules.parse("2a 1.121 10x2,12.0x1 3 7 40",defaults)
assert(p.stageType==1 and p.roomCommand=="goto d.121" and #p.enemies==3 and c.rounds==3)
assert(rules.seed(c,1,1)~=rules.seed(c,2,1))
c.fixed=true
assert(rules.seed(c,1,1)==rules.seed(c,2,1))
for _,bad in ipairs({"0 start 10x1 3 7 40","2a 1.121 10x0 3 7 40","1 start 10x4,,12x1 3 7 40",
    "1 1.1 10x65 1 7 20","1 start 10x1 0 7 40","1 start 10x1 3 0 40","1 1.2;restart 10x1 3 7 40"}) do
    assert(not pcall(rules.parse,bad,c))
end
local r=rules.newRound(10,100,6)
assert(not rules.observe(r,11,6))
assert(rules.observe(r,12,4)==2 and r.hits==1)
assert(rules.observe(r,12,3)==1 and r.hits==1 and r.lost==3)
assert(not rules.outcome(r,20,150,false,true,30))
assert(not rules.outcome(r,21,160,false,false,30))
assert(not rules.outcome(r,40,450,false,true,30))
local result,frames,ms=rules.outcome(r,43,480,false,true,30)
assert(result=="clear" and frames==30 and ms==350)
assert(rules.outcome(r,43,480,true,true,30)=="dead")
assert(rules.outcome(r,43,480,false,false,30)=="timeout")
local s=rules.totals()
rules.add(s,r,"clear",30)
r=rules.newRound(1,1,6)
rules.add(s,r,"timeout",1500)
rules.add(s,r,"clear",90)
assert(rules.summary(s):find("clean=1 rate=33.33 mean=2.000 median=2.000 p95=3.000",1,true))

local C={MC_EXECUTE_CMD=1,MC_POST_GAME_STARTED=2,MC_PRE_GAME_EXIT=3,MC_POST_NEW_ROOM=4,
    MC_ENTITY_TAKE_DMG=5,MC_POST_UPDATE=6,MC_INPUT_ACTION=7,MC_POST_GAME_END=8,MC_POST_RENDER=9}
ModCallbacks,EntityType,PlayerType=C,{ENTITY_PLAYER=1,ENTITY_GAPER=10},{PLAYER_ISAAC=0}
Keyboard={KEY_F2=2,KEY_F3=3}
local pressed,elapsed,t,log,handlers,npc,resetCount=nil,0,0,{}, {},nil,0
local engine={Challenge=0}
local player={Type=1,hp=6}
local clock={rate=1,setRate=function(self,rate) self.rate=rate end}
local pilot={hold=function() end,step=function() end,reset=function() resetCount=resetCount+1 end}
function Vector(x,y)
    return setmetatable({X=x,Y=y,LengthSquared=function() return x*x+y*y end},
        {__sub=function(a,b) return Vector(a.X-b.X,a.Y-b.Y) end})
end
local vector=Vector
Vector=setmetatable({Zero=vector(0,0)},{__call=function(_,x,y) return vector(x,y) end})
local start=Vector(238,266)
assert(rules.positions({},start,1,{{358,262}})[1].X==358)
assert(not pcall(rules.positions,{},start,1,{{240,280}}))
assert(not pcall(rules.positions,{},start,2,{{358,262},{380,280}}))
c.spawns={{358,262}}
assert(not pcall(rules.validate,c))
function RegisterMod()
    return {AddCallback=function(_,id,f) handlers[id]=f end}
end
function Game() return engine end
function engine:GetLevel() return self end
function engine:GetRoom() return self end
function engine:GetSeeds() return self end
function engine:GetStartSeedString() return "ABCD EFGH" end
function engine:GetCurrentRoomDesc() return {Data={Type=1,Variant=2}} end
function engine:IsPaused() return false end
function engine:GetFrameCount() return t end
function engine:GetNumPlayers() return 1 end
function engine:GetStage() return 1 end
function engine:GetStageType() return 0 end
function engine:IsGreedMode() return false end
function engine:GetGridSize() return 2 end
function engine:GetGridIndex() return 0 end
function engine:GetGridEntity() return nil end
function engine:GetGridPosition(i) return Vector(100+200*i,200) end
function engine:GetCenterPos() return self:GetGridPosition(0) end
function engine:IsPositionInRoom() return true end
function engine:GetGridCollisionAtPos() return 0 end
function engine:IsClear() return self.clear end
function engine:SetClear(v) self.clear=v end
function engine:Spawn(kind,v,pos,vel,owner,sub,seed)
    npc={Type=kind,Variant=v,SubType=sub,Position=pos,InitSeed=seed,
        ToNPC=function(self) return self end,Exists=function() return true end,IsActiveEnemy=function() return true end}
    return npc
end
function player:GetPlayerType() return 0 end
function player:GetHearts() return self.hp end
function player:GetSoulHearts() return 0 end
function player:GetDamageCooldown() return 0 end
function player:IsDead() return self.hp==0 end
function player:AreControlsEnabled() return true end
function player:IsHoldingItem() return false end
Input={IsButtonPressed=function(key) return key==pressed end,IsButtonTriggered=function() return false end}
Isaac={GetPlayer=function() return player end,GetTime=function() return elapsed end,
    DebugString=function(line) log[#log+1]=line end,GetRoomEntities=function() return {} end,
    ExecuteCommand=function(cmd)
        assert(cmd=="restart 0" and clock.rate==1)
        handlers[C.MC_PRE_GAME_EXIT]()
        player.hp,t=6,0
        handlers[C.MC_POST_GAME_STARTED](nil,false)
    end}
function include(name)
    return ({arena_settings=defaults,arena_logic=rules,arena_pilot=pilot,
        arena_clock=clock,arena_hud=function() end})[name]
end
dofile("IsaacArena/main.lua")
local function advance(n)
    for _=1,n do
        t,elapsed=t+1,elapsed+33
        handlers[C.MC_POST_UPDATE]()
    end
end
local function press(key)
    pressed=key handlers[C.MC_POST_RENDER]()
    pressed=nil handlers[C.MC_POST_RENDER]()
end
handlers[C.MC_POST_GAME_STARTED](nil,true)
press(2) advance(11) assert(not npc)
handlers[C.MC_POST_GAME_STARTED](nil,false)
assert(handlers[C.MC_EXECUTE_CMD](nil,"arena","1 start 10x1 2 7 1"):match("Ready"))
press(2) advance(10)
assert(npc and clock.rate==7 and resetCount==1)
handlers[C.MC_ENTITY_TAKE_DMG](nil,player,2,0,npc)
advance(1) -- request without actual health loss
player.hp=4 advance(1)
engine.clear=true advance(4)
assert(clock.rate==1 and log[#log]:find("result=clear frames=3 ms=99 hits=1 lost=2",1,true))
advance(10)
assert(player.hp==6 and resetCount==2 and clock.rate==7)
advance(30)
assert(log[#log]:find("result=timeout",1,true))
advance(1)
assert(log[#log]:find("end n=2 clear=1 dead=0 timeout=1 hits=1",1,true))
press(2) advance(10)
assert(clock.rate==7)
press(3) advance(80)
assert(clock.rate==1 and log[#log]:find("abort n=0",1,true))

-- The in-arena readout uses this round's elapsed time, not the
-- pre-fight restarts. Unknown or absent reasons must not break the HUD.
local lines={}
function Font()
    return {Load=function() end,DrawStringUTF8=function(_,msg,x)
        if x==8 then lines[#lines+1]=msg end
    end}
end
function KColor() return {} end
function Isaac.GetScreenHeight() return 320 end
local draw=dofile("IsaacArena/arena_hud.lua")
local testRound=rules.newRound(t-90,elapsed-1000,6)
draw(defaults,nil,"fight",true,rules.totals(),testRound,"","grid")
assert(lines[2]:find("3.0x",1,true) and lines[2]:find("地形",1,true))
testRound.ms=elapsed
draw(defaults,nil,"fight",true,rules.totals(),testRound,"")
assert(not lines[4]:find("实测",1,true))
return true
