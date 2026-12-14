local Pilot=include("speedrun_ai.pilot")
local cfg=include("speedrun_ai.config")
local E=EntityType
local function setup()
    local p,r=fakePlayer(),fakeRoom()
    world.p,world.room,world.level,world.entities,world.time=p,r,fakeLevel(),{},1
    r.clear=false
    local e=fakeEntity(E.ENTITY_GAPER,455,280)
    e.Velocity=Vector(-3,0)
    world.entities[1]=e
    return Pilot.new(cfg),p,e
end

local ai,p,e=setup()
local target=ai:tick(Game(),p).target
check("Keep contact clearance when closing on a lone pursuer",
    target.near>=e.Size+p.Size+25 and target.ideal<90)
ai,p,e=setup()
world.entities[2]=fakeEntity(E.ENTITY_HORF,530,195)
check("An additional shooter keeps the normal firing distance",ai:tick(Game(),p).target.near>=78)
ai,p,e=setup()
p.red=2
check("Low health keeps the normal firing distance",ai:tick(Game(),p).target.near>=78)
ai,p,e=setup()
e.Type=E.ENTITY_BRAIN
e.Velocity=Vector(0,4)
target=ai:tick(Game(),p).target
check("A trained target gets a shorter lead for a distant shot",target.leadCurve and target.ty>280
    and target.ty<280+target.lead*4*0.68)
check("Aim training cannot rescale contact velocities",target.vy==4 and ai.frame.hazards[1].vy==4)
ai,p,e=setup()
e.Type,e.Variant=E.ENTITY_BRAIN,99
check("An unseen variant keeps the original predictor",not ai:tick(Game(),p).target.leadCurve)
ai,p,e=setup()
e.Type=E.ENTITY_BRAIN
p.items[CollectibleType.COLLECTIBLE_SPOON_BENDER]=true
check("Homing builds retain their own lead model",not ai:tick(Game(),p).target.leadCurve)
