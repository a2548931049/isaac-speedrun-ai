local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local E=EntityType
local function setup(kind)
    local p,r,l=fakePlayer(),fakeRoom(),fakeLevel()
    local e=fakeEntity(kind,320,175)
    world.p,world.room,world.level,world.entities=p,r,l,{e}
    r.clear,world.paused,p.FireDelay=false,false,0
    e.ToNPC,e.GetSprite=function(self) return self end,function(self) return self end
    e.GetAnimation=function(self) return self.anim end
    e.GetFrame=function(self) return self.frame end
    e.anim,e.frame,e.V1="Shoot",1,Vector(90,0)
    local ai=Pilot.new(cfg)
    local function step(at,frame)
        world.time,r.frame,e.frame=at,at+30,frame
        local c=ai:tick(Game(),p)
        for _,h in ipairs(ai.frame.hazards) do
            if h.hazard=="beam" then return h,c end
        end
        return nil,c
    end
    return e,step,ai
end

local eye,step=setup(E.ENTITY_EYE)
local beam=step(1,1)
check("Eye predicts a short future window",beam and beam.safeFor==9 and beam.expires==15)
check("Eye origin is offset along its locked bearing",math.abs(beam.dx)<0.01 and beam.y==190)
world.p.Position=Vector(430,280)
beam=step(2,8)
check("Do not retarget the ray after the player moves",math.abs(beam.dx)<0.01 and beam.safeFor==2)
eye.V1=Vector(0,0)
check("Zero degrees is a real bearing",step(3,9).dx>0)
check("Hand off to observed laser at frame 12",not step(4,12))
eye.Variant=1
check("Unknown eye variants do not inherit attack timing",not step(5,7))
eye.Variant,eye.SubType=0,1
check("Unknown eye subtypes use normal detection",not step(6,7))
eye.SubType,eye.anim=0,"Eye Opened"
check("Idle eye is no warning",not step(7,7))
eye.anim,eye.V1="Shoot",nil
check("Missing direction does not fabricate a ray",not step(8,7))
eye.V1=Vector(-45,0)
cfg.attackWindows=false
check("Eye prediction rollback",not step(9,7))
cfg.attackWindows=true

local function jump(gap,cancel,unsafe)
    local e,tick,ai=setup(E.ENTITY_MONSTRO2)
    e.SubType,e.anim,e.TargetPosition,e.Size=1,"JumpDown",Vector(320,175),30
    e.EntityCollisionClass=EntityCollisionClass.ENTCOLL_NONE
    e.IsVulnerableEnemy=function() return false end
    if unsafe then world.p.items[CollectibleType.COLLECTIBLE_IPECAC]=true end
    local _,c
    for n=1,15 do
        if cancel and n==15 then e.TargetPosition=Vector(400,160) end
        _,c=tick(n+(gap and n==15 and 1 or 0),math.floor(n*1.5))
    end
    return c,ai.frame
end
local c,s=jump()
check("Rapid JumpDown uses animation cadence",c.target.touchdown and c.target.touchdown.left==8)
check("Ordinary tears can reach the landing",c.sy==-1 and not c.target.targetable)
check("A firing forecast does not change contact physics",not s.touchdown)
check("Dropped updates break the timing history",not jump(true).target.touchdown)
check("A changed marker must stabilize first",not jump(false,true).target.touchdown)
local risky=jump(false,false,true)
check("Explosive fire remains gated",risky.sx==0 and risky.sy==0)
cfg.attackWindows=false
check("Jump timing rollback",not jump().target.touchdown)
cfg.attackWindows=true
local simulate=dofile(TEST_ROOT.."/bench/cgwc.lua")
for _,seed in ipairs({1,17,29,41,53,69}) do
    local row=simulate("recovery",seed)
    check("Safe return to effective fire "..seed,row.clear and row.damage==0 and row.hits>=1)
end
