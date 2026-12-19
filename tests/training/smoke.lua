-- Isolated Lua checks with an engine stub. No game launch or save files.
local C = {MC_POST_UPDATE=1,MC_POST_RENDER=2,MC_POST_GAME_STARTED=3,MC_PRE_GAME_EXIT=4,
    MC_POST_GAME_END=5,MC_POST_NEW_ROOM=6,MC_POST_NEW_LEVEL=7}
ModCallbacks,CallbackPriority,EntityFlag,Keyboard = C,{LATE=100},{FLAG_INTERPOLATION_UPDATE=16384},
    {KEY_F9=298,KEY_F10=299}
GridCollisionClass={COLLISION_PIT=1,COLLISION_OBJECT=2,COLLISION_SOLID=3,COLLISION_WALL=4}
EntityGridCollisionClass={GRIDCOLL_WALLS=3,GRIDCOLL_GROUND=5}
GridEntityType={GRID_ROCK=2,GRID_PILLAR=24}
local handlers,keys,output={}, {}, {}
local game,p,room={}, {}, {}
local time,tick,steps,players=0,0,0,1
local hook,hud
local mod={}
function mod:AddCallback(id,fn) handlers[id]=fn end
function mod:AddPriorityCallback(id,priority,fn)
    assert(priority>CallbackPriority.LATE)
    handlers[id]=fn
end
function RegisterMod() return mod end
function Game() return game end
function game:GetFrameCount() return tick end
function game:IsPaused() return self.paused end
function game:GetNumPlayers() return players end
function game:GetRoom() return room end
function game:Update()
    tick=tick+1
    if hook then hook() end
    handlers[C.MC_POST_UPDATE]()
end
function room:IsPositionInRoom() return not self.wall end
function room:GetGridCollisionAtPos(pt)
    if self.probe then return self.probe(pt.X,pt.Y) end
    return self.solid and 3 or 0
end
function room:GetGridIndex() return 1 end
function room:GetGridEntity()
    return {GetType=function() return self.kind end}
end
function Vector(x,y) return {X=x,Y=y,LengthSquared=function() return x*x+y*y end} end
p.Size,p.Velocity,p.Position=10,Vector(1,0),Vector(330,240)
function p:Exists() return true end
function p:IsDead() return self.dead end
function p:IsHoldingItem() return self.holding end
function p:AreControlsEnabled() return not self.locked end
function p:AddEntityFlags(f) assert(not self.flags) self.flags=f end
function p:HasEntityFlags(f) return self.flags==f end
function p:ClearEntityFlags(f) assert(f==self.flags) self.flags=nil end
function p:Update()
    assert(self.flags==EntityFlag.FLAG_INTERPOLATION_UPDATE)
    steps=steps+1
    if self.fail then error("test interrupt") end
end
Isaac={GetTime=function() return time end,GetPlayer=function() return p end,
    DebugString=function(s) output[#output+1]=s end,GetScreenHeight=function() return 240 end,
    RenderText=function(msg) hud=msg end}
Input={IsButtonPressed=function(k) return keys[k] end}
local cfg=dofile("IsaacTraining/training_config.lua")
assert(not cfg.startEnabled)
function include(name) assert(name=="training_config") return cfg end
dofile("IsaacTraining/main.lua")
local function rate(n)
    local before=tick
    game:Update()
    assert(tick-before==n,("expected %d steps, got %d"):format(n,tick-before))
end
local function press(k)
    keys[k]=true
    handlers[C.MC_POST_RENDER]()
    handlers[C.MC_POST_RENDER]()
    keys[k]=false
    handlers[C.MC_POST_RENDER]()
end
local start=handlers[C.MC_POST_GAME_STARTED]
start(nil,false)
rate(1)
assert(steps==0)
press(Keyboard.KEY_F9)
rate(2)
assert(steps==1 and not p.flags)
press(Keyboard.KEY_F10)
rate(3)
assert(steps==3 and not p.flags)
for _,k in ipairs({"dead","locked","holding"}) do p[k]=true rate(1) p[k]=false end
game.paused=true rate(1) game.paused=false
room.wall=true rate(1) room.wall=false
room.solid=true rate(1) room.solid=false
players=2 rate(1) players=1
-- A flat wall at x=580. The old symmetric two-unit guard would
-- stall all of these parallel and departing inputs.
room.probe=function(x,y) return x>=580 and 4 or 0 end
p.Position=Vector(569.999,240)
p.Velocity=Vector(0,4) rate(3)
p.Velocity=Vector(-0.1,1) rate(3)
p.Velocity=Vector(0,0) rate(3)
p.Velocity=Vector(0.2,0) rate(1)
handlers[C.MC_POST_RENDER]()
assert(hud:find("grid"))
p.Position,p.Velocity=Vector(566.715,310),Vector(4.72,0.08)
rate(1)
p.Position,p.Velocity=Vector(569,240),Vector(-1,0)
-- A new direction next tick must stop even a batch already underway.
local turnAt=tick+2
hook=function() if tick==turnAt then p.Velocity=Vector(4,0) end end
rate(2)
hook=nil
-- Moving over a pit or a rock requires an actual flying collision class.
p.Position,p.Velocity=Vector(250,200),Vector(-3,0)
room.probe=function(x,y) return x<240 and 1 or 0 end
p.CanFly,p.GridCollisionClass=true,5
rate(1)
p.GridCollisionClass=3 rate(3)
room.kind=GridEntityType.GRID_ROCK
room.probe=function(x,y) return x<240 and 3 or 0 end
rate(3)
room.kind=GridEntityType.GRID_PILLAR rate(1)
room.probe=function(x,y) return x<240 and 4 or 0 end
rate(1)
p.CanFly,p.GridCollisionClass=false,5
-- The starting corner must not be dropped during diagonal motion.
p.Position,p.Velocity=Vector(249,249),Vector(6,-6)
room.probe=function(x,y) return x<240 and y<240 and 3 or 0 end
rate(1)
-- A wide footprint can include a tile neither corner touches.
p.Size,p.Position,p.Velocity=24,Vector(260,300),Vector(0,0)
room.probe=function(x,y) return x>=240 and x<280 and y>=280 and y<320 and 3 or 0 end
rate(1)
p.Size,room.probe=10,nil
p.Velocity=Vector(18.1,0) rate(1)
handlers[C.MC_POST_RENDER]()
assert(hud:find("fast"))
p.Velocity=Vector(1,0) rate(3)
handlers[C.MC_POST_RENDER]()
assert(not hud:find("fast"))
hook=handlers[C.MC_POST_NEW_ROOM]
rate(2)
hook=function() time=time+cfg.batchMs end
rate(2)
hook=nil
rate(3)
p.fail=true
rate(1)
assert(not p.flags and output[#output]:find("test interrupt"))
p.fail=false
rate(1)
press(Keyboard.KEY_F9)
rate(3)
press(Keyboard.KEY_F9)
rate(1)
cfg.startEnabled=true
start(nil,true) rate(1)
start(nil,false) rate(2)
handlers[C.MC_PRE_GAME_EXIT]() rate(1)
start(nil,false)
local endAt=tick+2
hook=function() if tick==endAt then handlers[C.MC_POST_GAME_END]() end end
rate(2)
hook=nil
rate(1)
print("Isaac Training clock checks passed")
