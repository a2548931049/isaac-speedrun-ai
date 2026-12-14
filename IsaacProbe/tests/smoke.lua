-- Run from IsaacProbe/ with a Lua 5.3+ interpreter. Simulated data only.
local tick, room, lines, hooks = 0, {}, {}, {}
EntityType = {ENTITY_PLAYER=1, ENTITY_FAMILIAR=3, ENTITY_PICKUP=5,
              ENTITY_LASER=7, ENTITY_PROJECTILE=9}
PickupVariant = {PICKUP_COLLECTIBLE=100}
ModCallbacks = {MC_POST_UPDATE=1, MC_POST_NEW_ROOM=2, MC_ENTITY_TAKE_DMG=3,
                MC_POST_GAME_END=4, MC_PRE_GAME_EXIT=5, MC_POST_NPC_INIT=6, MC_POST_FIRE_TEAR=7}
function GetPtrHash(e) return e.id end
function Game() return {GetFrameCount=function() return tick end} end
Isaac = {
    GetRoomEntities=function() return room end,
    DebugString=function(s) lines[#lines+1]=s end,
}
function RegisterMod()
    return {AddCallback=function(_, cb, fn, filter)
        assert(cb and not hooks[cb])
        if cb == 3 then assert(filter==1) end
        hooks[cb]=fn
    end}
end
local mod
function include(name) mod=dofile(name..".lua"); return mod end
dofile("main.lua")
local function entity(id,kind)
    return {id=id,InitSeed=111+id,Type=kind,Variant=0,SubType=0,
            Exists=function() return true end,
            ToNPC=function(self) if self.Type==123 then return self end end,
            ToPickup=function(self) return self end}
end
local actor,laser,proj,pedestal,player = entity(1,123),entity(2,7),
    entity(3,9),entity(4,5),entity(5,1)
actor.State=7
actor.HitPoints,actor.EntityCollisionClass=10,4
actor.Position,actor.V1={X=123,Y=456},{X=90,Y=0}
actor.GetSprite=function(self) return self end
actor.GetFilename=function() return "gfx/test.anm2" end
actor.GetAnimation=function(self) return self.anim end
actor.GetFrame=function(self) return self.frame end
laser.SpawnerEntity=actor
proj.Parent=actor
pedestal.Variant,pedestal.SubType=100,42
pedestal.Wait,pedestal.Price,pedestal.OptionsPickupIndex=2,0,0
local function step(anim,frame,entities)
    tick,room,actor.anim,actor.frame=tick+1,entities,anim,frame
    hooks[1]()
end
local function has(line)
    for _,s in ipairs(lines) do if s==line then return true end end
    return false
end
hooks[6](nil,actor)
step("Idle",3,{actor,pedestal})
actor.HitPoints=8
step("Test",0,{pedestal,actor})
local tear=entity(7,2)
tear.Parent=player
hooks[7](nil,tear)
pedestal.Wait=0
step("Test",1,{laser,actor,pedestal})
mod.decision(pedestal,"SELECT","free|test\n")
step("Test",2,{proj,actor,laser,pedestal})
assert(select("#",hooks[3](nil,player,1,0,{Entity=actor},0,{Entity=laser}))==0)
step("Test",0,{laser,proj,actor})
step("Idle",0,{actor})
step("Idle",1,{actor,entity(6,9)})
hooks[2]()
assert(has("IP1|EP|123.0.0|gfx/test.anm2|Test|7|0|3|1|2|change|loop"))
assert(has("IP1|EP|123.0.0|gfx/test.anm2|Test|7|0|1|-1|-1|loop|change"))
assert(has("IP1|EP|123.0.0|gfx/test.anm2|Idle|7|0|2|-1|-1|change|room"))
assert(has("IP1|UNLINKED|projectile|1"))
assert(has("IP1|SPAWN|0|1/112|123.0.0|123.00,456.00|-|-|nil|nil"))
assert(has("IP1|NPC|2|1/112|123.0.0|Test|0|7|4|123.00,456.00|-|90.00,0.00|-|-"))
assert(has("IP1|HP|2|1/112|123.0.0|10|8"))
assert(has("IP1|TEAR|2|7/118|-|-|5/116|1.0.0"))
assert(has("IP1|ITEM|wait_over|3|4/115|42|0|0|0"))
assert(has("IP1|ITEM|gone|5|4/115|42|0|0|0"))
assert(has("IP1|DECISION|3|4/115|42|SELECT|free test "))
assert(has("IP1|DAMAGE_REQUEST|4|5/116|1|0|123.0.0|7.0.0|1/112"))
local n = #lines
hooks[4]()
hooks[5]()
assert(#lines==n)
local function p(x,y) return {X=x,Y=y} end
local a,b=p(0,0),p(10,0)
assert(mod.segmentDist2(p(4,3),a,b)==9)
assert(mod.segmentDist2(p(11,0),a,b)==1)
assert(mod.segmentDist2(p(3,4),a,a)==25)
local poly={a,b}
function poly:Get(i) return self[i+1] end
function laser:GetSamples() return poly end
function laser:IsCircleLaser() return self.circle end
assert(mod.laserDist2(laser,p(5,0))==0)
poly[3]=p(10,10)
assert(mod.laserDist2(laser,p(8,8))==4)
laser.circle=true
assert(mod.laserDist2(laser,p(5,0))==nil)
laser.circle=false
poly[2],poly[3]=nil,nil
assert(mod.laserDist2(laser,p(5,0))==nil)
for _,line in ipairs(lines) do print(line) end
print("Passed. All records above are synthetic.")
