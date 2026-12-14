-- Headless stand-ins for the read-only engine interfaces used by the pilot.
local function yes() return true end
local function no() return false end
local function zero() return 0 end
local function ignore() end
function Vector(x,y) return {X=x,Y=y} end
local pointerIds,nextPointer=setmetatable({},{__mode="k"}),0
function GetPtrHash(obj)
    if obj.ptr then return obj.ptr end
    if not pointerIds[obj] then
        nextPointer=nextPointer+1
        pointerIds[obj]=nextPointer
    end
    return pointerIds[obj]
end
local count = 0
function check(label,condition)
    assert(condition,label)
    count=count+1
end
function testCount() return count end

function fakePlayer()
    local e = {
        Type=EntityType.ENTITY_PLAYER,Variant=0,SubType=0,Size=10, InitSeed=1,Position=Vector(320,280),
        Velocity=Vector(0,0),CanFly=false,MaxFireDelay=10,TearFlags=TearFlags.TEAR_NORMAL,
        MoveSpeed=1,ShotSpeed=1,TearRange=260,Damage=3.5,Luck=0,items={},weapon=WeaponType.WEAPON_TEARS,
        char=PlayerType.PLAYER_ISAAC,red=6,maxRed=6,soul=0,keys=0,coins=0,bombs=1,
        HasWeaponType=function(self,w) return self.weapon==w end,
        HasCollectible=function(self,id) assert(id) return self.items[id] or false end,
        GetPlayerType=function(self) return self.char end,GetHearts=function(self) return self.red end,
        GetMaxHearts=function(self) return self.maxRed end,GetSoulHearts=function(self) return self.soul end,
        GetBoneHearts=zero,GetNumKeys=function(self) return self.keys end,GetNumCoins=function(self) return self.coins end,
        GetNumBombs=function(self) return self.bombs end,GetCard=function(self) return self.card or 0 end,
        GetPill=zero,GetTrinket=zero,HasTrinket=no,HasPlayerForm=no,HasGoldenKey=no,HasGoldenBomb=no,
        CanPickBlackHearts=yes,CanPickSoulHearts=yes,CanPickGoldenHearts=yes,CanPickBoneHearts=yes,
        CanPickRedHearts=function(self) return self.red < self.maxRed end, GetDamageCooldown=zero,
        GetActiveItem=function(self) return self.active or 0 end,GetActiveCharge=function(self) return self.charge or 0 end,
        NeedsCharge=no,AreControlsEnabled=yes,IsHoldingItem=no,IsDead=no,
        GetEffects=function() return {HasCollectibleEffect=no} end,
    }
    return e
end

function fakeRoom()
    local r = {w=15,h=9,grids={},doors={},clear=true,frame=30,kind=RoomType.ROOM_DEFAULT}
    function r:GetGridWidth() return self.w end
    function r:GetGridSize() return self.w*self.h end
    function r:GetGridPosition(i) return Vector(40+i%self.w*40,120+math.floor(i/self.w)*40) end
    function r:GetGridEntity(i) return self.grids[i] end
    function r:GetGridCollision(i) return (self.grids[i] or {}).collision or 0 end
    function r:IsPositionInRoom(v) return v.X>40 and v.X<600 and v.Y>120 and v.Y<440 end
    function r:IsClear() return self.clear end
    function r:GetFrameCount() return self.frame end
    function r:GetType() return self.kind end
    function r:GetDoor(slot) return self.doors[slot] end
    function r:put(col,row,kind,collision,state)
        self.grids[col+row*self.w] = {GetType=function() return kind end,collision=collision,State=state or 0}
    end
    function r:door(slot,index,kind,locked)
        local p = {Vector(40,280),Vector(320,120),Vector(600,280),Vector(320,440)}
        self.doors[slot] = {Position=p[slot%4+1],TargetRoomIndex=index,TargetRoomType=kind,
            IsOpen=locked and no or yes,IsLocked=locked and yes or no,GetVariant=zero}
    end
    return r
end

function fakeLevel()
    local l = {index=84,rooms={},stage=1,curses=0}
    function l:add(i,id,kind,seen)
        self.rooms[i]={ListIndex=id,Data={Type=kind},VisitedCount=seen and 1 or 0,Clear=seen or false}
    end
    l:add(84,0,RoomType.ROOM_DEFAULT,true)
    function l:GetCurrentRoomIndex() return self.index end
    function l:GetCurrentRoomDesc() return self.rooms[self.index] end
    function l:GetRoomByIdx(i) return self.rooms[i] or {} end
    function l:GetStage() return self.stage end
    function l:GetCurses() return self.curses end
    return l
end

function fakeEntity(t,x,y)
    local e = {Type=t,Variant=0,SubType=0,Position=Vector(x,y),Velocity=Vector(0,0),Size=11,InitSeed=x*1000+y,
        HitPoints=7,CollisionDamage=1,EntityCollisionClass=4,IsActiveEnemy=yes,HasEntityFlags=no,IsBoss=no,
        HasMortalDamage=no,IsInvincible=no,CanShutDoors=yes,IsVulnerableEnemy=yes,IsDead=no,
        ToPickup=function(self) return self end,Price=0,Wait=0,OptionsPickupIndex=0,
        ToProjectile=function(self) return self end,HasProjectileFlags=no}
    return e
end

world={p=fakePlayer(),room=fakeRoom(),level=fakeLevel(),time=100,entities={},quality={}}
local game = {
    GetFrameCount=function() return world.time end,GetLevel=function() return world.level end,
    GetSeeds=function() return {GetStartSeedString=function() return "TEST SEED" end} end,
    GetRoom=function() return world.room end,GetNumPlayers=function() return 1 end,
    IsPaused=function() return world.paused end,IsGreedMode=no,GetItemPool=function() return {IsPillIdentified=no} end,
}
function Game() return game end
Isaac = {
    DebugString=function(msg) world.log=msg end,RenderText=ignore,
    GetPlayer=function() return world.p end,GetRoomEntities=function() return world.entities end,
    GetItemConfig=function() return {GetCollectible=function(_,id) return {
        Type=ItemType.ITEM_PASSIVE,Quality=world.quality[id] or 2,MaxCharges=3} end} end,
}
Input = {IsButtonTriggered=function(key) return world.tap==key end,IsButtonPressed=function(key) return world.down==key end}
callbacks={}
function RegisterMod()
    return {AddCallback=function(_,event,fn) callbacks[event]=fn end}
end
