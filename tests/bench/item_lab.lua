-- Evaluate the real item policy on the same immutable input in two runtimes.
-- An eligible pedestal still has to win the room plan and be reached.
local T,W=TearFlags,WeaponType
local Build=include("speedrun_ai.build")
local Resources=include("speedrun_ai.resources")
local cfg=include("speedrun_ai.config")
local weapons={tears=W.WEAPON_TEARS,ludo=W.WEAPON_LUDOVICO_TECHNIQUE,rocket=W.WEAPON_ROCKETS,
    knife=W.WEAPON_KNIFE,bomb=W.WEAPON_BOMBS,ring=W.WEAPON_TECH_X,brim=W.WEAPON_BRIMSTONE,
    lung=W.WEAPON_MONSTROS_LUNGS,sword=W.WEAPON_SPIRIT_SWORD,bone=W.WEAPON_BONE,
    axe=W.WEAPON_NOTCHED_AXE,whip=W.WEAPON_UMBILICAL_WHIP,laser=W.WEAPON_LASER}
local masks={T.TEAR_HOMING,T.TEAR_SPECTRAL,T.TEAR_PIERCING,T.TEAR_EXPLOSIVE,T.TEAR_WAIT,T.TEAR_SHIELDED}
local infoKeys={"Type","Quality","AddSoulHearts","AddBlackHearts","AddMaxHearts","AddKeys","AddBombs","AddCoins"}
local current
-- Inherit the same read-only API methods, never the per-case inventory.
local defaults={__index=fakePlayer()}
Isaac.GetItemConfig=function()
    return {GetCollectible=function(_,id) assert(id==current.ID) return current end}
end

return function(x)
    local p=setmetatable({items={}},defaults)
    for _,key in ipairs({"red","maxRed","soul","keys","coins","bombs","active","char"}) do
        if x[key]~=nil then p[key]=x[key] end
    end
    p.GetBoneHearts=function() return x.bone or 0 end
    p.CanPickSoulHearts=function() return x.canSoul~=0 end
    p.CanPickBlackHearts=function() return x.canBlack~=0 end
    p.HasTrinket=function(_,id) return id==TrinketType.TRINKET_PAPER_CLIP and x.paper==1 end
    p.HasPlayerForm=function(_,id) return id==PlayerForm.PLAYERFORM_GUPPY and x.guppy==1 end
    p.Damage,p.MaxFireDelay,p.MoveSpeed=x.damage or 3.5,(x.delay or 11)-1,x.speed or 1
    p.ShotSpeed,p.Luck,p.TearRange=x.shotSpeed or 1,x.luck or 0,x.range or 260
    p.CanFly,p.weapon=x.fly==1,assert(weapons[x.kind or "tears"],"Unknown weapon")
    for i,flag in ipairs(masks) do
        if ((x.flags or 0) & (1<<(i-1)))~=0 then p.TearFlags=p.TearFlags | flag end
    end
    for _,id in ipairs(x.held or {}) do p.items[id]=true end
    local b=Build.read(p)
    b.stage,b.goalStage,b.treasureAhead=x.stage or 2,x.goal or 10,x.treasure~=0
    local s={build=b,stage=b.stage,roomType=x.room or RoomType.ROOM_TREASURE,blind=x.blind==1}
    local options=setmetatable({route=x.route or "fast",fastGoalStage=b.goalStage,
        autoActive=x.autoActive~=0,autoBomb=x.autoBomb~=0,allowDevilDeals=x.deals~=0},{__index=cfg})
    current={ID=x.id}
    for i,key in ipairs(infoKeys) do current[key]=x.info[i] or 0 end
    local pick={variant=PickupVariant.PICKUP_COLLECTIBLE,sub=x.id,price=x.price or 0}
    local detour=x.detour
    if detour and detour<0 then detour=nil end
    local v,score,why,e=Resources.pickup(pick,s,p,options,detour)
    return v~=nil,score,why or "不可评估",e and e.net
end
